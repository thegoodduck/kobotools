-- Waves & Surf: Marine forecast: wave height, period and direction for any coast (Open-Meteo)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.waves = function(on_close)
    local K = require("ktkit")
    local G
    local data, loc
    local function load(force)
        K.location("waves", function(l)
            loc = l
            K.work("Loading marine forecast…", function()
                return K.getJSON(string.format("https://marine-api.open-meteo.com/v1/marine?latitude=%.3f&longitude=%.3f&daily=wave_height_max,wave_direction_dominant,wave_period_max,swell_wave_height_max&hourly=wave_height&forecast_days=7&timezone=auto", l.lat, l.lon))
            end, function(d)
                data = d
                if not d or not d.daily then G.set("No marine data here (inland?) — pick a coastal place") else G.set(l.name .. " · 7-day waves") end
                G.redraw(true)
            end)
        end, force)
    end
    local function paint(bb, x, y, w, h)
        if not data or not data.daily then K.drawText(bb, "Choose a coastal place", 36, x, y, w, h, K.GRAY) return end
        local hr = {}
        for i, v in ipairs(data.hourly and data.hourly.wave_height or {}) do if i <= 72 then hr[#hr + 1] = tonumber(v) or 0 end end
        K.lineChart(bb, x, y, w, math.floor(h * 0.38), hr, K.C.teal, function(v) return K.fmt(v, 1) .. " m" end)
        local dd = data.daily
        local rh = math.floor(h * 0.6 / 7)
        for i = 1, math.min(7, #(dd.time or {})) do
            local yy = y + math.floor(h * 0.4) + (i - 1) * rh
            local wv = tonumber(dd.wave_height_max[i]) or 0
            local col = wv < 1 and K.C.green or (wv < 2.5 and K.C.orange or K.C.red)
            K.drawTextL(bb, os.date("%a %d", K.dayNum(dd.time[i]) * 86400 + 43200), 28, x, yy + 10, K.BLACK, true)
            K.fill(bb, x + 170, yy + 12, math.floor((w - 520) * math.min(1, wv / 5)), rh - 24, col)
            K.drawTextL(bb, string.format("%.1f m  %ds  %d°", wv, tonumber(dd.wave_period_max[i]) or 0, tonumber(dd.wave_direction_dominant[i]) or 0), 26, x + w - 330, yy + 12, K.BLACK)
        end
    end
    G = K.game{ title = "Waves & Surf", color = K.C.teal, paint = paint, on_close = on_close, rows = {
        { { text = "Place…", callback = function() load(true) end }, { text = "Refresh", callback = function() load(false) end } } } }
    G.set("Loading…"); G.show()
    load(false)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_waves", is_doc_only = false }
