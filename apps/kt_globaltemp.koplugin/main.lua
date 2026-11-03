-- Global Temperature: Earth's yearly temperature since 1880 compared with the 20th-century average, from NOAA
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.globaltemp = function(on_close)
    local K = require("ktkit")
    local G
    local data
    local function load()
        K.work("Loading NOAA global temperatures…", function() return K.getJSON("https://www.ncei.noaa.gov/access/monitoring/climate-at-a-glance/global/time-series/globe/land_ocean/12/12/1880-" .. os.date("%Y") .. "/data.json") end, function(d)
            if not d or not d.data then K.info("Could not reach NOAA.") return end
            data = {}
            for yr, v in pairs(d.data) do local y = tonumber(yr); local dep = type(v) == "table" and tonumber(v.departure or v.anomaly) or tonumber(v); if y and dep then data[#data + 1] = { y, dep } end end
            table.sort(data, function(a, b) return a[1] < b[1] end)
            G.set("Land + ocean, yearly · " .. data[1][1] .. "–" .. data[#data][1]); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not data or #data == 0 then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local cx, cy, cw, ch = x + 70, y + 20, w - 100, math.floor(h * 0.62)
        local mn, mx = -0.6, 1.4
        local function py(v) return cy + ch - (v - mn) / (mx - mn) * ch end
        K.box(bb, cx, cy, cw, ch, K.WHITE, K.GRAY, 2)
        for v = -0.5, 1.25, 0.25 do K.fill(bb, cx, py(v), cw, 1, K.LIGHT); K.drawTextL(bb, (v > 0 and "+" or "") .. K.fmt(v, 2), 16, x + 4, py(v) - 10, K.DARK) end
        K.fill(bb, cx, py(0), cw, 2, K.DARK)
        local bw = cw / #data
        for i, e in ipairs(data) do
            local v = e[2]
            local t = math.max(-1, math.min(1, v / 1.2))
            local col = t >= 0 and K.rgb(255, math.floor(220 - 200 * t), math.floor(200 - 190 * t)) or K.rgb(math.floor(200 + 50 * t), math.floor(220 + 60 * t), 255)
            local y0, y1 = py(0), py(v)
            K.fill(bb, cx + (i - 1) * bw, math.min(y0, y1), math.max(1, math.ceil(bw)), math.abs(y1 - y0), col)
        end
        for _, yr in ipairs({ 1900, 1950, 2000 }) do local i = yr - data[1][1]; if i >= 0 then K.drawText(bb, tostring(yr), 18, cx + i * bw - 30, cy + ch + 4, 60, 24, K.DARK) end end
        local last = data[#data]
        local warmest = data[1]
        for _, e in ipairs(data) do if e[2] > warmest[2] then warmest = e end end
        K.drawWrapped(bb, string.format("%d was %s °C %s the 20th-century average. The warmest year on record is %d (%s °C). Bars are blue below average and red above.", last[1], K.fmt(math.abs(last[2]), 2), last[2] >= 0 and "above" or "below", warmest[1], (warmest[2] >= 0 and "+" or "") .. K.fmt(warmest[2], 2)), 24, x + 20, cy + ch + 40, w - 40, K.BLACK)
    end
    G = K.game{ title = "Global Temperature", color = K.C.red, paint = paint, on_close = on_close, rows = { { { text = "Refresh", callback = load } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_globaltemp", is_doc_only = false }
