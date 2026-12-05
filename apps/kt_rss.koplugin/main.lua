-- (shared helper block, duplicated per app on purpose: each plugin is self-contained)
local Device = require("device")
local Screen = Device.screen
local UIManager = require("ui/uimanager")
local Menu = require("ui/widget/menu")
local InfoMessage = require("ui/widget/infomessage")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")

local H = {}

local function kt()
    return package.loaded["kt_common"]
end

-- Persistent LuaSettings for this app (falls back to a temp dir if kt_common is missing).
function H.settings(app)
    local dir
    local K = kt()
    if K and K.dataDir then
        local ok, d = pcall(K.dataDir, app)
        if ok then dir = d end
    end
    dir = dir or ("/tmp/kobotools-" .. app)
    if not dir:find("^/mnt") then pcall(function() require("libs/libkoreader-lfs").mkdir(dir) end) end
    return require("luasettings"):open(dir .. "/settings.lua")
end

function H.info(text, timeout)
    UIManager:show(InfoMessage:new{ text = text, timeout = timeout or 4 })
end

-- Full-screen list. o = { title, items, on_close, left_icon, on_left, per_page, font_size }
-- Items: { text=, mandatory=, callback=, bold=, dim=, hold_callback= }
-- Only the root menu gets on_close (quits the app); sub-menus just close.
function H.menu(o)
    local m = (o.max_lines and require("ktkit").tallMenu() or Menu):new{
        title = o.title,
        item_table = o.items or {},
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        is_borderless = true,
        is_popout = false,
        is_enable_shortcut = false,
        items_per_page = o.per_page or 9,
        items_font_size = o.font_size,
        items_mandatory_font_size = o.mandatory_font_size,
        title_bar_left_icon = o.left_icon,
        close_callback = o.on_close,
        multilines_show_more_text = o.multiline,
        items_max_lines = o.max_lines,
        single_line = o.single_line,
    }
    m.onMenuSelect = function(_self, item)
        if item.callback then
            local ok, err = pcall(item.callback)
            if not ok then
                logger.err("kobotools menu callback:", err)
                H.info("Error: " .. tostring(err))
            end
        end
        return true
    end
    m.onMenuHold = function(_self, item)
        if item.hold_callback then pcall(item.hold_callback) end
        return true
    end
    if o.on_left then m.onLeftButtonTap = o.on_left end
    UIManager:show(m)
    return m
end

function H.close(w)
    if w then UIManager:close(w) end
end

-- Replace menu content in place.
function H.refill(m, title, items)
    m:switchItemTable(title, items)
end

function H.viewer(title, text, opts)
    opts = opts or {}
    local TextViewer = require("ui/widget/textviewer")
    local size = opts.font_size or 26
    local v = TextViewer:new{
        title = title,
        text = text,
        width = Screen:getWidth(),
        height = Screen:getHeight(),
        text_type = "general",
        text_types = { general = { monospace_font = opts.mono or false, font_size = size, justified = false } },
        buttons_table = opts.buttons,
        add_default_buttons = opts.buttons and true or nil,
        auto_para_direction = true,
    }
    UIManager:show(v)
    return v
end

function H.input(title, hint, cb, initial, numeric)
    local InputDialog = require("ui/widget/inputdialog")
    local dlg
    dlg = InputDialog:new{
        title = title,
        input = initial or "",
        input_hint = hint,
        input_type = numeric and "number" or nil,
        buttons = {{
            { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end },
            { text = "OK", is_enter_default = true, callback = function()
                local t = dlg:getInputText()
                UIManager:close(dlg)
                cb(t)
            end },
        }},
    }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function H.confirm(text, ok_cb, ok_text)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{ text = text, ok_text = ok_text or "OK", ok_callback = ok_cb })
end

-- Run fn(); when online. Shows "text" while working. done(a, b) gets fn's results.
function H.work(text, fn, done)
    local function go()
        local msg = InfoMessage:new{ text = text }
        UIManager:show(msg)
        UIManager:forceRePaint()
        local ok, a, b = pcall(fn)
        UIManager:close(msg)
        UIManager:forceRePaint()
        if not ok then
            logger.err("kobotools work:", a)
            H.info("Error: " .. tostring(a), 5)
            return
        end
        if done then
            local ok2, err = pcall(done, a, b)
            if not ok2 then
                logger.err("kobotools done:", err)
                H.info("Error: " .. tostring(err), 5)
            end
        end
    end
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if ok and NetworkMgr and NetworkMgr.runWhenOnline then
        NetworkMgr:runWhenOnline(go)
    else
        go()
    end
end

-- Blocking HTTP GET (follows redirects). Returns body or nil, errmsg. Never throws.
function H.fetch(url, headers)
    local ok, body, err = pcall(function()
        local ltn12 = require("ltn12")
        local socketutil = require("socketutil")
        local hdrs = headers or { ["User-Agent"] = "kobotools/1.0 (KOReader; Kobo)", ["Accept-Encoding"] = "identity" }
        for _hop = 1, 6 do
            local http = url:find("^https") and require("ssl.https") or require("socket.http")
            local sink = {}
            socketutil:set_timeout(12, 40)
            local r, code, rh = http.request{
                url = url,
                method = "GET",
                headers = hdrs,
                sink = socketutil.table_sink(sink),
            }
            socketutil:reset_timeout()
            if r == nil then return nil, "network error: " .. tostring(code) end
            if (code == 301 or code == 302 or code == 303 or code == 307 or code == 308) and rh and rh.location then
                local loc = rh.location
                if loc:find("^/") then loc = url:match("^(https?://[^/]+)") .. loc end
                url = loc
            else
                if code ~= 200 then return nil, "HTTP " .. tostring(code) end
                return table.concat(sink)
            end
        end
        return nil, "too many redirects"
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return nil, tostring(body)
    end
    return body, err
end

-- GET + JSON decode. Returns table or nil, errmsg.
function H.getJSON(url)
    local body, err = H.fetch(url)
    if not body then return nil, err end
    local ok, data = pcall(function() return require("json").decode(body) end)
    if not ok or type(data) ~= "table" then return nil, "bad response" end
    return data
end

function H.urlencode(s)
    return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " ", hellip = "...",
    mdash = "-", ndash = "-", lsquo = "'", rsquo = "'", ldquo = '"', rdquo = '"', copy = "(c)",
    laquo = "<<", raquo = ">>", bull = "*", middot = "-", euro = "EUR", trade = "TM", reg = "(R)" }

local function utf8char(n)
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64) end
    if n < 0x10000 then return string.char(0xE0 + math.floor(n / 4096), 0x80 + math.floor(n / 64) % 64, 0x80 + n % 64) end
    return string.char(0xF0 + math.floor(n / 262144), 0x80 + math.floor(n / 4096) % 64,
        0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
end

function H.decodeEntities(s)
    s = s:gsub("&#[xX](%x+);", function(h) local n = tonumber(h, 16); return n and utf8char(n) or "" end)
    s = s:gsub("&#(%d+);", function(d) local n = tonumber(d); return n and utf8char(n) or "" end)
    s = s:gsub("&(%a+);", function(name) return ENT[name] or ENT[name:lower()] or ("&" .. name .. ";") end)
    return s
end

-- Tolerant HTML -> plain text.
function H.html2text(s)
    if not s or s == "" then return "" end
    s = s:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
    s = s:gsub("<!%-%-.-%-%->", "")
    s = s:gsub("<[sS][cC][rR][iI][pP][tT].-</[sS][cC][rR][iI][pP][tT]>", "")
    s = s:gsub("<[sS][tT][yY][lL][eE].-</[sS][tT][yY][lL][eE]>", "")
    s = s:gsub("<[bB][rR]%s*/?>", "\n")
    s = s:gsub("</[pP]>", "\n\n")
    s = s:gsub("<[pP][%s>/][^>]*>", "\n\n")
    s = s:gsub("<[pP]>", "\n\n")
    s = s:gsub("</[dD][iI][vV]>", "\n")
    s = s:gsub("</[hH]%d>", "\n\n")
    s = s:gsub("<[hH]%d[^>]*>", "\n\n")
    s = s:gsub("<[lL][iI][^>]*>", "\n * ")
    s = s:gsub("<[pP][rR][eE][^>]*>", "\n")
    s = s:gsub("</[pP][rR][eE]>", "\n")
    s = s:gsub("<[aA]%s[^>]-[hH][rR][eE][fF]%s*=%s*[\"']([^\"']*)[\"'][^>]*>(.-)</[aA]>", function(href, txt)
        local plain = txt:gsub("<[^>]*>", "")
        if plain == "" or plain == href or not href:find("^https?://") then return plain end
        return plain .. " [" .. href .. "]"
    end)
    s = s:gsub("<[^>]*>", "")
    s = H.decodeEntities(s)
    s = s:gsub("\r", "")
    s = s:gsub("[ \t]+\n", "\n")
    s = s:gsub("\n[ \t]+", "\n")
    s = s:gsub("\n\n\n+", "\n\n")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

-- Word-wrap (byte based, good enough) with a per-line prefix.
function H.wrap(text, width, prefix)
    prefix = prefix or ""
    local out = {}
    for para in (text .. "\n"):gmatch("(.-)\n") do
        local line = ""
        for word in para:gmatch("%S+") do
            if #line + #word + 1 > width and line ~= "" then
                out[#out + 1] = prefix .. line
                line = word
            else
                line = (line == "") and word or (line .. " " .. word)
            end
        end
        out[#out + 1] = prefix .. line
    end
    return table.concat(out, "\n")
end

function H.trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

function H.register(name, fn)
    _G.KT_APPS = rawget(_G, "KT_APPS") or {}
    _G.KT_APPS[name] = fn
end
-- (end shared helper block)

local DEFAULT_FEEDS = {
    { title = "BBC World News", url = "https://feeds.bbci.co.uk/news/world/rss.xml" },
    { title = "NPR News", url = "https://feeds.npr.org/1001/rss.xml" },
    { title = "Hacker News (front page)", url = "https://hnrss.org/frontpage" },
    { title = "Ars Technica", url = "https://feeds.arstechnica.com/arstechnica/index" },
    { title = "KOReader releases (Atom)", url = "https://github.com/koreader/koreader/releases.atom" },
}
local MAX_ITEMS = 40
local MAX_TEXT = 12000
local MAX_READ = 3000

----------------------------------------------------------------------------------------------
-- Tolerant RSS / Atom parser (Lua patterns, no XML library).
----------------------------------------------------------------------------------------------
local function esc(name)
    return (name:gsub("[%-%.:]", "%%%0"))
end

-- first <name>...</name> (with or without attributes); returns raw inner text or nil
local function rawTag(block, name)
    local n = esc(name)
    local v = block:match("<" .. n .. ">(.-)</" .. n .. ">")
    if v then return v end
    return block:match("<" .. n .. "%s[^>]*>(.-)</" .. n .. ">")
end

local function plainField(raw)
    if not raw then return nil end
    local had_cdata = raw:find("<!%[CDATA%[") ~= nil
    raw = raw:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
    if not had_cdata and not raw:find("<") and raw:find("&lt;") then
        raw = H.decodeEntities(raw) -- escaped HTML
    end
    local t = H.html2text(raw)
    t = t:gsub("%s+", " ")
    t = H.trim(t)
    if t == "" then return nil end
    return t
end

local function bodyField(raw)
    if not raw then return nil end
    local had_cdata = raw:find("<!%[CDATA%[") ~= nil
    raw = raw:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
    if not had_cdata and not raw:find("<") and raw:find("&lt;") then
        raw = H.decodeEntities(raw)
    end
    local t = H.html2text(raw)
    if t == "" then return nil end
    return t
end

local function linkOf(block)
    -- RSS: <link>url</link>
    local raw = rawTag(block, "link")
    if raw then
        raw = raw:gsub("<!%[CDATA%[(.-)%]%]>", "%1")
        raw = H.trim(raw)
        if raw:find("^https?://") then return H.decodeEntities(raw) end
    end
    -- Atom: <link href="..." rel="alternate"/>
    local first
    for attrs in block:gmatch("<link%s([^>]-)/?>") do
        local href = attrs:match("href%s*=%s*\"([^\"]*)\"") or attrs:match("href%s*=%s*'([^']*)'")
        if href then
            local rel = attrs:match("rel%s*=%s*[\"']([^\"']*)[\"']")
            if not rel or rel == "alternate" then return H.decodeEntities(href) end
            first = first or href
        end
    end
    if first then return H.decodeEntities(first) end
    local guid = rawTag(block, "guid")
    if guid and H.trim(guid):find("^https?://") then return H.trim(guid) end
    return nil
end

local function shortDate(d)
    if not d then return "" end
    local y, mo, da, hh, mi = d:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)[T ](%d%d):(%d%d)")
    if y then return string.format("%s-%s-%s %s:%s", y, mo, da, hh, mi) end
    local dd, mon, yy = d:match("(%d+)%s+(%a+)%s+(%d%d%d%d)")
    if dd then return dd .. " " .. mon .. " " .. yy end
    return d:sub(1, 16)
end

local function parseFeed(xml)
    if type(xml) ~= "string" or #xml < 20 then return nil, "empty response" end
    local blocks = {}
    for b in xml:gmatch("(<[iI][tT][eE][mM][%s>].-</[iI][tT][eE][mM]>)") do blocks[#blocks + 1] = b end
    if #blocks == 0 then
        for b in xml:gmatch("(<entry[%s>].-</entry>)") do blocks[#blocks + 1] = b end
    end
    if #blocks == 0 then
        if xml:find("<html") or xml:find("<!DOCTYPE html") then return nil, "that is a web page, not a feed" end
        return nil, "no items found"
    end
    local head = xml:sub(1, (xml:find("<item[%s>]") or xml:find("<entry[%s>]") or #xml))
    local feed_title = plainField(rawTag(head, "title"))
    local items = {}
    for i, b in ipairs(blocks) do
        if i > MAX_ITEMS then break end
        local title = plainField(rawTag(b, "title")) or "(untitled)"
        local link = linkOf(b)
        local date = plainField(rawTag(b, "pubDate")) or plainField(rawTag(b, "published")) or
            plainField(rawTag(b, "updated")) or plainField(rawTag(b, "dc:date"))
        local body = bodyField(rawTag(b, "content:encoded")) or bodyField(rawTag(b, "content")) or
            bodyField(rawTag(b, "description")) or bodyField(rawTag(b, "summary"))
        local id = plainField(rawTag(b, "guid")) or plainField(rawTag(b, "id")) or link or title
        if body and #body > MAX_TEXT then body = body:sub(1, MAX_TEXT) .. "\n[...]" end
        items[#items + 1] = { id = id, title = title, link = link, date = shortDate(date), text = body or "" }
    end
    return { title = feed_title, items = items }
end

H.register("rss", function(on_close)
    local S = H.settings("rss")
    local feeds = S:readSetting("feeds")
    if type(feeds) ~= "table" or #feeds == 0 then
        feeds = {}
        for _i, f in ipairs(DEFAULT_FEEDS) do feeds[#feeds + 1] = { title = f.title, url = f.url } end
    end
    local read = S:readSetting("read") or {}
    local read_order = S:readSetting("read_order") or {}
    local C = H.settings("rss_cache") -- separate file: cached items per feed url
    local main

    local function save()
        S:saveSetting("feeds", feeds)
        S:saveSetting("read", read)
        S:saveSetting("read_order", read_order)
        S:flush()
    end
    local function markRead(id)
        if not read[id] then
            read[id] = true
            read_order[#read_order + 1] = id
            while #read_order > MAX_READ do read[table.remove(read_order, 1)] = nil end
        end
    end
    local function cached(url)
        local c = C:readSetting(url)
        return type(c) == "table" and c.items and c or nil
    end
    local function unreadCount(url)
        local c = cached(url)
        if not c then return nil end
        local n = 0
        for _i, it in ipairs(c.items) do if not read[it.id] then n = n + 1 end end
        return n
    end

    local buildMain

    local showFeed
    local function openItem(feed, it, refresh)
        markRead(it.id)
        save()
        local lines = { it.title, string.rep("-", 34) }
        if it.date ~= "" then lines[#lines + 1] = it.date end
        if it.link then lines[#lines + 1] = it.link end
        lines[#lines + 1] = ""
        lines[#lines + 1] = (it.text ~= "") and it.text or "(No text in feed - open the link in a browser.)"
        H.viewer(feed.title, table.concat(lines, "\n"), { font_size = 26 })
        if refresh then refresh() end
        if main then H.refill(main, "RSS reader", buildMain()) end
    end

    showFeed = function(feed, data, note)
        local m
        local function build()
            local items = {}
            for _i, it in ipairs(data.items) do
                local unread = not read[it.id]
                items[#items + 1] = {
                    text = (unread and "* " or "  ") .. it.title,
                    mandatory = (it.date:match("^(%d+ %a+) %d%d%d%d") or it.date:match("^%d%d%d%d%-(%d%d%-%d%d)") or it.date:sub(1, 10)),
                    bold = unread,
                    dim = not unread,
                    callback = function()
                        openItem(feed, it, function() H.refill(m, feed.title, build()) end)
                    end,
                }
            end
            items[#items + 1] = { text = "Mark all read", bold = true, callback = function()
                for _i, it in ipairs(data.items) do markRead(it.id) end
                save()
                H.refill(m, feed.title, build())
                if main then H.refill(main, "RSS reader", buildMain()) end
            end }
            items[#items + 1] = { text = "Refresh feed", bold = true, callback = function()
                UIManager:close(m)
                H.work("Fetching feed...", function()
                    local xml, err = H.fetch(feed.url)
                    if not xml then return nil, err end
                    return parseFeed(xml)
                end, function(d, err)
                    if not d then H.info("Refresh failed: " .. tostring(err), 5); return end
                    C:saveSetting(feed.url, { items = d.items, time = os.time() }); C:flush()
                    showFeed(feed, d)
                end)
            end }
            return items
        end
        m = H.menu{ title = feed.title, items = build(), per_page = 7, font_size = 24, mandatory_font_size = 20 }
        if note then H.info(note, 4) end
    end

    local function openFeed(feed)
        H.work("Fetching " .. feed.title .. "...", function()
            local xml, err = H.fetch(feed.url)
            if not xml then return nil, err end
            local d, perr = parseFeed(xml)
            return d, perr
        end, function(d, err)
            if d then
                C:saveSetting(feed.url, { items = d.items, time = os.time() })
                C:flush()
                showFeed(feed, d)
                if main then H.refill(main, "RSS reader", buildMain()) end
                return
            end
            local c = cached(feed.url)
            if c then
                showFeed(feed, c, "Offline / failed (" .. tostring(err) .. "). Showing cached items.")
            else
                H.info("Could not load feed:\n" .. tostring(err), 6)
            end
        end)
    end

    local function addFeed(url)
        url = H.trim(url)
        if url == "" then return end
        if not url:find("^https?://") then url = "https://" .. url end
        H.work("Checking feed...", function()
            local xml, err = H.fetch(url)
            if not xml then return nil, err end
            return parseFeed(xml)
        end, function(d, err)
            if not d then H.info("Not a usable feed:\n" .. tostring(err), 6); return end
            feeds[#feeds + 1] = { title = d.title or url, url = url }
            C:saveSetting(url, { items = d.items, time = os.time() }); C:flush()
            save()
            H.refill(main, "RSS reader", buildMain())
            H.info("Added: " .. (d.title or url) .. " (" .. #d.items .. " items)")
        end)
    end

    local function manage()
        local m
        local function build()
            local items = {}
            for i, f in ipairs(feeds) do
                items[#items + 1] = { text = f.title, mandatory = "remove", callback = function()
                    H.confirm("Remove feed \"" .. f.title .. "\"?", function()
                        table.remove(feeds, i)
                        C:saveSetting(f.url, nil); C:flush()
                        save()
                        H.refill(m, "Manage feeds (tap to remove)", build())
                        H.refill(main, "RSS reader", buildMain())
                    end, "Remove")
                end }
            end
            items[#items + 1] = { text = "Restore default feeds", bold = true, callback = function()
                for _i, df in ipairs(DEFAULT_FEEDS) do
                    local have = false
                    for _j, f in ipairs(feeds) do if f.url == df.url then have = true end end
                    if not have then feeds[#feeds + 1] = { title = df.title, url = df.url } end
                end
                save()
                H.refill(m, "Manage feeds (tap to remove)", build())
                H.refill(main, "RSS reader", buildMain())
            end }
            items[#items + 1] = { text = "Back", callback = function() UIManager:close(m) end }
            return items
        end
        m = H.menu{ title = "Manage feeds (tap to remove)", items = build(), per_page = 8, font_size = 26 }
    end

    buildMain = function()
        local items = {}
        for _i, f in ipairs(feeds) do
            local n = unreadCount(f.url)
            items[#items + 1] = { text = f.title, mandatory = n and (n .. " unread") or "not loaded",
                bold = n and n > 0 or false, callback = function() openFeed(f) end }
        end
        items[#items + 1] = { text = "Add feed...", bold = true, callback = function()
            H.input("Add feed URL", "https://example.com/feed.xml", addFeed)
        end }
        items[#items + 1] = { text = "Manage feeds", bold = true, callback = manage }
        items[#items + 1] = { text = "Exit", bold = true, callback = on_close }
        return items
    end

    main = H.menu{ title = "RSS reader", items = buildMain(), on_close = on_close, per_page = 9, font_size = 26,
        mandatory_font_size = 22 }
end)

-- exposed for offline testing
_G.KT_RSS_PARSE = parseFeed

return WidgetContainer:extend{ name = "kt_rss", is_doc_only = false }
