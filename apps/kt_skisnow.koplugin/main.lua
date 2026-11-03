-- Ski Snow Report: Snow depth and fresh snow forecast for famous ski resorts worldwide, in colour (Open-Meteo)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.skisnow = function(on_close)
    local K = require("ktkit")
    local RESORTS = {
        { "Whistler", 50.06, -122.95, 1800 }, { "Vail", 39.61, -106.37, 3100 }, { "Jackson Hole", 43.59, -110.83, 2700 }, { "Mont-Tremblant", 46.21, -74.58, 800 },
        { "Chamonix", 45.92, 6.87, 2300 }, { "Zermatt", 45.98, 7.73, 2900 }, { "St. Anton", 47.13, 10.27, 2300 }, { "Val d'Isère", 45.45, 6.98, 2600 },
        { "Cortina", 46.54, 12.14, 2200 }, { "Niseko", 42.86, 140.69, 1000 }, { "Hakuba", 36.70, 137.83, 1500 }, { "Thredbo", -36.50, 148.30, 1800 },
        { "Portillo", -32.84, -70.13, 2900 }, { "Gulmarg", 34.05, 74.38, 3000 },
    }
    local data
    local G
    local function load()
        local la, lo, el = {}, {}, {}
        for i, r in ipairs(RESORTS) do la[i], lo[i], el[i] = r[2], r[3], r[4] end
        K.work("Checking the snow…", function()
            return K.getJSON("https://api.open-meteo.com/v1/forecast?daily=snowfall_sum,temperature_2m_max&current=snow_depth,temperature_2m&forecast_days=7&timezone=auto&latitude=" .. table.concat(la, ",") .. "&longitude=" .. table.concat(lo, ",") .. "&elevation=" .. table.concat(el, ","))
        end, function(d)
            if type(d) ~= "table" then K.info("Could not reach Open-Meteo.") return end
            if d.latitude then d = { d } end
            data = d
            G.set("Updated " .. os.date("%H:%M") .. " · depth now, fresh snow next 7 days"); G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not data then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local rh = math.floor((h - 50) / #RESORTS)
        K.drawTextL(bb, "Resort", 20, x + 20, y + 6, K.DARK, true)
        K.drawTextL(bb, "Depth", 20, x + 290, y + 6, K.DARK, true)
        K.drawTextL(bb, "Next 7 days (cm)", 20, x + 520, y + 6, K.DARK, true)
        for i, r in ipairs(RESORTS) do
            local d = data[i] or {}
            local ry = y + 40 + (i - 1) * rh
            local depth = d.current and tonumber(d.current.snow_depth) or 0
            local tmp = d.current and tonumber(d.current.temperature_2m)
            if i % 2 == 0 then K.fill(bb, x + 10, ry, w - 20, rh, K.rgb(0xF0, 0xF6, 0xFF)) end
            K.drawTextL(bb, r[1], 24, x + 20, ry + rh / 2 - 16, K.BLACK, true)
            -- depth bar (metres)
            local bwid = math.floor(math.min(1, depth / 3) * 200)
            K.rrect(bb, x + 290, ry + rh / 2 - 12, math.max(6, bwid), 24, depth > 1 and K.C.blue or (depth > 0.3 and K.C.cyan or K.LIGHT), 8)
            K.drawTextL(bb, K.fmt(depth * 100, 0) .. " cm" .. (tmp and ("  " .. K.fmt(tmp, 0) .. "°") or ""), 18, x + 296 + math.max(6, bwid), ry + rh / 2 - 12, K.DARK)
            local sum = 0
            local fall = d.daily and d.daily.snowfall_sum or {}
            local cw = math.floor((w - 560) / 7)
            for k = 1, 7 do
                local s = tonumber(fall[k]) or 0
                sum = sum + s
                local hh = math.floor(math.min(1, s / 30) * (rh - 10))
                K.fill(bb, x + 520 + (k - 1) * cw, ry + rh - 5 - hh, cw - 4, hh, s > 15 and K.C.purple or K.C.lblue)
            end
            K.drawTextL(bb, K.fmt(sum, 0), 20, x + w - 50, ry + rh / 2 - 14, sum > 30 and K.C.purple or K.DARK, true)
        end
    end
    G = K.game{ title = "Ski Snow Report", color = K.C.cyan, paint = paint, on_close = on_close, rows = {
        { { text = "Refresh", callback = load }, { text = "About", callback = function() K.viewer("Ski Snow Report", "Snow depth and forecast snowfall come from the Open-Meteo weather model at each resort's upper-mountain elevation.\n\nModel snow depth can differ from groomed piste reports, but it shows the trend: purple bars mean a big dump is coming!") end } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_skisnow", is_doc_only = false }
