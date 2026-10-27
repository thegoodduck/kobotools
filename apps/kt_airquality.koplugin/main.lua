-- kobotools: air quality (Open-Meteo air-quality API) with a 24 h European AQI bar chart
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local plugin_dir = debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$") or "."

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.airquality = function(on_close)
    local KT = package.loaded["kt_common"]
    local H = dofile(plugin_dir .. "/knet.lua")
    local UI = dofile(plugin_dir .. "/ktui.lua")
    local lfs = require("libs/libkoreader-lfs")
    local UIManager = require("ui/uimanager")
    local Blitbuffer = require("ffi/blitbuffer")
    local Widget = require("ui/widget/widget")
    local Geom = require("ui/geometry")
    local TextWidget = require("ui/widget/textwidget")
    local json = require("json")

    local S = H.settings("airquality")
    local cache_dir = KT.dataDir("airquality") .. "/cache"
    if lfs.attributes(cache_dir, "mode") ~= "directory" then lfs.mkdir(cache_dir) end

    local CACHE_TTL = 30 * 60
    local place = S:readSetting("place") -- { name, admin1, country, lat, lon }
    local recent = S:readSetting("recent") or {}
    local cur -- { data=, fetched=, stale= }
    local app

    local function save()
        S:saveSetting("place", place)
        S:saveSetting("recent", recent)
        S:flush()
    end

    -- ---------- places ----------
    local function placeName(p)
        local s = p.name or "?"
        if p.admin1 and p.admin1 ~= p.name then s = s .. ", " .. p.admin1 end
        if p.country then s = s .. ", " .. p.country end
        return s
    end
    local function samePlace(a, b)
        return math.abs(a.lat - b.lat) < 0.005 and math.abs(a.lon - b.lon) < 0.005
    end

    -- Read-only peek at the weather app's saved places (its settings.lua lives next to ours).
    local function weatherPlaces()
        local out = {}
        pcall(function()
            local dir = KT.dataDir("airquality"):gsub("airquality$", "weather")
            local path = dir .. "/settings.lua"
            if lfs.attributes(path, "mode") ~= "file" then return end
            local chunk = loadfile(path)
            if not chunk then return end
            local t = chunk()
            if type(t) ~= "table" then return end
            for _i, f in ipairs(t.favourites or {}) do
                if type(f) == "table" and tonumber(f.lat) and tonumber(f.lon) then
                    out[#out + 1] = { name = f.name, admin1 = f.admin1, country = f.country,
                        lat = tonumber(f.lat), lon = tonumber(f.lon) }
                end
            end
        end)
        return out
    end

    local function remember(p)
        for i = #recent, 1, -1 do
            if samePlace(recent[i], p) then table.remove(recent, i) end
        end
        table.insert(recent, 1, p)
        while #recent > 8 do table.remove(recent) end
    end

    -- ---------- categories ----------
    local EAQI = { { 20, "Good" }, { 40, "Fair" }, { 60, "Moderate" }, { 80, "Poor" }, { 100, "Very poor" },
        { math.huge, "Extremely poor" } }
    local function eaqiCat(v)
        v = tonumber(v)
        if not v then return "n/a" end
        for _i, c in ipairs(EAQI) do if v <= c[1] then return c[2] end end
    end
    local function usCat(v)
        v = tonumber(v)
        if not v then return "n/a" end
        if v <= 50 then return "Good" elseif v <= 100 then return "Moderate"
        elseif v <= 150 then return "Unhealthy (sensitive)" elseif v <= 200 then return "Unhealthy"
        elseif v <= 300 then return "Very unhealthy" else return "Hazardous" end
    end
    -- EEA band upper limits (ug/m3) -> same six words as EAQI
    local BANDS = {
        pm2_5 = { 5, 15, 50, 90, 140 }, pm10 = { 15, 45, 120, 195, 270 },
        nitrogen_dioxide = { 10, 25, 60, 100, 150 }, ozone = { 60, 120, 180, 240, 380 },
    }
    local WORDS = { "Good", "Fair", "Moderate", "Poor", "Very poor", "Extremely poor" }
    local function pollutantCat(key, v)
        v = tonumber(v)
        if not v then return "n/a" end
        local b = BANDS[key]
        for i, lim in ipairs(b) do if v <= lim then return WORDS[i] end end
        return WORDS[6]
    end

    -- ---------- cache / fetch ----------
    local function cachePath(p) return string.format("%s/%.2f_%.2f.json", cache_dir, p.lat, p.lon) end
    local function readCache(p)
        local fh = io.open(cachePath(p), "r")
        if not fh then return nil end
        local body = fh:read("*a")
        fh:close()
        local ok, t = pcall(json.decode, body)
        if ok and type(t) == "table" and t.data and t.fetched then return t end
    end
    local function writeCache(p, t)
        local fh = io.open(cachePath(p), "w")
        if fh then fh:write(json.encode(t)); fh:close() end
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

    -- Blocking. Returns { data, fetched } or nil, err.
    local function fetchAir(p)
        local url = string.format("https://air-quality-api.open-meteo.com/v1/air-quality?latitude=%.4f&longitude=%.4f" ..
            "&current=european_aqi,us_aqi,pm10,pm2_5,nitrogen_dioxide,ozone&hourly=european_aqi" ..
            "&timezone=auto&forecast_days=1", p.lat, p.lon)
        local d, err = H.getJSON(url)
        if not d then return nil, err end
        if not d.current then return nil, d.reason or "unexpected response" end
        local t = { data = d, fetched = os.time() }
        writeCache(p, t)
        return t
    end

    -- ---------- chart widget ----------
    local Chart = Widget:extend{ w = 0, h = 0, values = nil, cur_hour = nil }
    function Chart:init()
        self.dimen = Geom:new{ w = self.w, h = self.h }
    end
    function Chart:getSize() return self.dimen end
    local function barGray(v)
        -- darker = worse air
        if v <= 20 then return Blitbuffer.COLOR_GRAY_D end
        if v <= 40 then return Blitbuffer.COLOR_GRAY_B end
        if v <= 60 then return Blitbuffer.COLOR_DARK_GRAY end
        if v <= 80 then return Blitbuffer.COLOR_GRAY_5 end
        if v <= 100 then return Blitbuffer.COLOR_GRAY_3 end
        return Blitbuffer.COLOR_BLACK
    end
    function Chart:paintTo(bb, x, y)
        self.dimen.x, self.dimen.y = x, y
        local lab_h, left = 76, 64
        local ph = self.h - lab_h - 8
        local pw = self.w - left - 8
        local vals = self.values or {}
        local vmax = 100
        for _i, v in pairs(vals) do if v and v > vmax then vmax = math.ceil(v / 20) * 20 end end
        -- horizontal grid + y labels
        for _i, g in ipairs({ 0, 20, 40, 60, 80, 100 }) do
            if g <= vmax then
                local gy = y + 8 + ph - math.floor(g / vmax * ph)
                bb:paintRect(x + left, gy, pw, 1, Blitbuffer.COLOR_LIGHT_GRAY)
                local tw = TextWidget:new{ text = tostring(g), face = UI.face(20), fgcolor = UI.BLACK }
                tw:paintTo(bb, x + left - 8 - tw:getSize().w, gy - 12)
                tw:free()
            end
        end
        bb:paintRect(x + left, y + 8, 2, ph, Blitbuffer.COLOR_BLACK)
        bb:paintRect(x + left, y + 8 + ph, pw, 2, Blitbuffer.COLOR_BLACK)
        local slot = pw / 24
        for hr = 0, 23 do
            local v = vals[hr]
            local bx = x + left + math.floor(hr * slot) + 2
            local bw = math.max(4, math.floor(slot) - 4)
            if v then
                local bh = math.max(2, math.floor(v / vmax * ph))
                local by = y + 8 + ph - bh
                bb:paintRect(bx, by, bw, bh, barGray(v))
                bb:paintRect(bx, by, bw, 2, Blitbuffer.COLOR_BLACK)
                bb:paintRect(bx, by, 2, bh, Blitbuffer.COLOR_BLACK)
                bb:paintRect(bx + bw - 2, by, 2, bh, Blitbuffer.COLOR_BLACK)
            end
            if hr == self.cur_hour then
                -- marker triangle under the axis
                for i = 0, 9 do
                    bb:paintRect(bx + math.floor(bw / 2) - i, y + 8 + ph + 4 + (9 - i), 2 * i + 1, 1, Blitbuffer.COLOR_BLACK)
                end
            end
            if hr % 3 == 0 then
                local tw = TextWidget:new{ text = string.format("%02d", hr), face = UI.face(18), fgcolor = UI.BLACK }
                tw:paintTo(bb, bx + math.floor(bw / 2) - math.floor(tw:getSize().w / 2), y + self.h - 46)
                tw:free()
            end
        end
    end

    -- ---------- screen ----------
    local function ageText(t)
        local m = math.floor((os.time() - t.fetched) / 60)
        if m < 1 then return "updated just now" end
        if m < 90 then return "updated " .. m .. " min ago" end
        return "updated " .. math.floor(m / 60) .. " h ago"
    end

    local function chartData(d)
        local vals = {}
        local hours = d.hourly and d.hourly.time or {}
        local aqi = d.hourly and d.hourly.european_aqi or {}
        local day = tostring(d.current and d.current.time or ""):match("^(%d+%-%d+%-%d+)")
        for i, tm in ipairs(hours) do
            local dd, hh = tostring(tm):match("^(%d+%-%d+%-%d+)T(%d+)")
            if dd == day and type(aqi[i]) == "number" then vals[tonumber(hh)] = aqi[i] end
        end
        local ch = tonumber(tostring(d.current and d.current.time or ""):match("T(%d+)"))
        return vals, ch
    end

    local choosePlace

    local function build(a, bw, bh)
        local m = 24
        if not place then
            return UI.vcol({ UI.vspace(40),
                UI.hrow({ UI.hspace(m), UI.para("No location yet. Pick a saved place or search for a city.", 32, bw - 2 * m) }, 0),
                UI.vspace(30),
                UI.hrow({ UI.hspace(m), UI.btn{ text = "Choose place", w = 460, h = 100, size = 30, cb = function() choosePlace() end } }, 0) }, 0)
        end
        local rows = {}
        rows[#rows + 1] = UI.hrow({ UI.hspace(m), UI.text(placeName(place), 30, { bold = true, max_width = bw - 2 * m }) }, 0)
        if cur then
            local c = cur.data.current
            local units = cur.data.current_units or {}
            local sub = ageText(cur) .. (cur.stale and "  (offline - cached)" or "")
            rows[#rows + 1] = UI.hrow({ UI.hspace(m), UI.text(sub, 22, { max_width = bw - 2 * m }) }, 0)
            rows[#rows + 1] = UI.vspace(6)
            rows[#rows + 1] = UI.hrow({ UI.hspace(m), UI.hline(bw - 2 * m, UI.BLACK) }, 0)
            rows[#rows + 1] = UI.vspace(6)
            local big = tostring(c.european_aqi and math.floor(c.european_aqi + 0.5) or "?")
            rows[#rows + 1] = UI.hrow({ UI.hspace(m), UI.text(big, 96, { bold = true }), UI.hspace(24),
                UI.vcol({ UI.text(eaqiCat(c.european_aqi), 38, { bold = true, max_width = bw - 2 * m - 220 }),
                    UI.text("European AQI (EAQI)", 22, { max_width = bw - 2 * m - 220 }) }, 4) }, 0)
            rows[#rows + 1] = UI.hrow({ UI.hspace(m),
                UI.text(string.format("US AQI  %s  -  %s", c.us_aqi and math.floor(c.us_aqi + 0.5) or "?", usCat(c.us_aqi)), 26,
                    { bold = true, max_width = bw - 2 * m }) }, 0)
            rows[#rows + 1] = UI.vspace(10)
            local defs = { { "pm2_5", "PM2.5" }, { "pm10", "PM10" }, { "nitrogen_dioxide", "NO2" }, { "ozone", "Ozone" } }
            for _i, d in ipairs(defs) do
                local v = c[d[1]]
                local vs = v and string.format("%.1f %s", v, units[d[1]] or "ug/m3") or "n/a"
                rows[#rows + 1] = UI.hrow({ UI.hspace(m),
                    UI.fixed(UI.text(d[2], 26, { bold = true }), 175, 60),
                    UI.fixed(UI.text(vs, 26, { max_width = 320 }), 320, 60),
                    UI.fixed(UI.text(pollutantCat(d[1], v), 26, { max_width = bw - 2 * m - 495 }), bw - 2 * m - 495, 60) }, 0)
            end
            rows[#rows + 1] = UI.vspace(6)
            rows[#rows + 1] = UI.hrow({ UI.hspace(m), UI.text("Today by hour - European AQI", 24, { bold = true }) }, 0)
            local vals, ch = chartData(cur.data)
            rows[#rows + 1] = UI.hrow({ UI.hspace(m), Chart:new{ w = bw - 2 * m, h = 330, values = vals, cur_hour = ch } }, 0)
            rows[#rows + 1] = UI.hrow({ UI.hspace(m), UI.para(
                "Triangle = now. Darker = worse. Bands of 20: good, fair, moderate, poor, very poor, extremely poor.",
                18, bw - 2 * m) }, 0)
        else
            rows[#rows + 1] = UI.vspace(30)
            rows[#rows + 1] = UI.hrow({ UI.hspace(m), UI.para("No data yet. Tap Refresh.", 32, bw - 2 * m) }, 0)
        end
        rows[#rows + 1] = UI.vspace(10)
        local gap = 12
        local w = math.floor((bw - 2 * m - gap) / 2)
        rows[#rows + 1] = UI.hrow({ UI.hspace(m),
            UI.btn{ text = "Place...", w = w, h = 84, size = 28, cb = function() choosePlace() end },
            UI.btn{ text = "Refresh", w = w, h = 84, size = 28, cb = function() app.refresh(true) end },
        }, gap)
        return UI.vcol(rows, 0)
    end

    -- ---------- loading ----------
    local function load(force)
        if not place then return end
        local p = place
        local c = readCache(p)
        if c and not force and os.time() - c.fetched < CACHE_TTL then
            cur = c
            app:rebuild()
            UIManager:setDirty(app, "full")
            return
        end
        H.work("Fetching air quality...", function() return fetchAir(p) end, function(t, err)
            if not t then
                if c then
                    c.stale = true
                    cur = c
                    app:rebuild()
                    UIManager:setDirty(app, "full")
                    H.info("Could not refresh, showing cached data:\n" .. tostring(err), 5)
                else
                    H.info("Could not load air quality:\n" .. tostring(err), 6)
                end
                return
            end
            cur = t
            app:rebuild()
            UIManager:setDirty(app, "full")
        end)
    end

    local function setPlace(p)
        place = p
        cur = nil
        remember(p)
        save()
        load(false)
    end

    local function search(query)
        query = H.trim(query)
        if query == "" then return end
        H.work("Searching...", function() return geocode(query) end, function(res, err)
            if not res then H.info("Search failed:\n" .. tostring(err), 6); return end
            if #res == 0 then H.info("No places found for \"" .. query .. "\"."); return end
            local items, mm = {}, nil
            for _i, r in ipairs(res) do
                items[#items + 1] = { text = placeName(r), callback = function()
                    UIManager:close(mm)
                    setPlace(r)
                end }
            end
            mm = H.menu{ title = "Results: " .. query, items = items, per_page = 8 }
        end)
    end

    choosePlace = function()
        local items, mm = {}, nil
        items[#items + 1] = { text = "Search city...", bold = true, callback = function()
            UIManager:close(mm)
            H.input("Search city", "e.g. Paris", search)
        end }
        local seen = {}
        local function add(p, tag)
            for _i, s in ipairs(seen) do if samePlace(s, p) then return end end
            seen[#seen + 1] = p
            items[#items + 1] = { text = placeName(p), mandatory = tag, callback = function()
                UIManager:close(mm)
                setPlace(p)
            end }
        end
        for _i, p in ipairs(weatherPlaces()) do add(p, "Weather") end
        for _i, p in ipairs(recent) do add(p, "Recent") end
        items[#items + 1] = { text = "Back", callback = function() UIManager:close(mm) end }
        mm = H.menu{ title = "Choose place", items = items, per_page = 9, font_size = 26 }
    end

    app = UI.app{
        title = "Air Quality",
        on_exit = on_close,
        build = build,
    }
    app.refresh = load

    -- Start: saved place, else weather app's first saved place, else ask.
    local envp = os.getenv("KT_AQ_PLACE") -- testing aid: "lat,lon,name"
    if envp and not place then
        local la, lo, nm = envp:match("^([%-%d%.]+),([%-%d%.]+),(.+)$")
        if la then place = { name = nm, lat = tonumber(la), lon = tonumber(lo) } end
    end
    if not place then
        local wp = weatherPlaces()
        if wp[1] then place = wp[1]; remember(place); save() end
    end
    if place then
        load(false)
    else
        UIManager:nextTick(function() choosePlace() end)
    end
end

return WidgetContainer:extend{ name = "kt_airquality", is_doc_only = false }
