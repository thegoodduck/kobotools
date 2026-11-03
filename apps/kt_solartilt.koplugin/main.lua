-- Solar Panel Tilt: Best panel angle for your latitude by season, sun height at noon, and a rough yearly energy estimate
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.solartilt = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "solartilt", title = "Solar Panel Tilt", on_close = on_close, inputs = {
        { key = "lat", label = "Latitude (° north positive)", default = 43.7, num = true },
        { key = "kw", label = "Panel size (kW peak)", default = 4, num = true },
        { key = "sun", label = "Sunny hours per year (approx.)", default = 2000, num = true },
    }, compute = function(v)
        local L = math.abs(v.lat)
        local face = v.lat >= 0 and "south" or "north"
        return {
            { "Face the panels", "due " .. face },
            { "Best fixed year-round tilt", K.fmt(L * 0.87 + 3.1, 0) .. "°" },
            { "Summer tilt", K.fmt(math.max(0, L - 15), 0) .. "°" }, { "Winter tilt", K.fmt(math.min(90, L + 15), 0) .. "°" },
            { "Noon sun height, summer solstice", K.fmt(90 - L + 23.44, 1) .. "°" }, { "Noon sun height, winter solstice", K.fmt(math.max(0, 90 - L - 23.44), 1) .. "°" },
            { "Rough yearly output", K.fmt(v.kw * v.sun * 0.78, 0) .. " kWh (78% system efficiency)" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_solartilt", is_doc_only = false }
