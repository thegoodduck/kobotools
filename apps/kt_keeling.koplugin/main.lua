-- Keeling Curve: Carbon dioxide in the air at Mauna Loa since 1958, month by month, with the seasonal wiggle
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.keeling = function(on_close)
    local K = require("ktkit")
    local G
    local pts
    local function load()
        K.work("Loading CO2 record…", function() return K.fetch("https://gml.noaa.gov/webdata/ccgg/trends/co2/co2_mm_mlo.txt") end, function(body)
            if not body then K.info("Could not reach NOAA GML.") return end
            pts = {}
            for line in body:gmatch("[^\n]+") do
                if not line:find("^%s*#") then
                    local y, m, _, avg, trend = line:match("^%s*(%d+)%s+(%d+)%s+([%d%.]+)%s+([%-%d%.]+)%s+([%-%d%.]+)")
                    avg, trend = tonumber(avg), tonumber(trend)
                    if y and avg and avg > 0 then pts[#pts + 1] = { tonumber(y) + (tonumber(m) - 0.5) / 12, avg, trend } end
                end
            end
            G.set(#pts .. " monthly readings · latest " .. K.fmt(pts[#pts][2], 2) .. " ppm"); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not pts or #pts == 0 then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local cx, cy, cw, ch = x + 70, y + 20, w - 100, math.floor(h * 0.6)
        local x0, x1, y0, y1 = pts[1][1], pts[#pts][1], 310, math.ceil(pts[#pts][2] / 10) * 10 + 10
        local function px(t) return cx + (t - x0) / (x1 - x0) * cw end
        local function py(v) return cy + ch - (v - y0) / (y1 - y0) * ch end
        K.box(bb, cx, cy, cw, ch, K.WHITE, K.GRAY, 2)
        for v = 320, y1, 20 do K.fill(bb, cx, py(v), cw, 1, K.LIGHT); K.drawTextL(bb, tostring(v), 18, x + 10, py(v) - 12, K.DARK) end
        K.fill(bb, cx, py(350), cw, 2, K.C.green); K.drawTextL(bb, "350 ppm", 16, cx + 6, py(350) - 20, K.C.green)
        for i = 2, #pts do
            local a, b = pts[i - 1], pts[i]
            local t = (b[1] - x0) / (x1 - x0)
            K.line(bb, px(a[1]), py(a[2]), px(b[1]), py(b[2]), 3, K.rgb(math.floor(40 + 200 * t), math.floor(90 - 60 * t), math.floor(200 - 170 * t)))
        end
        for _, yr in ipairs({ 1960, 1980, 2000, 2020 }) do if yr >= x0 then K.drawText(bb, tostring(yr), 18, px(yr) - 30, cy + ch + 4, 60, 24, K.DARK) end end
        local first, last = pts[1], pts[#pts]
        local tenAgo
        for _, p in ipairs(pts) do if p[1] <= last[1] - 10 then tenAgo = p end end
        K.drawWrapped(bb, string.format("From %s ppm in %d to %s ppm now — up %d%%. Over the last ten years it rose about %s ppm a year. The yearly wiggle is the Northern Hemisphere's forests breathing in each summer.", K.fmt(first[2], 1), math.floor(first[1]), K.fmt(last[2], 1), math.floor((last[2] / first[2] - 1) * 100 + 0.5), tenAgo and K.fmt((last[3] - tenAgo[3]) / 10, 2) or "?"), 24, x + 20, cy + ch + 40, w - 40, K.BLACK)
    end
    G = K.game{ title = "Keeling Curve", color = K.C.teal, paint = paint, on_close = on_close, rows = { { { text = "Refresh", callback = load } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_keeling", is_doc_only = false }
