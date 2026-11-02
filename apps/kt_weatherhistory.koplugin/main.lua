-- Weather History: This date's weather in past years for your town, with a 40-year chart (Open-Meteo archive)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.weatherhistory = function(on_close)
    local K = require("ktkit")
    local G
    local rows = {}
    local function load(force)
        K.location("weatherhistory", function(l)
            K.work("Fetching 40 years of history…", function()
                local y = tonumber(os.date("%Y"))
                local md = os.date("%m-%d")
                local out = {}
                local d = K.getJSON(string.format("https://archive-api.open-meteo.com/v1/archive?latitude=%.3f&longitude=%.3f&start_date=%d-01-01&end_date=%d-12-31&daily=temperature_2m_max,temperature_2m_min,precipitation_sum&timezone=auto", l.lat, l.lon, y - 40, y - 1))
                if d and d.daily then
                    for i, t in ipairs(d.daily.time) do
                        if t:sub(6) == md then out[#out + 1] = { y = tonumber(t:sub(1, 4)), hi = tonumber(d.daily.temperature_2m_max[i]), lo = tonumber(d.daily.temperature_2m_min[i]), p = tonumber(d.daily.precipitation_sum[i]) } end
                    end
                end
                return out
            end, function(out) rows = out or {}; G.set(l.name .. " · " .. os.date("%d %B") .. " over the years"); G.redraw(true) end)
        end, force)
    end
    local function paint(bb, x, y, w, h)
        if #rows == 0 then K.drawText(bb, "No history yet", 36, x, y, w, h, K.GRAY) return end
        local hi, lo = {}, {}
        local sumHi, wet = 0, 0
        local maxR, minR = rows[1], rows[1]
        for _, r in ipairs(rows) do
            hi[#hi + 1] = r.hi or 0; lo[#lo + 1] = r.lo or 0; sumHi = sumHi + (r.hi or 0)
            if (r.p or 0) > 0.5 then wet = wet + 1 end
            if (r.hi or -99) > (maxR.hi or -99) then maxR = r end
            if (r.lo or 99) < (minR.lo or 99) then minR = r end
        end
        K.lineChart(bb, x, y, w, math.floor(h * 0.5), hi, K.C.red, function(v) return K.fmt(v, 0) .. "°" end)
        K.drawTextL(bb, string.format("Daily highs %d–%d (red)", rows[1].y, rows[#rows].y), 22, x + 60, y + math.floor(h * 0.5) + 4, K.DARK)
        local lines = {
            { string.format("Average high: %.1f °C", sumHi / #rows), K.BLACK },
            { string.format("Warmest: %.1f °C in %d", maxR.hi or 0, maxR.y), K.C.red },
            { string.format("Coldest night: %.1f °C in %d", minR.lo or 0, minR.y), K.C.blue },
            { string.format("Rainy on %d of %d years (%d%%)", wet, #rows, math.floor(wet / #rows * 100)), K.C.teal },
            { string.format("Last year: high %.1f, low %.1f, rain %.1f mm", rows[#rows].hi or 0, rows[#rows].lo or 0, rows[#rows].p or 0), K.DARK },
        }
        for i, l in ipairs(lines) do K.drawTextL(bb, l[1], 32, x + 10, y + math.floor(h * 0.5) + 50 + (i - 1) * 60, l[2], i <= 3) end
    end
    G = K.game{ title = "Weather History", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Place…", callback = function() load(true) end }, { text = "Refresh", callback = function() load(false) end } } } }
    G.set("Loading…"); G.show()
    load(false)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_weatherhistory", is_doc_only = false }
