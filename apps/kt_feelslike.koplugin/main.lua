-- Feels Like: Wind chill, heat index, humidex and dew point from temperature, wind and humidity
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.feelslike = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "feelslike", title = "Feels Like", on_close = on_close, inputs = {
        { key = "t", label = "Air temperature", default = 30, num = true },
        { key = "unit", label = "Units", default = "°C", choices = { "°C", "°F" } },
        { key = "wind", label = "Wind speed (km/h)", default = 10, num = true },
        { key = "rh", label = "Relative humidity (%)", default = 60, num = true },
    }, compute = function(v)
        local tc = v.unit == "°F" and (v.t - 32) * 5 / 9 or v.t
        local tf = tc * 9 / 5 + 32
        local rh = math.max(1, math.min(100, v.rh))
        local a, b = 17.27, 237.7
        local al = a * tc / (b + tc) + math.log(rh / 100)
        local dew = b * al / (a - al)
        local out = {}
        local function both(c) return string.format("%s °C / %s °F", K.fmt(c, 1), K.fmt(c * 9 / 5 + 32, 1)) end
        local feels = tc
        if tc <= 10 and v.wind > 4.8 then
            local wc = 13.12 + 0.6215 * tc - 11.37 * v.wind ^ 0.16 + 0.3965 * tc * v.wind ^ 0.16
            out[#out + 1] = { "Wind chill", both(wc) }
            feels = wc
        else out[#out + 1] = { "Wind chill", "only below 10 °C with wind" } end
        if tf >= 80 then
            local hi = -42.379 + 2.04901523 * tf + 10.14333127 * rh - 0.22475541 * tf * rh - 6.83783e-3 * tf * tf - 5.481717e-2 * rh * rh + 1.22874e-3 * tf * tf * rh + 8.5282e-4 * tf * rh * rh - 1.99e-6 * tf * tf * rh * rh
            local hic = (hi - 32) * 5 / 9
            out[#out + 1] = { "Heat index", both(hic) }
            feels = hic
        else out[#out + 1] = { "Heat index", "only above 27 °C" } end
        local e = 6.11 * math.exp(5417.753 * (1 / 273.16 - 1 / (273.15 + dew)))
        local hx = tc + 0.5555 * (e - 10)
        out[#out + 1] = { "Humidex (Canada)", K.fmt(hx, 1) .. (hx >= 45 and " — dangerous" or (hx >= 40 and " — great discomfort" or (hx >= 30 and " — some discomfort" or " — comfortable"))) }
        out[#out + 1] = { "Dew point", both(dew) .. (dew >= 21 and " (oppressive)" or (dew >= 16 and " (muggy)" or (dew >= 10 and " (comfortable)" or " (dry)"))) }
        out[#out + 1] = { "Feels like", both(feels) }
        local warn = feels <= -27 and "Frostbite possible within 30 minutes" or (feels >= 41 and "Heat stroke danger" or (feels >= 32 and "Heat exhaustion possible with activity" or "No special risk"))
        out[#out + 1] = { "Advice", warn }
        return out
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_feelslike", is_doc_only = false }
