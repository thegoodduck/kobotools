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

local URLS = {
    "https://api.wikimedia.org/feed/v1/wikipedia/en/onthisday/all/%02d/%02d",
    "https://en.wikipedia.org/api/rest_v1/feed/onthisday/all/%02d/%02d",
}
local UA = "kobotools-onthisday/1.0 (KOReader plugin on a Kobo e-reader; personal, low-volume use)"
local TABS = {
    { key = "events", label = "Events" },
    { key = "births", label = "Births" },
    { key = "deaths", label = "Deaths" },
    { key = "holidays", label = "Holidays" },
}
local MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August",
    "September", "October", "November", "December" }
local MAX_AGE = 30 * 86400
local MAX_FILES = 60

local function yearStr(y)
    if type(y) ~= "number" then return nil end
    if y < 0 then return (-y) .. " BC" end
    return tostring(y)
end

local function clean(s)
    s = tostring(s or ""):gsub("%s*\n%s*", " ")
    return H.decodeEntities(s)
end

-- Reduce the API reply to {events={{year,text,pages={titles}}...}, births=..., deaths=..., holidays=...}
local function parse(data)
    local out = {}
    for _i, tab in ipairs(TABS) do
        local list = {}
        for _j, e in ipairs(type(data[tab.key]) == "table" and data[tab.key] or {}) do
            if type(e) == "table" and type(e.text) == "string" then
                local titles = {}
                for _k, p in ipairs(type(e.pages) == "table" and e.pages or {}) do
                    local t = type(p) == "table" and type(p.titles) == "table" and p.titles.normalized
                    if type(t) == "string" and #titles < 2 then titles[#titles + 1] = t end
                end
                list[#list + 1] = { year = type(e.year) == "number" and e.year or nil,
                    text = clean(e.text):sub(1, 400), pages = titles }
            end
        end
        out[tab.key] = list
    end
    return out
end

local function buildText(data, tab, m, d)
    local list = data[tab.key] or {}
    local L = {}
    L[#L + 1] = MONTHS[m] .. " " .. d .. " - " .. tab.label .. " (" .. #list .. ")"
    L[#L + 1] = string.rep("=", 24)
    if #list == 0 then
        L[#L + 1] = ""
        L[#L + 1] = "(nothing listed)"
    end
    for _i, e in ipairs(list) do
        L[#L + 1] = ""
        local y = yearStr(e.year)
        L[#L + 1] = (y and (y .. "  -  ") or "*  ") .. e.text
        if #e.pages > 0 then L[#L + 1] = "     > " .. table.concat(e.pages, "; ") end
    end
    L[#L + 1] = ""
    L[#L + 1] = "Source: Wikipedia, On this day"
    return table.concat(L, "\n")
end

H.register("onthisday", function(on_close)
    local TextViewer = require("ui/widget/textviewer")
    local lfs = require("libs/libkoreader-lfs")
    local dir
    do
        local K = package.loaded["kt_common"]
        local ok, dd = pcall(function() return K.dataDir("onthisday") end)
        dir = ok and dd or "/tmp/kobotools-onthisday"
        pcall(lfs.mkdir, dir)
    end

    local now = os.date("*t")
    local st = { m = now.month, d = now.day, tab = 1, data = nil, err = nil }
    local mem = {}
    local viewer

    local function dayFile(m, d) return string.format("%s/day_%02d-%02d.lua", dir, m, d) end

    local function prune()
        local files = {}
        pcall(function()
            for f in lfs.dir(dir) do
                if f:find("^day_") then
                    local a = lfs.attributes(dir .. "/" .. f)
                    if a then files[#files + 1] = { path = dir .. "/" .. f, t = a.modification or 0 } end
                end
            end
        end)
        if #files > MAX_FILES then
            table.sort(files, function(a, b) return a.t > b.t end)
            for i = MAX_FILES + 1, #files do os.remove(files[i].path) end
        end
    end

    local function readCache(m, d)
        local ok, DS = pcall(function() return require("luasettings"):open(dayFile(m, d)) end)
        if not ok then return nil end
        local data, fetched = DS:readSetting("data"), DS:readSetting("fetched")
        if type(data) == "table" and data.events then return data, fetched or 0 end
    end

    local function writeCache(m, d, data)
        pcall(function()
            local DS = require("luasettings"):open(dayFile(m, d))
            DS:saveSetting("data", data)
            DS:saveSetting("fetched", os.time())
            DS:flush()
        end)
        prune()
    end

    local function fetchDay(m, d)
        local lasterr = "no data"
        for _i, fmt in ipairs(URLS) do
            local body, err = H.fetch(string.format(fmt, m, d), {
                ["User-Agent"] = UA, ["Accept"] = "application/json", ["Accept-Encoding"] = "identity" })
            if body then
                local ok, data = pcall(function() return require("json").decode(body) end)
                if ok and type(data) == "table" and (data.events or data.births) then return parse(data) end
                lasterr = "bad response"
            else
                lasterr = err
            end
        end
        return nil, lasterr
    end

    local render

    -- Make sure st.data holds (m, d); then render. force = ignore cache.
    local function load(force)
        local key = st.m .. "-" .. st.d
        if not force and mem[key] then
            st.data, st.err = mem[key], nil
            return render()
        end
        local cached, fetched
        if not force then
            cached, fetched = readCache(st.m, st.d)
            if cached and os.time() - fetched < MAX_AGE then
                mem[key] = cached
                st.data, st.err = cached, nil
                return render()
            end
        else
            cached = select(1, readCache(st.m, st.d))
        end
        local m, d = st.m, st.d
        H.work("Loading " .. MONTHS[m] .. " " .. d .. "...", function()
            return fetchDay(m, d)
        end, function(data, err)
            if m ~= st.m or d ~= st.d then return end
            if data then
                mem[key] = data
                writeCache(m, d, data)
                st.data, st.err = data, nil
            elseif cached then
                H.info("Offline - showing the saved copy.\n(" .. tostring(err) .. ")", 4)
                st.data, st.err = cached, nil
            else
                st.data, st.err = nil, tostring(err)
            end
            render()
        end)
    end

    local function shift(delta)
        local t = os.time{ year = 2024, month = st.m, day = st.d + delta, hour = 12 } -- 2024: leap year
        local r = os.date("*t", t)
        st.m, st.d = r.month, r.day
        load(false)
    end

    local function shortDate(delta)
        local r = os.date("*t", os.time{ year = 2024, month = st.m, day = st.d + delta, hour = 12 })
        return MONTHS[r.month]:sub(1, 3) .. " " .. r.day
    end

    render = function()
        local text
        if st.data then
            text = buildText(st.data, TABS[st.tab], st.m, st.d)
        else
            text = "Could not load " .. MONTHS[st.m] .. " " .. st.d .. ".\n\n" .. tostring(st.err) ..
                "\n\nCheck Wi-Fi and tap Reload."
        end
        local tabrow = {}
        for i, tab in ipairs(TABS) do
            tabrow[#tabrow + 1] = { text = (i == st.tab) and ("[ " .. tab.label .. " ]") or tab.label, callback = function()
                if i ~= st.tab then st.tab = i; render() end
            end }
        end
        local navrow = {
            { text = "< " .. shortDate(-1), callback = function() shift(-1) end },
            { text = "Reload", callback = function() load(true) end },
            { text = shortDate(1) .. " >", callback = function() shift(1) end },
        }
        local old = viewer
        viewer = TextViewer:new{
            title = "On this day: " .. MONTHS[st.m] .. " " .. st.d,
            text = text,
            width = Screen:getWidth(),
            height = Screen:getHeight(),
            text_type = "general",
            text_types = { general = { monospace_font = false, font_size = 26, justified = false } },
            buttons_table = { tabrow, navrow },
            add_default_buttons = true,
            close_callback = on_close,
            auto_para_direction = true,
        }
        UIManager:show(viewer)
        if old then UIManager:close(old) end
    end

    load(false)
end)

return WidgetContainer:extend{ name = "kt_onthisday", is_doc_only = false }
