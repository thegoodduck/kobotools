-- Trip Cost: Fuel cost, consumption and cost per person for a trip
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fuelcost = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "fuelcost", title = "Trip Cost", on_close = on_close,
        inputs = { { key = "d", label = "Distance (km)", default = 250, num = true }, { key = "c", label = "Consumption (L/100km)", default = 6.5, num = true },
            { key = "p", label = "Fuel price per litre", default = 1.75, num = true }, { key = "n", label = "People sharing", default = 2, num = true },
            { key = "r", label = "Round trip? (1=yes)", default = 0, num = true } },
        compute = function(v)
            local d = (v.d or 0) * ((v.r or 0) == 1 and 2 or 1)
            local litres = d * (v.c or 0) / 100
            local cost = litres * (v.p or 0)
            local mpg = (v.c or 0) > 0 and 235.215 / v.c or 0
            return { { "Distance", K.fmt(d, 1) .. " km (" .. K.fmt(d * 0.621371, 1) .. " mi)" }, { "Fuel needed", K.fmt(litres, 2) .. " L" },
                { "Total cost", K.fmt(cost, 2) }, { "Per person", K.fmt(cost / math.max(1, v.n or 1), 2) },
                { "Cost per km", K.fmt(d > 0 and cost / d or 0, 3) }, { "Economy", K.fmt(mpg, 1) .. " mpg (US)" } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fuelcost", is_doc_only = false }
