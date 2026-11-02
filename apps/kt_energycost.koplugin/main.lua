-- Energy Cost: What an appliance costs to run per day, month and year
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.energycost = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "energycost", title = "Energy Cost", on_close = on_close,
        inputs = { { key = "w", label = "Power (watts)", default = 60, num = true }, { key = "h", label = "Hours per day", default = 5, num = true },
            { key = "p", label = "Price per kWh", default = 0.30, num = true }, { key = "n", label = "How many devices", default = 1, num = true } },
        compute = function(v)
            local kwhDay = (v.w or 0) * (v.h or 0) * (v.n or 1) / 1000
            local p = v.p or 0
            return { { "kWh per day", K.fmt(kwhDay, 3) }, { "Cost per day", K.fmt(kwhDay * p, 3) }, { "Cost per month", K.fmt(kwhDay * p * 30.4, 2) },
                { "Cost per year", K.fmt(kwhDay * p * 365, 2) }, { "kWh per year", K.fmt(kwhDay * 365, 1) },
                { "CO₂ per year (~0.4 kg/kWh)", K.fmt(kwhDay * 365 * 0.4, 1) .. " kg" },
                { "This e-reader (~1 W, 2 h/day)", K.fmt(0.002 * 365 * p, 3) .. " per year" } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_energycost", is_doc_only = false }
