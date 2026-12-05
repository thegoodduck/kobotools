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

local PAGE = 20
local DEFAULT_INSTANCE = "mastodon.social"

local function parseTime(str)
    local y, mo, d, h, mi, se = tostring(str or ""):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
    if not y then return nil end
    y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
    if mo <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * (mo + (mo > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    local days = era * 146097 + doe - 719468
    return days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(se)
end

local function age(ts)
    if not ts then return "" end
    local d = os.time() - ts
    if d < 0 then d = 0 end
    if d < 60 then return "now" end
    if d < 3600 then return math.floor(d / 60) .. "m" end
    if d < 86400 then return math.floor(d / 3600) .. "h" end
    return math.floor(d / 86400) .. "d"
end

local function str(v)
    if type(v) == "string" then return v end
    return nil
end

-- Mastodon HTML -> plain text (mentions/hashtags without URLs, links shown as URL).
local function toText(html)
    html = html or ""
    html = html:gsub("<a%s([^>]*)>(.-)</a>", function(attrs, inner)
        local href = attrs:match("href%s*=%s*\"([^\"]*)\"") or attrs:match("href%s*=%s*'([^']*)'")
        if attrs:find("mention") or attrs:find("hashtag") then
            return (inner:gsub("<[^>]*>", ""))
        end
        if inner:find("invisible") or inner:find("ellipsis") then
            local shown = inner:gsub("<span[^>]-class=\"invisible\"[^>]*>.-</span>", "")
            shown = shown:gsub("<[^>]*>", "")
            if inner:find("ellipsis") then shown = shown .. "..." end
            return shown
        end
        local plain = inner:gsub("<[^>]*>", "")
        if href and href ~= plain and href:find("^https?://") then return plain .. " [" .. href .. "]" end
        return plain
    end)
    return H.html2text(html)
end

local function slim(st)
    local boosted_by
    if type(st.reblog) == "table" then
        local a = st.account or {}
        boosted_by = str(a.display_name) ~= "" and str(a.display_name) or str(a.acct)
        boosted_by = boosted_by or str(a.acct) or "?"
        st = st.reblog
    end
    local a = type(st.account) == "table" and st.account or {}
    local media = {}
    if type(st.media_attachments) == "table" then
        for _i, m in ipairs(st.media_attachments) do
            if type(m) == "table" then
                media[#media + 1] = (str(m.type) or "media") .. (str(m.description) and (": " .. m.description) or "")
            end
        end
    end
    local name = str(a.display_name)
    if not name or name == "" then name = str(a.username) or "?" end
    local poll
    if type(st.poll) == "table" and type(st.poll.options) == "table" then
        poll = {}
        for _i, o in ipairs(st.poll.options) do
            poll[#poll + 1] = (str(o.title) or "?") .. " (" .. (tonumber(o.votes_count) or 0) .. ")"
        end
    end
    return {
        id = str(st.id), name = name, acct = str(a.acct) or "?",
        text = toText(str(st.content)), cw = str(st.spoiler_text) or "",
        t = parseTime(st.created_at), boosts = tonumber(st.reblogs_count) or 0,
        favs = tonumber(st.favourites_count) or 0, replies = tonumber(st.replies_count) or 0,
        url = str(st.url) or "", media = media, poll = poll, boosted_by = boosted_by,
        lang = str(st.language),
    }
end

-- Drop emoji (4-byte UTF-8, not in the e-ink font) and newlines from display names.
local function cleanName(name)
    name = name:gsub("[\240-\247][\128-\191]*", ""):gsub("[\r\n]+", " ")
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    return name
end

H.register("mastodon", function(on_close)
    local S = H.settings("mastodon")
    local instance = S:readSetting("instance") or DEFAULT_INSTANCE
    local tag = S:readSetting("tag") or "linux"
    local tab = S:readSetting("tab") or "trending"
    local cache = S:readSetting("cache") or {}
    -- Test hooks for the desktop harness.
    if (os.getenv("KT_MASTO_TAB") or "") ~= "" then tab = os.getenv("KT_MASTO_TAB") end
    if (os.getenv("KT_MASTO_INSTANCE") or "") ~= "" then instance = os.getenv("KT_MASTO_INSTANCE") end
    local menu
    local stack = {} -- max_id values for pages we've left (for "Previous")
    local cur_max, cur_offset = nil, 0

    local function saveAll()
        S:saveSetting("instance", instance)
        S:saveSetting("tag", tag)
        S:saveSetting("tab", tab)
        S:saveSetting("cache", cache)
        S:flush()
    end

    local function tabLabel()
        if tab == "local" then return "Local" end
        if tab == "trending" then return "Trending" end
        return "#" .. tag
    end

    local function endpoint(max_id, offset)
        local q
        if tab == "local" then
            q = "/api/v1/timelines/public?local=true&limit=" .. PAGE .. (max_id and ("&max_id=" .. max_id) or "")
        elseif tab == "trending" then
            q = "/api/v1/trends/statuses?limit=" .. PAGE .. "&offset=" .. (offset or 0)
        else
            q = "/api/v1/timelines/tag/" .. H.urlencode(tag) .. "?limit=" .. PAGE .. (max_id and ("&max_id=" .. max_id) or "")
        end
        return "https://" .. instance .. q
    end

    local showList, load, chooseTab

    local function showStatus(st)
        local L = {}
        if st.boosted_by then L[#L + 1] = "Boosted by " .. st.boosted_by end
        L[#L + 1] = cleanName(st.name) .. "  @" .. st.acct
        L[#L + 1] = string.format("%s ago | %d boosts | %d favs | %d replies", age(st.t), st.boosts, st.favs, st.replies)
        L[#L + 1] = string.rep("-", 36)
        if st.cw ~= "" then L[#L + 1] = "[CW: " .. st.cw .. "]"; L[#L + 1] = "" end
        L[#L + 1] = st.text ~= "" and st.text or "(no text)"
        if st.poll then
            L[#L + 1] = ""
            L[#L + 1] = "Poll: " .. table.concat(st.poll, " / ")
        end
        for _i, m in ipairs(st.media) do L[#L + 1] = "[" .. m .. "]" end
        if st.url ~= "" then L[#L + 1] = ""; L[#L + 1] = st.url end
        H.viewer(cleanName(st.name):sub(1, 40), table.concat(L, "\n"), { font_size = 26 })
    end

    showList = function(items, max_id, offset, stale)
        cur_max, cur_offset = max_id, offset
        local rows = {}
        rows[#rows + 1] = { text = string.format("%s on %s - tap to change", tabLabel(), instance), bold = true,
            callback = chooseTab }
        for _i, st in ipairs(items) do
            local head = cleanName(st.name) .. " @" .. st.acct .. " - " .. age(st.t)
            if st.boosted_by then head = head .. " (boosted)" end
            local body = st.text:gsub("[\240-\247][\128-\191]*", ""):gsub("%s+", " ")
            if st.cw ~= "" then body = "[CW: " .. st.cw .. "]" end
            rows[#rows + 1] = {
                text = head .. "\n" .. body:sub(1, 220),
                mandatory = string.format("%d boost  %d fav", st.boosts, st.favs),
                callback = function() showStatus(st) end,
            }
        end
        if #items == 0 then
            rows[#rows + 1] = { text = "Nothing here.", dim = true, select_enabled = false }
        end
        if #stack > 0 then
            rows[#rows + 1] = { text = "<< Newer", bold = true, callback = function()
                local prev = table.remove(stack)
                load(prev.max_id, prev.offset)
            end }
        end
        if #items >= 10 then
            rows[#rows + 1] = { text = "Older >>", bold = true, callback = function()
                stack[#stack + 1] = { max_id = cur_max, offset = cur_offset }
                load(items[#items].id, offset + PAGE)
            end }
        end
        rows[#rows + 1] = { text = "Reload", bold = true, callback = function() stack = {}; load(nil, 0, true) end }
        rows[#rows + 1] = { text = "Exit", bold = true, callback = on_close }
        local title = "Mastodon - " .. tabLabel() .. (stale and " (cached)" or "")
        if menu then H.refill(menu, title, rows) end
    end

    load = function(max_id, offset)
        offset = offset or 0
        local ck = instance .. "|" .. tabLabel() .. "|" .. (max_id or "") .. "|" .. offset
        local url = endpoint(max_id, offset)
        H.work("Loading " .. tabLabel() .. "...", function()
            local data, err = H.getJSON(url)
            if not data then return nil, err end
            local items = {}
            for _i, st in ipairs(data) do
                if type(st) == "table" then items[#items + 1] = slim(st) end
            end
            return items
        end, function(items, err)
            if not items then
                local ent = cache[ck]
                if ent then
                    H.info("Could not reach " .. instance .. " (" .. tostring(err) .. ").\nShowing cached copy.", 4)
                    return showList(ent.items, max_id, offset, true)
                end
                if tostring(err):find("401") or tostring(err):find("403") then
                    return H.info(instance .. " requires login for this timeline (" .. err ..
                        ").\nTry another tab or another instance, e.g. fosstodon.org.", 7)
                end
                return H.info("Could not load " .. tabLabel() .. " (" .. tostring(err) .. ").", 6)
            end
            -- keep at most 8 cached pages
            local n, oldest, ot = 0, nil, math.huge
            for k, e in pairs(cache) do
                n = n + 1
                if (e.at or 0) < ot then oldest, ot = k, e.at or 0 end
            end
            if n >= 8 and not cache[ck] and oldest then cache[oldest] = nil end
            cache[ck] = { at = os.time(), items = items }
            saveAll()
            showList(items, max_id, offset, false)
        end)
    end

    local function setTab(t)
        tab = t
        stack = {}
        saveAll()
        load(nil, 0)
    end

    chooseTab = function()
        local ButtonDialog = require("ui/widget/buttondialog")
        local dlg
        local function b(text, cb)
            return { { text = text, callback = function() UIManager:close(dlg); cb() end } }
        end
        dlg = ButtonDialog:new{
            title = "Instance: " .. instance,
            buttons = {
                b("Local timeline" .. (tab == "local" and "  *" or ""), function() setTab("local") end),
                b("Trending posts" .. (tab == "trending" and "  *" or ""), function() setTab("trending") end),
                b("Hashtag #" .. tag .. (tab == "tag" and "  *" or ""), function() setTab("tag") end),
                b("Change hashtag...", function()
                    H.input("Hashtag", "without #", function(t)
                        t = H.trim(t):gsub("^#", "")
                        if t == "" then return end
                        tag = t
                        setTab("tag")
                    end, tag)
                end),
                b("Change instance...", function()
                    H.input("Mastodon instance", "e.g. fosstodon.org", function(t)
                        t = H.trim(t):gsub("^https?://", ""):gsub("/.*$", "")
                        if t == "" then return end
                        instance = t:lower()
                        setTab(tab)
                    end, instance)
                end),
                b("Exit", on_close),
            },
        }
        UIManager:show(dlg)
    end

    menu = H.menu{ title = "Mastodon", items = {
        { text = "Loading...", dim = true, select_enabled = false },
        { text = "Exit", bold = true, callback = on_close },
    }, on_close = on_close, per_page = 6, font_size = 24, mandatory_font_size = 20, max_lines = 4 }
    UIManager:nextTick(function() load(nil, 0) end)

    -- Test hooks for the desktop harness.
    local to = tonumber(os.getenv("KT_MASTO_OPEN") or "")
    if to then
        UIManager:scheduleIn(6, function()
            for _k, e in pairs(cache) do if e.items[to] then return showStatus(e.items[to]) end end
        end)
    end
end)

return WidgetContainer:extend{ name = "kt_mastodon", is_doc_only = false }
