-- Weather Charts: Colour forecast: drawn weather icons, 48-hour temperature curve, rain bars and 7 days
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.weathercharts = function(on_close)
    local K = require("ktkit")
    local data, loc
    local G
    local function icon(bb, cx, cy, s, code)
        local sun = code <= 2
        local cloud = code >= 1
        local rain = (code >= 51 and code <= 67) or (code >= 80 and code <= 82)
        local snow = (code >= 71 and code <= 77) or code == 85 or code == 86
        local storm = code >= 95
        local fog = code == 45 or code == 48
        if sun then
            K.circle(bb, cx - (cloud and s * 0.2 or 0), cy - (cloud and s * 0.15 or 0), s * 0.32, K.C.yellow)
            if not cloud then for k = 0, 7 do local a = k * math.pi / 4; K.line(bb, cx + math.cos(a) * s * 0.42, cy + math.sin(a) * s * 0.42, cx + math.cos(a) * s * 0.55, cy + math.sin(a) * s * 0.55, 5, K.C.orange) end end
        end
        if cloud then
            local col = (rain or storm) and K.GRAY or K.LIGHT
            K.circle(bb, cx - s * 0.18, cy + s * 0.05, s * 0.22, col); K.circle(bb, cx + s * 0.12, cy - s * 0.02, s * 0.28, col); K.circle(bb, cx + s * 0.32, cy + s * 0.1, s * 0.18, col)
            K.fill(bb, cx - s * 0.38, cy + s * 0.08, s * 0.82, s * 0.2, col)
        end
        if rain then for k = -1, 1 do K.line(bb, cx + k * s * 0.2, cy + s * 0.35, cx + k * s * 0.2 - s * 0.08, cy + s * 0.55, 5, K.C.blue) end end
        if snow then for k = -1, 1 do K.drawText(bb, "❄", math.floor(s * 0.22), cx + k * s * 0.22 - s * 0.1, cy + s * 0.3, s * 0.2, s * 0.3, K.C.cyan, true) end end
        if storm then K.poly(bb, { cx, cy + s * 0.25, cx + s * 0.12, cy + s * 0.25, cx - s * 0.02, cy + s * 0.6, cx + s * 0.04, cy + s * 0.4, cx - s * 0.08, cy + s * 0.4 }, K.C.yellow) end
        if fog then for k = 0, 2 do K.fill(bb, cx - s * 0.4, cy + s * (0.3 + k * 0.1), s * 0.8, 4, K.GRAY) end end
    end
    local function load(force)
        K.location("weathercharts", function(l)
            loc = l
            K.work("Loading forecast…", function()
                return K.getJSON(string.format("https://api.open-meteo.com/v1/forecast?latitude=%.4f&longitude=%.4f&hourly=temperature_2m,precipitation_probability,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum&current=temperature_2m,weather_code,wind_speed_10m,relative_humidity_2m&timezone=auto&forecast_days=7", l.lat, l.lon))
            end, function(d) data = d; G.set(l.name .. " · updated " .. os.date("%H:%M")); G.redraw(true) end)
        end, force)
    end
    local function paint(bb, x, y, w, h)
        if not data or not data.hourly then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local cur = data.current or {}
        icon(bb, x + 110, y + 90, 170, tonumber(cur.weather_code) or 0)
        K.drawTextL(bb, string.format("%d°", math.floor((tonumber(cur.temperature_2m) or 0) + 0.5)), 110, x + 220, y + 10, K.BLACK, true)
        K.drawTextL(bb, string.format("wind %d km/h · humidity %d%%", tonumber(cur.wind_speed_10m) or 0, tonumber(cur.relative_humidity_2m) or 0), 26, x + 220, y + 140, K.DARK)
        -- 48 h temperature curve with rain probability bars
        local hy, hh = y + 200, math.floor(h * 0.3)
        local temps, rain = {}, {}
        local start = 1
        local nowh = os.date("%Y-%m-%dT%H")
        for i, t in ipairs(data.hourly.time or {}) do if t:sub(1, 13) == nowh then start = i end end
        for i = start, math.min(start + 47, #data.hourly.temperature_2m) do temps[#temps + 1] = tonumber(data.hourly.temperature_2m[i]) or 0; rain[#rain + 1] = tonumber(data.hourly.precipitation_probability[i]) or 0 end
        local bw = (w - 100) / math.max(1, #rain)
        K.fill(bb, x, hy, w, hh, K.WHITE)
        for i, p in ipairs(rain) do local bh = math.floor((hh - 40) * p / 100); K.fill(bb, x + 50 + (i - 1) * bw, hy + hh - bh, math.max(1, bw - 1), bh, K.C.lblue) end
        K.lineChart(bb, x, hy, w, hh, temps, K.C.red, function(v) return K.fmt(v, 0) .. "°" end, true)
        K.drawTextL(bb, "Next 48 h: temperature (red), chance of rain (blue)", 22, x + 60, hy + hh + 4, K.DARK)
        -- 7 days
        local dy = hy + hh + 40
        local dd = data.daily
        local cw = math.floor(w / 7)
        local tmax, tmin = -99, 99
        for i = 1, #dd.time do tmax = math.max(tmax, tonumber(dd.temperature_2m_max[i]) or 0); tmin = math.min(tmin, tonumber(dd.temperature_2m_min[i]) or 0) end
        for i = 1, math.min(7, #dd.time) do
            local cx = x + (i - 1) * cw
            K.drawText(bb, i == 1 and "Today" or os.date("%a", K.dayNum(dd.time[i]) * 86400 + 43200), 24, cx, dy, cw, 36, K.BLACK, true)
            icon(bb, cx + cw / 2, dy + 90, math.floor(cw * 0.8), tonumber(dd.weather_code[i]) or 0)
            local mx, mn = tonumber(dd.temperature_2m_max[i]) or 0, tonumber(dd.temperature_2m_min[i]) or 0
            local barTop = dy + 160
            local span = math.max(1, tmax - tmin)
            local bh2 = h - (barTop - y) - 80
            local y1 = barTop + bh2 * (tmax - mx) / span
            local y2 = barTop + bh2 * (tmax - mn) / span
            K.rrect(bb, cx + cw / 2 - 10, y1, 20, math.max(6, y2 - y1), mx > 25 and K.C.red or (mx > 15 and K.C.orange or (mx > 5 and K.C.yellow or K.C.blue)), 10)
            K.drawText(bb, math.floor(mx + 0.5) .. "°", 24, cx, y1 - 32, cw, 30, K.BLACK, true)
            K.drawText(bb, math.floor(mn + 0.5) .. "°", 22, cx, y2 + 2, cw, 30, K.DARK)
            local pr = tonumber(dd.precipitation_sum[i]) or 0
            if pr > 0 then K.drawText(bb, K.fmt(pr, 1) .. " mm", 20, cx, y + h - 40, cw, 30, K.C.blue) end
        end
    end
    G = K.game{ title = "Weather Charts", color = K.C.cyan, paint = paint, on_close = on_close, rows = {
        { { text = "Place…", callback = function() load(true) end }, { text = "Refresh", callback = function() load(false) end } } } }
    G.set("Loading…"); G.show()
    load(false)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_weathercharts", is_doc_only = false }
