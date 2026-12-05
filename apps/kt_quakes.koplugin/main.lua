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

local FEEDS = {
    day = { label = "M2.5+ past day", url = "https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/2.5_day.geojson" },
    week = { label = "M4.5+ past week", url = "https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/4.5_week.geojson" },
}
local FRESH = 600 -- seconds a cached feed counts as current

local function rel(sec)
    local d = os.time() - sec
    if d < 0 then d = 0 end
    if d < 3600 then return math.max(1, math.floor(d / 60)) .. "m ago" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    return math.floor(d / 86400) .. "d " .. math.floor((d % 86400) / 3600) .. "h ago"
end

local function num(v) return type(v) == "number" and v or nil end

local function parse(data)
    local list = {}
    for _i, f in ipairs(data.features or {}) do
        local p = type(f) == "table" and f.properties
        if type(p) == "table" then
            local c = type(f.geometry) == "table" and f.geometry.coordinates or {}
            local t = num(p.time)
            list[#list + 1] = {
                mag = num(p.mag) or 0,
                place = type(p.place) == "string" and p.place or "(unknown location)",
                time = t and math.floor(t / 1000) or 0,
                lon = num(c[1]), lat = num(c[2]), depth = num(c[3]),
                magType = type(p.magType) == "string" and p.magType or nil,
                felt = num(p.felt), sig = num(p.sig), tsunami = num(p.tsunami),
                alert = type(p.alert) == "string" and p.alert or nil,
                status = type(p.status) == "string" and p.status or nil,
                url = type(p.url) == "string" and p.url or nil,
            }
        end
    end
    return list
end

local function detail(q)
    local L = {}
    L[#L + 1] = string.format("Magnitude %.1f%s", q.mag, q.magType and (" (" .. q.magType .. ")") or "")
    L[#L + 1] = q.place
    L[#L + 1] = string.rep("-", 30)
    L[#L + 1] = "When:   " .. os.date("%Y-%m-%d %H:%M", q.time) .. " local  (" .. rel(q.time) .. ")"
    L[#L + 1] = "UTC:    " .. os.date("!%Y-%m-%d %H:%M", q.time)
    if q.depth then L[#L + 1] = string.format("Depth:   %.1f km", q.depth) end
    if q.lat and q.lon then
        L[#L + 1] = string.format("Where:   %.3f%s, %.3f%s", math.abs(q.lat), q.lat >= 0 and "N" or "S",
            math.abs(q.lon), q.lon >= 0 and "E" or "W")
    end
    if q.felt then L[#L + 1] = "Felt by: " .. q.felt .. " people reported" end
    if q.sig then L[#L + 1] = "Significance: " .. q.sig end
    if q.alert then L[#L + 1] = "PAGER alert: " .. q.alert end
    L[#L + 1] = "Tsunami warning: " .. ((q.tsunami or 0) == 1 and "yes" or "no")
    if q.status then L[#L + 1] = "Status: " .. q.status end
    if q.url then
        L[#L + 1] = ""
        L[#L + 1] = q.url
    end
    return table.concat(L, "\n")
end

H.register("quakes", function(on_close)
    local S = H.settings("quakes")
    local feed = S:readSetting("feed")
    if not FEEDS[feed] then feed = "day" end
    local sort = S:readSetting("sort") == "mag" and "mag" or "time"
    local cache = {
        day = S:readSetting("cache_day"),
        week = S:readSetting("cache_week"),
    }
    local menu, status = nil, nil

    local function savePrefs()
        S:saveSetting("feed", feed)
        S:saveSetting("sort", sort)
        S:flush()
    end

    local load

    local function items()
        local its = {}
        its[#its + 1] = { text = "Feed: " .. FEEDS[feed].label .. "   (tap to switch)", bold = true, callback = function()
            feed = (feed == "day") and "week" or "day"
            savePrefs()
            load(false)
        end }
        its[#its + 1] = { text = "Sort: " .. (sort == "time" and "newest first" or "largest first") .. "   (tap to switch)",
            bold = true, callback = function()
                sort = (sort == "time") and "mag" or "time"
                savePrefs()
                load(false, true)
            end }
        its[#its + 1] = { text = "Reload", bold = true, callback = function() load(true) end }
        local c = cache[feed]
        if c and c.quakes and #c.quakes > 0 then
            local list = {}
            for _i, q in ipairs(c.quakes) do list[#list + 1] = q end
            if sort == "mag" then
                table.sort(list, function(a, b)
                    if a.mag ~= b.mag then return a.mag > b.mag end
                    return a.time > b.time
                end)
            else
                table.sort(list, function(a, b) return a.time > b.time end)
            end
            for _i, q in ipairs(list) do
                its[#its + 1] = {
                    text = string.format("M%.1f  %s", q.mag, q.place),
                    mandatory = rel(q.time),
                    callback = function()
                        H.viewer("M" .. string.format("%.1f", q.mag) .. " earthquake", detail(q), { font_size = 28 })
                    end,
                }
            end
        else
            its[#its + 1] = { text = status or "No data yet.", dim = true, select_enabled = false }
        end
        return its
    end

    local function title()
        local c = cache[feed]
        if c and c.quakes then
            return string.format("Quakes: %d (%s, upd %s)", #c.quakes, feed == "day" and "2.5+ day" or "4.5+ wk",
                rel(c.fetched))
        end
        return "Earthquakes"
    end

    local function render()
        local its = items()
        if menu then
            H.refill(menu, title(), its)
        else
            menu = H.menu{ title = title(), items = its, on_close = on_close, per_page = 8, font_size = 24,
                mandatory_font_size = 22 }
        end
    end

    load = function(force, redraw_only)
        local c = cache[feed]
        if redraw_only or (c and not force and os.time() - (c.fetched or 0) < FRESH) then
            return render()
        end
        if not c then status = "Loading..." end
        render()
        local f = feed
        H.work("Loading earthquakes...", function()
            local data, err = H.getJSON(FEEDS[f].url)
            if not data or type(data.features) ~= "table" then return nil, err or "bad response" end
            return parse(data)
        end, function(list, err)
            if list then
                cache[f] = { fetched = os.time(), quakes = list }
                S:saveSetting("cache_" .. f, cache[f])
                S:flush()
                status = nil
            else
                if cache[f] then
                    H.info("Offline - showing cached data from " .. rel(cache[f].fetched) .. ".\n(" .. tostring(err) .. ")", 4)
                else
                    status = "Could not load: " .. tostring(err)
                    H.info(status, 5)
                end
            end
            render()
        end)
    end

    load(false)
end)

return WidgetContainer:extend{ name = "kt_quakes", is_doc_only = false }
