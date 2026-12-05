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

local BASE = "https://lobste.rs/"
local TTL = 600 -- seconds a cached list is considered fresh
local MAX_COMMENT_CACHE = 12

local LISTS = {
    { key = "hottest", label = "Hottest", path = "hottest" },
    { key = "newest", label = "Newest", path = "newest" },
}

local function parseTime(str)
    -- "2026-10-26T19:12:16.704-05:00" -> epoch seconds (UTC), pure arithmetic
    local y, mo, d, h, mi, se, rest = tostring(str or ""):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)(.*)$")
    if not y then return nil end
    y, mo, d = tonumber(y), tonumber(mo), tonumber(d)
    if mo <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * (mo + (mo > 2 and -3 or 9)) + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    local days = era * 146097 + doe - 719468
    local t = days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60 + tonumber(se)
    local sign, oh, om = rest:match("([%+%-])(%d+):(%d+)")
    if sign then
        local zone = (tonumber(oh) * 3600 + tonumber(om) * 60) * (sign == "-" and -1 or 1)
        t = t - zone
    end
    return t
end

local function age(ts)
    if not ts then return "" end
    local d = os.time() - ts
    if d < 0 then d = 0 end
    if d < 3600 then return math.max(1, math.floor(d / 60)) .. "m ago" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    return math.floor(d / 86400) .. "d ago"
end

local function domain(url)
    if not url or url == "" then return nil end
    local host = url:match("^https?://([^/]+)")
    if not host then return nil end
    return (host:gsub("^www%.", ""))
end

local function s(v)
    if type(v) == "string" then return v end
    return nil
end

-- Reduce a story JSON object to what we display and cache.
local function slimStory(st)
    local tags = {}
    if type(st.tags) == "table" then
        for _i, t in ipairs(st.tags) do if type(t) == "string" then tags[#tags + 1] = t end end
    end
    local sub = st.submitter_user
    if type(sub) == "table" then sub = sub.username end
    return {
        id = s(st.short_id), title = s(st.title) or "(untitled)", url = s(st.url) or "",
        score = tonumber(st.score) or 0, comments = tonumber(st.comment_count) or 0,
        tags = tags, by = s(sub) or "?", t = parseTime(st.created_at),
        desc = s(st.description_plain) or "", link = s(st.comments_url) or "",
    }
end

local function slimComments(data)
    local out = {}
    for _i, c in ipairs(data.comments or {}) do
        if type(c) == "table" and not c.is_deleted then
            local user = c.commenting_user
            if type(user) == "table" then user = user.username end
            out[#out + 1] = {
                depth = tonumber(c.depth) or 0, by = s(user) or "?", score = tonumber(c.score) or 0,
                t = parseTime(c.created_at),
                text = s(c.comment_plain) or H.html2text(s(c.comment) or ""),
                mod = c.is_moderated and true or nil,
            }
        end
    end
    return out
end

local function renderComments(story, comments)
    local out = { story.title, string.rep("=", 36), "" }
    local n = 0
    for _i, c in ipairs(comments) do
        if n >= 300 then out[#out + 1] = "... (truncated at 300 comments)"; break end
        n = n + 1
        local d = math.min(c.depth, 7)
        local indent = string.rep("   ", d)
        out[#out + 1] = string.format("%s[%s] %d pts, %s", indent, c.by, c.score, age(c.t))
        out[#out + 1] = H.wrap(c.text, math.max(22, 48 - d * 3), indent .. "| ")
        out[#out + 1] = ""
    end
    if n == 0 then out[#out + 1] = "(no comments yet)" end
    return table.concat(out, "\n")
end

H.register("lobsters", function(on_close)
    local S = H.settings("lobsters")
    local cache = S:readSetting("cache") or {}      -- key -> { t=, items={} }
    local ccache = S:readSetting("comments") or {}  -- id -> { t=, list={} }
    local cur = LISTS[1]
    local page = 1
    local menu

    local function save()
        S:saveSetting("cache", cache)
        S:saveSetting("comments", ccache)
        S:flush()
    end

    local showList

    -- Load list `lst` page n. force skips freshness check. Falls back to cached copy on failure.
    local function load(lst, n, force)
        local ck = lst.key .. ":" .. n
        local ent = cache[ck]
        if ent and not force and os.time() - (ent.at or 0) < TTL then
            return showList(lst, n, ent.items, false)
        end
        H.work("Loading " .. lst.label .. " page " .. n .. "...", function()
            local url = BASE .. lst.path .. ".json" .. (n > 1 and ("?page=" .. n) or "")
            local data, err = H.getJSON(url)
            if not data then return nil, err end
            local items = {}
            for _i, st in ipairs(data) do
                if type(st) == "table" then items[#items + 1] = slimStory(st) end
            end
            return items
        end, function(items, err)
            if not items then
                if ent then
                    H.info("Could not reach lobste.rs (" .. tostring(err) .. ").\nShowing the cached copy.", 4)
                    return showList(lst, n, ent.items, true)
                end
                return H.info("Could not load stories (" .. tostring(err) .. ").", 5)
            end
            -- keep cache small: at most 6 list pages
            local cnt = 0
            for _k in pairs(cache) do cnt = cnt + 1 end
            if cnt >= 6 and not cache[ck] then cache = {} end
            cache[ck] = { at = os.time(), items = items }
            save()
            showList(lst, n, items, false)
        end)
    end

    local function showComments(story)
        local ent = ccache[story.id]
        local function present(list, stale)
            H.viewer("Comments" .. (stale and " (cached)" or ""), renderComments(story, list), { font_size = 22 })
        end
        if ent and os.time() - (ent.at or 0) < TTL then return present(ent.list) end
        H.work("Loading comments...", function()
            local data, err = H.getJSON(BASE .. "s/" .. story.id .. ".json")
            if not data then return nil, err end
            return slimComments(data)
        end, function(list, err)
            if not list then
                if ent then
                    H.info("Could not reach lobste.rs.\nShowing cached comments.", 3)
                    return present(ent.list, true)
                end
                return H.info("Could not load comments (" .. tostring(err) .. ").", 5)
            end
            -- evict oldest if too many
            local ids, oldest, ot = 0, nil, math.huge
            for k, e in pairs(ccache) do
                ids = ids + 1
                if (e.at or 0) < ot then oldest, ot = k, e.at or 0 end
            end
            if ids >= MAX_COMMENT_CACHE and oldest then ccache[oldest] = nil end
            ccache[story.id] = { at = os.time(), list = list }
            save()
            present(list)
        end)
    end

    local function showStory(st)
        local L = {}
        L[#L + 1] = st.title
        L[#L + 1] = string.format("%d points | %d comments | %s | by %s", st.score, st.comments, age(st.t), st.by)
        if #st.tags > 0 then L[#L + 1] = "Tags: " .. table.concat(st.tags, ", ") end
        if st.url ~= "" then L[#L + 1] = st.url end
        if st.link ~= "" then L[#L + 1] = st.link end
        L[#L + 1] = string.rep("-", 36)
        if st.desc ~= "" then
            L[#L + 1] = st.desc
        elseif st.url ~= "" then
            L[#L + 1] = "(Link story. Tap Comments to read the discussion.)"
        else
            L[#L + 1] = "(No text.)"
        end
        H.viewer("Lobsters: " .. st.title:sub(1, 36), table.concat(L, "\n"), {
            font_size = 26,
            buttons = {{
                { text = "Comments (" .. st.comments .. ")", callback = function() showComments(st) end },
            }},
        })
    end

    showList = function(lst, n, items, stale)
        cur, page = lst, n
        local rows = {}
        local other = (lst.key == "hottest") and LISTS[2] or LISTS[1]
        rows[#rows + 1] = { text = "Switch to " .. other.label, bold = true, callback = function() load(other, 1) end }
        for i, st in ipairs(items) do
            local dom = domain(st.url)
            local meta = (#st.tags > 0 and ("[" .. table.concat(st.tags, ", ") .. "]  ") or "") ..
                st.by .. ", " .. age(st.t)
            rows[#rows + 1] = {
                text = string.format("%d. %s%s\n%s", (n - 1) * 25 + i, st.title, dom and ("  (" .. dom .. ")") or "", meta),
                mandatory = string.format("%d pts  %dc", st.score, st.comments),
                callback = function() showStory(st) end,
            }
        end
        if #items == 0 then
            rows[#rows + 1] = { text = "No stories on this page.", dim = true, select_enabled = false }
        end
        if n > 1 then
            rows[#rows + 1] = { text = "<< Previous page", bold = true, callback = function() load(lst, n - 1) end }
        end
        if #items >= 20 then
            rows[#rows + 1] = { text = "Next page >>", bold = true, callback = function() load(lst, n + 1) end }
        end
        rows[#rows + 1] = { text = "Reload", bold = true, callback = function() load(lst, n, true) end }
        rows[#rows + 1] = { text = "Exit", bold = true, callback = on_close }
        local title = "Lobsters - " .. lst.label .. (n > 1 and (" p" .. n) or "") .. (stale and " (cached)" or "")
        if menu then
            H.refill(menu, title, rows)
        else
            menu = H.menu{ title = title, items = rows, on_close = on_close, per_page = 6, font_size = 24,
                mandatory_font_size = 22, max_lines = 3 }
        end
    end

    -- Open the root menu right away so it exists, then load the front page into it.
    menu = H.menu{ title = "Lobsters", items = {
        { text = "Loading...", dim = true, select_enabled = false },
        { text = "Exit", bold = true, callback = on_close },
    }, on_close = on_close, per_page = 6, font_size = 24, mandatory_font_size = 22, max_lines = 3 }
    UIManager:nextTick(function() load(LISTS[1], 1) end)
    -- Test hook for the desktop harness: open the comments of story #N after start.
    local tn = tonumber(os.getenv("KT_LOB_COMMENTS") or "")
    if tn then
        UIManager:scheduleIn(5, function()
            local ent = cache["hottest:1"]
            if ent and ent.items[tn] then showComments(ent.items[tn]) end
        end)
    end
end)

return WidgetContainer:extend{ name = "kt_lobsters", is_doc_only = false }
