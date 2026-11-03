-- UK Grid Mix: Where Great Britain's electricity comes from right now, with carbon intensity through the day
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gridmix = function(on_close)
    local K = require("ktkit")
    local mix, series, cur
    local G
    local FUEL = { gas = { "Gas", K.C.orange }, coal = { "Coal", K.BLACK }, nuclear = { "Nuclear", K.C.purple }, wind = { "Wind", K.C.cyan }, solar = { "Solar", K.C.yellow },
        hydro = { "Hydro", K.C.blue }, biomass = { "Biomass", K.C.brown }, imports = { "Imports", K.C.pink }, other = { "Other", K.GRAY } }
    local IDX = { ["very low"] = K.C.green, low = K.C.lime, moderate = K.C.yellow, high = K.C.orange, ["very high"] = K.C.red }
    local function load()
        K.work("Loading grid data…", function()
            local g = K.getJSON("https://api.carbonintensity.org.uk/generation")
            local i = K.getJSON("https://api.carbonintensity.org.uk/intensity")
            local s = K.getJSON("https://api.carbonintensity.org.uk/intensity/date")
            return g, i, s
        end, function(g, i, s)
            if not g or not g.data then K.info("Could not reach the Carbon Intensity API.") return end
            mix = g.data.generationmix or {}
            table.sort(mix, function(a, b) return (a.perc or 0) > (b.perc or 0) end)
            cur = i and i.data and i.data[1] and i.data[1].intensity
            series = {}
            for _, e in ipairs(s and s.data or {}) do local v = e.intensity and (e.intensity.actual or e.intensity.forecast); if v then series[#series + 1] = v end end
            G.set("Great Britain · " .. os.date("%H:%M")); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not mix then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        -- donut
        local cx, cy, R = x + w * 0.3, y + h * 0.26, math.min(w * 0.26, h * 0.22)
        local a0 = -math.pi / 2
        for _, m in ipairs(mix) do
            local p = (m.perc or 0) / 100
            if p > 0 then
                local a1 = a0 + p * 2 * math.pi
                local pts = { cx, cy }
                local steps = math.max(2, math.floor(p * 90))
                for k = 0, steps do local a = a0 + (a1 - a0) * k / steps; pts[#pts + 1] = cx + R * math.cos(a); pts[#pts + 1] = cy + R * math.sin(a) end
                K.poly(bb, pts, (FUEL[m.fuel] or FUEL.other)[2])
                a0 = a1
            end
        end
        K.circle(bb, cx, cy, R * 0.5, K.WHITE)
        if cur then
            K.drawText(bb, tostring(cur.actual or cur.forecast or "?"), 44, cx - R * 0.5, cy - 40, R, 56, K.BLACK, true)
            K.drawText(bb, "gCO2/kWh", 20, cx - R * 0.5, cy + 12, R, 28, K.DARK)
        end
        -- legend
        local ly = y + 20
        for _, m in ipairs(mix) do
            if (m.perc or 0) > 0 then
                local f = FUEL[m.fuel] or FUEL.other
                K.rrect(bb, x + w * 0.62, ly + 4, 30, 30, f[2], 6)
                K.drawTextL(bb, f[1], 26, x + w * 0.62 + 42, ly, K.BLACK, true)
                local s = K.fmt(m.perc, 1) .. "%"
                K.drawTextL(bb, s, 26, x + w - 20 - K.textWidth(s, 26), ly, K.DARK)
                ly = ly + 42
            end
        end
        local ty = y + h * 0.52
        if cur and cur.index then
            K.rrect(bb, x + 20, ty, w - 40, 60, IDX[cur.index] or K.GRAY, 14)
            K.drawText(bb, "Carbon intensity now: " .. cur.index, 30, x + 20, ty, w - 40, 60, K.BLACK, true)
        end
        local renew = 0
        for _, m in ipairs(mix) do if m.fuel == "wind" or m.fuel == "solar" or m.fuel == "hydro" then renew = renew + (m.perc or 0) end end
        K.drawText(bb, "Wind + solar + hydro: " .. K.fmt(renew, 1) .. "%", 26, x, ty + 66, w, 36, K.C.green, true)
        if series and #series > 1 then
            K.lineChart(bb, x + 10, ty + 110, w - 20, h - (ty - y) - 150, series, K.C.purple, function(v) return K.fmt(v, 0) end)
            K.drawTextL(bb, "Today's intensity (half-hourly, gCO2/kWh)", 20, x + 60, y + h - 36, K.DARK)
        end
    end
    G = K.game{ title = "UK Grid Mix", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Refresh", callback = load }, { text = "About", callback = function() K.viewer("UK Grid Mix", "Live data from the National Energy System Operator's Carbon Intensity API (carbonintensity.org.uk) for Great Britain.\n\nThe donut shows the current generation mix; the number in the middle is grams of CO₂ emitted per kWh of electricity. Run the dishwasher when the index is low!") end } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gridmix", is_doc_only = false }
