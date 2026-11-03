-- Distance to Horizon: How far can you see from a height? And can you spot a lighthouse or mountain beyond the curve?
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.horizon = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "horizon", title = "Distance to Horizon", on_close = on_close, inputs = {
        { key = "h", label = "Your eye height (m)", default = 1.7, num = true },
        { key = "t", label = "Target height (m), e.g. a lighthouse", default = 30, num = true },
    }, compute = function(v)
        local function d(hh) return 3.57 * math.sqrt(math.max(0, hh)) end
        local refr = function(hh) return 3.86 * math.sqrt(math.max(0, hh)) end
        return {
            { "Your horizon", K.fmt(d(v.h), 1) .. " km (" .. K.fmt(d(v.h) / 1.609, 1) .. " mi)" },
            { "With normal refraction", K.fmt(refr(v.h), 1) .. " km" },
            { "Target visible up to", K.fmt(d(v.h) + d(v.t), 1) .. " km away" },
            { "Examples", "On a beach (1.7 m): 4.7 km · 10th floor (30 m): 20 km · plane at 10 km: 357 km" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_horizon", is_doc_only = false }
