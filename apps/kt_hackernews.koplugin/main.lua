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

local FB = "https://hacker-news.firebaseio.com/v0/"
local PAGE = 30

local CATS = {
    { key = "top", label = "Top stories", ep = "topstories" },
    { key = "new", label = "New stories", ep = "newstories" },
    { key = "best", label = "Best stories", ep = "beststories" },
    { key = "ask", label = "Ask HN", ep = "askstories" },
    { key = "show", label = "Show HN", ep = "showstories" },
}

local function age(ts)
    ts = tonumber(ts)
    if not ts then return "" end
    local d = os.time() - ts
    if d < 0 then d = 0 end
    if d < 3600 then return math.max(1, math.floor(d / 60)) .. "m ago" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    return math.floor(d / 86400) .. "d ago"
end

local function domain(url)
    if not url then return nil end
    local host = url:match("^https?://([^/]+)")
    if not host then return nil end
    return (host:gsub("^www%.", ""))
end

local function cleanText(t)
    return H.html2text(t or "")
end

-- Firebase item (cached)
local item_cache = {}
local function getItem(id)
    if item_cache[id] then return item_cache[id] end
    local it = H.getJSON(FB .. "item/" .. id .. ".json")
    if it and type(it) == "table" then item_cache[id] = it end
    return it
end

-- Render a list of comment nodes {author=, text=, time=, children={}} into lines.
local function renderComments(nodes, depth, out, counter)
    for _i, c in ipairs(nodes or {}) do
        if counter.n >= 250 then
            counter.truncated = true
            return
        end
        if c.text and c.text ~= "" then
            counter.n = counter.n + 1
            local d = math.min(depth, 7)
            local indent = string.rep("   ", d)
            out[#out + 1] = string.format("%s[%s] %s", indent, c.author or "?", age(c.time))
            out[#out + 1] = H.wrap(cleanText(c.text), math.max(22, 48 - d * 3), indent .. "| ")
            out[#out + 1] = ""
        end
        renderComments(c.children, depth + 1, out, counter)
    end
end

-- Comment tree via Algolia (one request); falls back to a bounded Firebase crawl.
local function loadComments(story)
    local data = H.getJSON("https://hn.algolia.com/api/v1/items/" .. story.id)
    if data and type(data.children) == "table" then
        local function conv(n)
            local c = { author = n.author, text = n.text, time = n.created_at_i, children = {} }
            for _i, ch in ipairs(n.children or {}) do c.children[#c.children + 1] = conv(ch) end
            return c
        end
        local roots = {}
        for _i, ch in ipairs(data.children) do roots[#roots + 1] = conv(ch) end
        return roots
    end
    -- fallback: Firebase, limited breadth/depth
    local budget = 40
    local function crawl(ids, depth, limit)
        local res = {}
        for i, id in ipairs(ids or {}) do
            if i > limit or budget <= 0 then break end
            budget = budget - 1
            local it = getItem(id)
            if it and not it.deleted and not it.dead then
                local c = { author = it.by, text = it.text, time = it.time, children = {} }
                if depth < 2 and it.kids then c.children = crawl(it.kids, depth + 1, 4) end
                res[#res + 1] = c
            end
        end
        return res
    end
    return crawl(story.kids, 0, 12)
end

local function showStory(story)
    local lines = {}
    lines[#lines + 1] = story.title or "(untitled)"
    lines[#lines + 1] = string.format("%d points by %s | %s | %d comments", story.score or 0, story.by or "?",
        age(story.time), story.descendants or 0)
    if story.url then lines[#lines + 1] = story.url end
    lines[#lines + 1] = string.rep("-", 36)
    local body = cleanText(story.text)
    if body ~= "" then
        lines[#lines + 1] = body
    elseif story.url then
        lines[#lines + 1] = "(Link story - no text. Tap Comments to read the discussion.)"
    else
        lines[#lines + 1] = "(No text.)"
    end
    local viewer
    viewer = H.viewer("HN: " .. (story.title or ""):sub(1, 40), table.concat(lines, "\n"), {
        font_size = 26,
        buttons = {{
            { text = "Comments (" .. (story.descendants or 0) .. ")", callback = function()
                if (story.descendants or 0) == 0 and not story.kids then
                    H.info("No comments yet.")
                    return
                end
                H.work("Loading comments...", function() return loadComments(story) end, function(roots)
                    local out = {}
                    local counter = { n = 0 }
                    out[#out + 1] = story.title or ""
                    out[#out + 1] = string.rep("=", 36)
                    out[#out + 1] = ""
                    renderComments(roots, 0, out, counter)
                    if counter.n == 0 then out[#out + 1] = "(no comments could be loaded)" end
                    if counter.truncated then out[#out + 1] = "... (truncated at 250 comments)" end
                    H.viewer("Comments", table.concat(out, "\n"), { font_size = 22 })
                end)
            end },
        }},
    })
end

H.register("hackernews", function(on_close)
    local S = H.settings("hackernews")
    local lists = {} -- key -> ids

    local showList

    local function loadPage(cat, offset)
        H.work("Loading stories " .. (offset + 1) .. "-" .. (offset + PAGE) .. "...", function()
            if not lists[cat.key] or offset == 0 then
                local ids, err = H.getJSON(FB .. cat.ep .. ".json")
                if not ids then error(err or "no data", 0) end
                lists[cat.key] = ids
            end
            local ids = lists[cat.key]
            local stories = {}
            local failures = 0
            for i = offset + 1, math.min(offset + PAGE, #ids) do
                local it = getItem(ids[i])
                if it and not it.deleted and not it.dead then
                    stories[#stories + 1] = it
                else
                    failures = failures + 1
                    if failures > 8 and #stories == 0 then error("network failure", 0) end
                end
            end
            return stories, #ids
        end, function(stories, total)
            if not stories then return end
            showList(cat, offset, stories, total)
        end)
    end

    local cur_menu
    showList = function(cat, offset, stories, total)
        local items = {}
        for i, st in ipairs(stories) do
            local dom = domain(st.url)
            items[#items + 1] = {
                text = string.format("%d. %s%s", offset + i, st.title or "(untitled)", dom and ("  (" .. dom .. ")") or ""),
                mandatory = string.format("%d | %dc", st.score or 0, st.descendants or 0),
                callback = function() showStory(st) end,
            }
        end
        if #stories == 0 then
            items[#items + 1] = { text = "No stories loaded.", dim = true, select_enabled = false }
        end
        if offset > 0 then
            items[#items + 1] = { text = "<< Previous " .. PAGE, bold = true, callback = function()
                if cur_menu then UIManager:close(cur_menu) end
                loadPage(cat, offset - PAGE)
            end }
        end
        if offset + PAGE < total then
            items[#items + 1] = { text = "Next " .. PAGE .. " >>", bold = true, callback = function()
                if cur_menu then UIManager:close(cur_menu) end
                loadPage(cat, offset + PAGE)
            end }
        end
        items[#items + 1] = { text = "Reload", bold = true, callback = function()
            if cur_menu then UIManager:close(cur_menu) end
            lists[cat.key] = nil
            for _i, st in ipairs(stories) do item_cache[st.id] = nil end
            loadPage(cat, offset)
        end }
        cur_menu = H.menu{
            title = string.format("%s  %d-%d", cat.label, offset + 1, offset + #stories),
            items = items, per_page = 7, font_size = 24, mandatory_font_size = 22,
        }
    end

    local items = {}
    for _i, cat in ipairs(CATS) do
        items[#items + 1] = { text = cat.label, bold = true, callback = function() loadPage(cat, 0) end }
    end
    items[#items + 1] = { text = "Exit", bold = true, callback = on_close }
    H.menu{ title = "Hacker News", items = items, on_close = on_close, per_page = 8, font_size = 28 }
end)

return WidgetContainer:extend{ name = "kt_hackernews", is_doc_only = false }
