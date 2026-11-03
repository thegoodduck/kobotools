-- Aviation Weather: Decoded airport weather reports (METAR) and flight categories in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.metar = function(on_close)
    local K = require("ktkit")
    local st = K.settings("metar")
    local ids = st:readSetting("ids") or { "KJFK", "EGLL", "CYYZ", "LFPG", "EDDF", "RJTT", "YSSY", "KSFO" }
    local m = K.menu{ title = "Aviation Weather", items = { { text = "Loading…" } }, on_close = on_close }
    local load
    local CAT = { VFR = "green", MVFR = "blue", IFR = "red", LIFR = "purple" }
    load = function()
        K.work("Fetching METARs…", function() return K.getJSON("https://aviationweather.gov/api/data/metar?format=json&ids=" .. table.concat(ids, ",")) end, function(d)
            local items = {}
            local by = {}
            for _, r in ipairs(d or {}) do by[r.icaoId] = r end
            for i, id in ipairs(ids) do
                local r = by[id]
                if r then
                    local cat = r.fltCat or (r.fltcat) or "?"
                    items[#items + 1] = { text = id .. "  " .. (r.name or ""):sub(1, 28), mandatory = string.format("%s %s°C %s kt", cat, tostring(r.temp or "?"), tostring(r.wspd or "?")), callback = function()
                        local clouds = {}
                        for _, c in ipairs(r.clouds or {}) do clouds[#clouds + 1] = (c.cover or "") .. " " .. tostring(c.base or "") .. " ft" end
                        K.viewer(id, string.format("%s\n\nFlight category: %s\nTemperature %s °C, dew point %s °C\nWind %s° at %s kt%s\nVisibility %s\nPressure %s hPa\nClouds: %s\n\nRaw: %s",
                            r.name or "", cat, tostring(r.temp or "?"), tostring(r.dewp or "?"), tostring(r.wdir or "?"), tostring(r.wspd or "?"), r.wgst and (" gusting " .. r.wgst) or "",
                            tostring(r.visib or "?"), tostring(r.altim or "?"), #clouds > 0 and table.concat(clouds, ", ") or "clear", r.rawOb or ""), { font_size = 26 })
                    end, hold_callback = function() table.remove(ids, i); st:saveSetting("ids", ids); st:flush(); load() end }
                else items[#items + 1] = { text = id .. "  (no report)", hold_callback = function() table.remove(ids, i); st:saveSetting("ids", ids); st:flush(); load() end } end
            end
            items[#items + 1] = { text = "＋ Add airport (ICAO code)", callback = function() K.input("ICAO code", "e.g. KLAX, EGKK", function(t) t = t:upper():gsub("%s", ""); if #t == 4 then ids[#ids + 1] = t; st:saveSetting("ids", ids); st:flush(); load() end end) end }
            items[#items + 1] = { text = "↻ Refresh · VFR / MVFR / IFR / LIFR = good → poor", callback = load }
            K.refill(m, "Aviation Weather (hold = remove)", items)
        end)
    end
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_metar", is_doc_only = false }
