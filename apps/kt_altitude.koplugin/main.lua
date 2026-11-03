-- Altitude & Pressure: Convert between altitude and air pressure; boiling point of water and oxygen level at height
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.altitude = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "altitude", title = "Altitude & Pressure", on_close = on_close, inputs = {
        { key = "alt", label = "Altitude (m)", default = 2500, num = true },
        { key = "p", label = "Or pressure (hPa, 0 = use altitude)", default = 0, num = true },
    }, compute = function(v)
        local alt = v.alt
        if v.p > 0 then alt = 44330 * (1 - (v.p / 1013.25) ^ (1 / 5.255)) end
        local p = 1013.25 * (1 - alt / 44330) ^ 5.255
        local boil = 100 - alt * 0.00335
        local o2 = p / 1013.25 * 20.9
        return {
            { "Altitude", K.fmt(alt, 0) .. " m (" .. K.fmt(alt * 3.281, 0) .. " ft)" },
            { "Air pressure", K.fmt(p, 1) .. " hPa (" .. K.fmt(p / 33.864, 2) .. " inHg)" },
            { "Water boils at", K.fmt(boil, 1) .. " °C — pasta takes longer up high" },
            { "Oxygen available", K.fmt(o2, 1) .. "% of sea-level equivalent " .. K.fmt(p / 1013.25 * 100, 0) .. "%" },
            { "Air temperature drop (standard)", "−" .. K.fmt(alt * 0.0065, 1) .. " °C vs sea level" },
            { "Altitude sickness risk", alt > 2500 and "possible — ascend slowly, drink water" or "low" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_altitude", is_doc_only = false }
