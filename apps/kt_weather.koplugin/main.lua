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

local WMO = {
    [0] = "Clear sky", [1] = "Mainly clear", [2] = "Partly cloudy", [3] = "Overcast",
    [45] = "Fog", [48] = "Rime fog", [51] = "Light drizzle", [53] = "Drizzle", [55] = "Heavy drizzle",
    [56] = "Freezing drizzle", [57] = "Freezing drizzle", [61] = "Light rain", [63] = "Rain", [65] = "Heavy rain",
    [66] = "Freezing rain", [67] = "Freezing rain", [71] = "Light snow", [73] = "Snow", [75] = "Heavy snow",
    [77] = "Snow grains", [80] = "Light showers", [81] = "Showers", [82] = "Violent showers",
    [85] = "Snow showers", [86] = "Heavy snow showers", [95] = "Thunderstorm", [96] = "Thunderstorm, hail",
    [99] = "Thunderstorm, heavy hail",
}

local function wmo(code)
    return WMO[tonumber(code) or -1] or ("Code " .. tostring(code))
end

local COMPASS = { "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW" }
local function compass(deg)
    deg = tonumber(deg)
    if not deg then return "?" end
    return COMPASS[math.floor((deg % 360) / 22.5 + 0.5) % 16 + 1]
end

local function placeName(p)
    local s = p.name or "?"
    if p.admin1 and p.admin1 ~= p.name then s = s .. ", " .. p.admin1 end
    if p.country then s = s .. ", " .. p.country end
    return s
end

local function samePlace(a, b)
    return math.abs(a.lat - b.lat) < 0.005 and math.abs(a.lon - b.lon) < 0.005
end

local function weekday(datestr)
    local y, m, d = tostring(datestr):match("^(%d+)-(%d+)-(%d+)")
    if not y then return "???", tostring(datestr) end
    local t = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }
    return os.date("%a", t), string.format("%02d.%02d", tonumber(d), tonumber(m))
end

local function geocode(query)
    local url = "https://geocoding-api.open-meteo.com/v1/search?name=" .. H.urlencode(query) ..
        "&count=10&language=en&format=json"
    local data, err = H.getJSON(url)
    if not data then return nil, err end
    local out = {}
    for _i, r in ipairs(data.results or {}) do
        if r.latitude and r.longitude then
            out[#out + 1] = { name = r.name, admin1 = r.admin1, country = r.country, lat = r.latitude,
                lon = r.longitude }
        end
    end
    return out
end

local function forecast(p)
    local url = string.format("https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f" ..
        "&current=temperature_2m,relative_humidity_2m,apparent_temperature,precipitation,weather_code," ..
        "pressure_msl,wind_speed_10m,wind_direction_10m,is_day" ..
        "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum," ..
        "precipitation_probability_max,wind_speed_10m_max,sunrise,sunset&timezone=auto&forecast_days=7",
        p.lat, p.lon)
    local data, err = H.getJSON(url)
    if not data then return nil, err end
    if not data.current or not data.daily then return nil, data.reason or "unexpected response" end
    return data
end

local function renderForecast(p, d, fahrenheit)
    local function T(c)
        c = tonumber(c)
        if not c then return "  ?" end
        if fahrenheit then c = c * 9 / 5 + 32 end
        return string.format("%3d", math.floor(c + 0.5))
    end
    local unit = fahrenheit and "F" or "C"
    local function W(kmh)
        kmh = tonumber(kmh)
        if not kmh then return "?" end
        if fahrenheit then return string.format("%d mph", math.floor(kmh * 0.621371 + 0.5)) end
        return string.format("%d km/h", math.floor(kmh + 0.5))
    end
    local function P(mm)
        mm = tonumber(mm) or 0
        if fahrenheit then return string.format("%.2f in", mm / 25.4) end
        return string.format("%.1f mm", mm)
    end
    local c = d.current
    local L = {}
    L[#L + 1] = placeName(p)
    L[#L + 1] = string.rep("=", 40)
    L[#L + 1] = string.format("NOW  %s%s  %s", T(c.temperature_2m):gsub("^%s+", ""), "°" .. unit, wmo(c.weather_code))
    L[#L + 1] = string.format("Feels like %s°%s", T(c.apparent_temperature):gsub("^%s+", ""), unit)
    L[#L + 1] = string.format("Humidity   %s%%", tostring(c.relative_humidity_2m or "?"))
    L[#L + 1] = string.format("Wind       %s %s", W(c.wind_speed_10m), compass(c.wind_direction_10m))
    L[#L + 1] = string.format("Pressure   %d hPa", math.floor((tonumber(c.pressure_msl) or 0) + 0.5))
    L[#L + 1] = string.format("Precip.    %s", P(c.precipitation))
    local day = d.daily
    if day.sunrise and day.sunrise[1] and day.sunset and day.sunset[1] then
        L[#L + 1] = string.format("Sun        %s - %s", tostring(day.sunrise[1]):match("T(%d+:%d+)") or "?",
            tostring(day.sunset[1]):match("T(%d+:%d+)") or "?")
    end
    L[#L + 1] = ""
    L[#L + 1] = "7-DAY FORECAST (°" .. unit .. ")"
    L[#L + 1] = string.rep("-", 40)
    L[#L + 1] = "Day  Date   Hi  Lo  Rain  Conditions"
    for i, date in ipairs(day.time or {}) do
        local wd, dm = weekday(date)
        local pop = day.precipitation_probability_max and day.precipitation_probability_max[i]
        L[#L + 1] = string.format("%-4s %-5s %s %s %4s  %s", wd, dm, T(day.temperature_2m_max[i]),
            T(day.temperature_2m_min[i]), pop and (math.floor(pop) .. "%") or "-", wmo(day.weather_code[i]))
    end
    L[#L + 1] = ""
    L[#L + 1] = "Daily precipitation / max wind"
    for i, date in ipairs(day.time or {}) do
        local wd = weekday(date)
        L[#L + 1] = string.format("%-4s %-9s %s", wd, P(day.precipitation_sum[i]), W(day.wind_speed_10m_max[i]))
    end
    L[#L + 1] = ""
    L[#L + 1] = "Data: open-meteo.com   updated " .. os.date("%H:%M")
    return table.concat(L, "\n")
end

H.register("weather", function(on_close)
    local S = H.settings("weather")
    local favs = S:readSetting("favourites") or {}
    local fahrenheit = S:readSetting("fahrenheit") == true
    local cache = {} -- "lat,lon" -> data
    local main

    local function save()
        S:saveSetting("favourites", favs)
        S:saveSetting("fahrenheit", fahrenheit)
        S:flush()
    end
    local function isFav(p)
        for i, f in ipairs(favs) do if samePlace(f, p) then return true, i end end
        return false
    end

    local buildMain, showPlace

    local viewer
    showPlace = function(p, force)
        local key = string.format("%.3f,%.3f", p.lat, p.lon)
        local function present(d)
            if viewer then UIManager:close(viewer); viewer = nil end
            local fav = isFav(p)
            viewer = H.viewer("Weather", renderForecast(p, d, fahrenheit), {
                mono = true, font_size = 22,
                buttons = {
                    {
                        { text = fahrenheit and "Show °C" or "Show °F", callback = function()
                            fahrenheit = not fahrenheit
                            save()
                            showPlace(p)
                            if main then H.refill(main, "Weather", buildMain()) end
                        end },
                        { text = "Refresh", callback = function() showPlace(p, true) end },
                        { text = fav and "Unfavourite" or "Favourite", callback = function()
                            local f, idx = isFav(p)
                            if f then table.remove(favs, idx) else favs[#favs + 1] = p end
                            save()
                            showPlace(p)
                            if main then H.refill(main, "Weather", buildMain()) end
                        end },
                    },
                },
            })
        end
        if cache[key] and not force then return present(cache[key]) end
        H.work("Fetching weather...", function() return forecast(p) end, function(d, err)
            if not d then
                H.info("Could not load weather:\n" .. tostring(err), 6)
                return
            end
            cache[key] = d
            present(d)
        end)
    end

    local function search(query)
        query = H.trim(query)
        if query == "" then return end
        H.work("Searching...", function() return geocode(query) end, function(res, err)
            if not res then H.info("Search failed:\n" .. tostring(err), 6); return end
            if #res == 0 then H.info("No places found for \"" .. query .. "\"."); return end
            local items = {}
            local m
            for _i, r in ipairs(res) do
                items[#items + 1] = { text = placeName(r), callback = function()
                    UIManager:close(m)
                    showPlace(r)
                end }
            end
            m = H.menu{ title = "Results: " .. query, items = items, per_page = 8 }
        end)
    end

    buildMain = function()
        local items = {}
        items[#items + 1] = { text = "Search city...", bold = true, callback = function()
            H.input("Search city", "e.g. Paris", search)
        end }
        items[#items + 1] = { text = "Units", mandatory = fahrenheit and "°F  (tap: °C)" or "°C  (tap: °F)",
            callback = function()
                fahrenheit = not fahrenheit
                save()
                H.refill(main, "Weather", buildMain())
            end }
        if #favs == 0 then
            items[#items + 1] = { text = "No saved places yet - search a city, open it and tap Favourite.",
                dim = true, select_enabled = false }
        else
            for i, p in ipairs(favs) do
                items[#items + 1] = { text = "* " .. placeName(p), callback = function() showPlace(p) end,
                    hold_callback = function()
                        H.confirm("Remove " .. placeName(p) .. " from favourites?", function()
                            table.remove(favs, i)
                            save()
                            H.refill(main, "Weather", buildMain())
                        end, "Remove")
                    end }
            end
            items[#items + 1] = { text = "(hold a place to remove it)", dim = true, select_enabled = false }
        end
        items[#items + 1] = { text = "Exit", bold = true, callback = on_close }
        return items
    end

    main = H.menu{ title = "Weather", items = buildMain(), on_close = on_close, per_page = 10, font_size = 26 }
end)

return WidgetContainer:extend{ name = "kt_weather", is_doc_only = false }
