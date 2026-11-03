-- Stair Calculator: Plan a staircase: number of steps, riser height, tread depth and stringer length from the total rise
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.stairs = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "stairs", title = "Stair Calculator", on_close = on_close, inputs = {
        { key = "rise", label = "Total rise, floor to floor (cm)", default = 270, num = true },
        { key = "target", label = "Target riser height (cm)", default = 18, num = true },
        { key = "tread", label = "Tread depth (cm)", default = 26, num = true },
    }, compute = function(v)
        local n = math.max(1, math.floor(v.rise / v.target + 0.5))
        local r = v.rise / n
        local run = v.tread * (n - 1)
        local angle = math.deg(math.atan(r / v.tread))
        local rule = 2 * r + v.tread
        return {
            { "Number of risers", tostring(n) }, { "Riser height", K.fmt(r, 1) .. " cm" }, { "Number of treads", tostring(n - 1) },
            { "Total run", K.fmt(run, 0) .. " cm" }, { "Stringer length", K.fmt(math.sqrt(run ^ 2 + v.rise ^ 2), 0) .. " cm" },
            { "Pitch", K.fmt(angle, 1) .. "°" .. (angle > 42 and " — steep" or (angle < 30 and " — gentle" or " — comfortable")) },
            { "2 risers + tread", K.fmt(rule, 1) .. " cm (comfortable: 60–64)" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_stairs", is_doc_only = false }
