-- Pollen Forecast: Hourly pollen levels for birch, grass, alder, ragweed and more (Europe, Open-Meteo)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pollen = function(on_close)
    local K = require("ktkit")
    local G
    local data
    local KINDS = { { "birch_pollen", "Birch" }, { "grass_pollen", "Grass" }, { "alder_pollen", "Alder" }, { "mugwort_pollen", "Mugwort" }, { "olive_pollen", "Olive" }, { "ragweed_pollen", "Ragweed" } }
    local function load(force)
        K.location("pollen", function(l)
            K.work("Loading pollen…", function()
                local f = {} for _, k in ipairs(KINDS) do f[#f + 1] = k[1] end
                return K.getJSON(string.format("https://air-quality-api.open-meteo.com/v1/air-quality?latitude=%.3f&longitude=%.3f&forecast_days=3&timezone=auto&hourly=%s", l.lat, l.lon, table.concat(f, ",")))
            end, function(d) data = d; G.set(l.name .. " · max grains/m³ per day"); G.redraw(true) end)
        end, force)
    end
    local function level(v) return v < 10 and 1 or (v < 50 and 2 or (v < 200 and 3 or 4)) end
    local LC = { K.C.green, K.C.yellow, K.C.orange, K.C.red }
    local LN = { "low", "moderate", "high", "very high" }
    local function paint(bb, x, y, w, h)
        if not data or not data.hourly then K.drawText(bb, "No data (pollen covers Europe)", 34, x, y, w, h, K.GRAY) return end
        local times = data.hourly.time or {}
        local days = {}
        for i, t in ipairs(times) do local d = t:sub(1, 10); if not days[#days] or days[#days].d ~= d then days[#days + 1] = { d = d, from = i } end; days[#days].to = i end
        local cw = math.floor((w - 220) / math.max(1, #days))
        for j, dy in ipairs(days) do K.drawText(bb, os.date("%a %d", K.dayNum(dy.d) * 86400 + 43200), 28, x + 220 + (j - 1) * cw, y, cw, 50, K.BLACK, true) end
        local rh = math.floor((h - 160) / #KINDS)
        for i, k in ipairs(KINDS) do
            local yy = y + 60 + (i - 1) * rh
            K.drawTextL(bb, k[2], 32, x, yy + math.floor(rh / 2) - 18, K.BLACK, true)
            local series = data.hourly[k[1]] or {}
            for j, dy in ipairs(days) do
                local mx = 0
                for t = dy.from, dy.to do mx = math.max(mx, tonumber(series[t]) or 0) end
                local lv = level(mx)
                K.rbox(bb, x + 220 + (j - 1) * cw + 6, yy + 6, cw - 12, rh - 12, LC[lv], K.BLACK, 2, 12)
                K.drawText(bb, K.fmt(mx, 0), 30, x + 220 + (j - 1) * cw, yy, cw, rh - 30, K.BLACK, true)
                K.drawText(bb, LN[lv], 20, x + 220 + (j - 1) * cw, yy + rh - 46, cw, 30, K.BLACK)
            end
        end
    end
    G = K.game{ title = "Pollen Forecast", color = K.C.lime, paint = paint, on_close = on_close, rows = {
        { { text = "Place…", callback = function() load(true) end }, { text = "Refresh", callback = function() load(false) end } } } }
    G.set("Loading…"); G.show()
    load(false)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pollen", is_doc_only = false }
