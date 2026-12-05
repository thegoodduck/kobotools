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

-- ===== arXiv latest papers =====
local API = "https://export.arxiv.org/api/query"
local PAGE = 25
local TTL = 1800 -- seconds a cached list stays fresh
local MAX_CACHE = 8

-- { label, search_query, description }
local CATS = {
    { "cs.AI", "cat:cs.AI", "Artificial Intelligence" },
    { "cs.CL", "cat:cs.CL", "Computation and Language" },
    { "cs.LG", "cat:cs.LG", "Machine Learning" },
    { "cs.CV", "cat:cs.CV", "Computer Vision" },
    { "cs.CR", "cat:cs.CR", "Cryptography and Security" },
    { "cs.RO", "cat:cs.RO", "Robotics" },
    { "cs.SE", "cat:cs.SE", "Software Engineering" },
    { "cs.DS", "cat:cs.DS", "Data Structures and Algorithms" },
    { "stat.ML", "cat:stat.ML", "Machine Learning (statistics)" },
    { "math.CO", "cat:math.CO", "Combinatorics" },
    { "math.PR", "cat:math.PR", "Probability" },
    { "math.NT", "cat:math.NT", "Number Theory" },
    { "physics", "cat:physics*", "All physics.* subjects" },
    { "astro-ph", "cat:astro-ph*", "Astrophysics" },
    { "quant-ph", "cat:quant-ph", "Quantum Physics" },
    { "hep-th", "cat:hep-th", "High Energy Physics - Theory" },
    { "cond-mat", "cat:cond-mat*", "Condensed Matter" },
    { "q-bio", "cat:q-bio*", "Quantitative Biology" },
    { "q-fin", "cat:q-fin*", "Quantitative Finance" },
    { "econ", "cat:econ*", "Economics" },
}

local function collapse(sx)
    sx = H.decodeEntities(sx or "")
    sx = sx:gsub("%s+", " ")
    return H.trim(sx)
end

local function dateOf(iso)
    return tostring(iso or ""):match("^(%d%d%d%d%-%d%d%-%d%d)") or ""
end

-- Parse an Atom feed with plain Lua patterns. Returns items, total.
local function parseFeed(xml)
    local items = {}
    local total = tonumber(xml:match("<opensearch:totalResults[^>]*>(%d+)<")) or nil
    for body in xml:gmatch("<entry>(.-)</entry>") do
        local authors = {}
        for name in body:gmatch("<author>%s*<name>(.-)</name>") do authors[#authors + 1] = collapse(name) end
        local cats = {}
        for term in body:gmatch('<category[^>]-term="([^"]+)"') do cats[#cats + 1] = term end
        local id = body:match("<id>(.-)</id>") or ""
        items[#items + 1] = {
            id = (id:gsub("^https?://arxiv%.org/abs/", "")),
            title = collapse(body:match("<title>(.-)</title>")),
            summary = collapse(body:match("<summary>(.-)</summary>")),
            authors = authors,
            cats = cats,
            primary = body:match('<arxiv:primary_category[^>]-term="([^"]+)"') or cats[1] or "",
            published = dateOf(body:match("<published>(.-)</published>")),
            updated = dateOf(body:match("<updated>(.-)</updated>")),
            comment = collapse(body:match("<arxiv:comment[^>]*>(.-)</arxiv:comment>") or ""),
        }
    end
    return items, total
end

local function authorLine(a, maxn)
    if #a == 0 then return "unknown" end
    local out = {}
    for i = 1, math.min(#a, maxn) do out[#out + 1] = a[i] end
    local s = table.concat(out, ", ")
    if #a > maxn then s = s .. " et al." end
    return s
end

H.register("arxiv", function(on_close)
    local S = H.settings("arxiv")
    local cache = S:readSetting("cache") or {}        -- key -> { at, items, total }
    local recent = S:readSetting("recent") or {}      -- list of { label, q }
    local menu

    local function save()
        S:saveSetting("cache", cache)
        S:saveSetting("recent", recent)
        S:flush()
    end

    local showHome, showList

    local function remember(label, q)
        for i = #recent, 1, -1 do
            if recent[i].q == q then table.remove(recent, i) end
        end
        table.insert(recent, 1, { label = label, q = q })
        while #recent > 6 do table.remove(recent) end
    end

    local function showPaper(p)
        local L = {}
        L[#L + 1] = p.title
        L[#L + 1] = string.rep("-", 36)
        L[#L + 1] = "Authors: " .. (#p.authors > 0 and table.concat(p.authors, ", ") or "unknown")
        L[#L + 1] = "Submitted: " .. p.published .. (p.updated ~= p.published and ("   Updated: " .. p.updated) or "")
        L[#L + 1] = "Subjects: " .. (#p.cats > 0 and table.concat(p.cats, ", ") or p.primary)
        L[#L + 1] = "arXiv: " .. p.id
        if p.comment ~= "" then L[#L + 1] = "Note: " .. p.comment end
        L[#L + 1] = ""
        L[#L + 1] = "Abstract"
        L[#L + 1] = string.rep("-", 36)
        L[#L + 1] = p.summary ~= "" and p.summary or "(no abstract)"
        L[#L + 1] = ""
        L[#L + 1] = "https://arxiv.org/abs/" .. p.id:gsub("v%d+$", "")
        H.viewer("arXiv " .. (p.id:gsub("v%d+$", "")), table.concat(L, "\n"), { font_size = 26 })
    end

    -- label: heading, q: search_query value (already URL-safe), start: offset
    local function load(label, q, start, force)
        start = start or 0
        local ck = q .. "@" .. start
        local ent = cache[ck]
        if ent and not force and os.time() - (ent.at or 0) < TTL then
            return showList(label, q, start, ent.items, ent.total, false)
        end
        H.work("Loading " .. label .. "...", function()
            local url = string.format("%s?search_query=%s&sortBy=submittedDate&sortOrder=descending&start=%d&max_results=%d",
                API, q, start, PAGE)
            local body, err = H.fetch(url)
            if not body then return nil, err end
            if not body:find("<feed", 1, true) then return nil, "unexpected response" end
            local items, total = parseFeed(body)
            return { items = items, total = total }
        end, function(res, err)
            if not res then
                if ent then
                    H.info("Could not reach arXiv (" .. tostring(err) .. ").\nShowing the cached copy.", 4)
                    return showList(label, q, start, ent.items, ent.total, true)
                end
                H.info("Could not load papers (" .. tostring(err) .. ").\narXiv allows about 1 request per 3 seconds.", 5)
                return showHome()
            end
            local cnt = 0
            for _k in pairs(cache) do cnt = cnt + 1 end
            if cnt >= MAX_CACHE and not cache[ck] then cache = {} end
            cache[ck] = { at = os.time(), items = res.items, total = res.total }
            if start == 0 then remember(label, q) end
            save()
            showList(label, q, start, res.items, res.total, false)
        end)
    end

    showList = function(label, q, start, items, total, stale)
        local rows = {}
        rows[#rows + 1] = { text = "<< Categories and search", bold = true, callback = function() showHome() end }
        for i, p in ipairs(items) do
            rows[#rows + 1] = {
                text = string.format("%s  -  %s", p.title, authorLine(p.authors, 2)),
                mandatory = p.primary .. "  " .. p.published:sub(6),
                callback = function() showPaper(p) end,
            }
        end
        if #items == 0 then
            rows[#rows + 1] = { text = "No papers found.", dim = true, select_enabled = false }
        end
        if start > 0 then
            rows[#rows + 1] = { text = "<< Newer " .. PAGE, bold = true, callback = function() load(label, q, math.max(0, start - PAGE)) end }
        end
        if #items >= PAGE then
            rows[#rows + 1] = { text = "Older " .. PAGE .. " >>", bold = true, callback = function() load(label, q, start + PAGE) end }
        end
        rows[#rows + 1] = { text = "Reload", bold = true, callback = function() load(label, q, start, true) end }
        rows[#rows + 1] = { text = "Exit", bold = true, callback = on_close }
        local title = label .. (stale and " (cached)" or "")
        if total then title = title .. " - " .. start + 1 .. "-" .. start + #items .. " of " .. total end
        H.refill(menu, title, rows)
    end

    local function search()
        H.input("Search arXiv", "e.g. diffusion models", function(txt)
            txt = H.trim(txt)
            if txt == "" then return end
            local parts = {}
            for w in txt:gmatch("%S+") do parts[#parts + 1] = "all:" .. H.urlencode(w) end
            load("Search: " .. txt, table.concat(parts, "+AND+"), 0, true)
        end)
    end

    local function customCategory()
        H.input("Category or archive", "e.g. cs.RO, math.AG, astro-ph, hep-*", function(txt)
            txt = H.trim(txt)
            if txt == "" or not txt:match("^[%w%.%-%*]+$") then
                return H.info("Enter a category like cs.RO or an archive like astro-ph.", 4)
            end
            load(txt, "cat:" .. txt, 0)
        end)
    end

    showHome = function()
        local rows = {}
        rows[#rows + 1] = { text = "Search papers...", bold = true, callback = search }
        rows[#rows + 1] = { text = "Custom category...", bold = true, callback = customCategory }
        for _i, r in ipairs(recent) do
            rows[#rows + 1] = { text = "Recent: " .. r.label, callback = function() load(r.label, r.q, 0) end }
        end
        for _i, c in ipairs(CATS) do
            rows[#rows + 1] = { text = c[1] .. "  -  " .. c[3], callback = function() load(c[1], c[2], 0) end }
        end
        rows[#rows + 1] = { text = "Exit", bold = true, callback = on_close }
        H.refill(menu, "arXiv - latest papers", rows)
    end

    menu = H.menu{ title = "arXiv", items = {
        { text = "Loading...", dim = true, select_enabled = false },
        { text = "Exit", bold = true, callback = on_close },
    }, on_close = on_close, per_page = 7, font_size = 24, mandatory_font_size = 20, max_lines = 4 }
    UIManager:nextTick(function()
        showHome()
        -- Test hooks for the desktop harness: KT_ARXIV_CAT=<cat> opens a list, KT_ARXIV_PAPER=N then opens paper N.
        local tc = os.getenv("KT_ARXIV_CAT")
        if tc and tc ~= "" then
            load(tc, "cat:" .. tc, 0)
            local pn = tonumber(os.getenv("KT_ARXIV_PAPER") or "")
            if pn then
                UIManager:scheduleIn(5, function()
                    local ent = cache["cat:" .. tc .. "@0"]
                    if ent and ent.items[pn] then showPaper(ent.items[pn]) end
                end)
            end
        end
    end)
end)

return WidgetContainer:extend{ name = "kt_arxiv", is_doc_only = false }
