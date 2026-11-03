-- Calories Burned: Calories used by walking, running, cycling, swimming, yoga, gardening and more, by weight and minutes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.calorieburn = function(on_close)
    local K = require("ktkit")
    local ACTS = { { "Walking (5 km/h)", 3.5 }, { "Brisk walking (6.5 km/h)", 5.0 }, { "Running (8 km/h)", 8.3 }, { "Running (11 km/h)", 11.0 }, { "Cycling, leisure", 6.8 }, { "Cycling, fast", 10.0 },
        { "Swimming, moderate", 6.0 }, { "Yoga", 2.5 }, { "Gardening", 3.8 }, { "Dancing", 5.0 }, { "Hiking", 6.0 }, { "Weight training", 5.0 }, { "Housework", 3.3 }, { "Skiing", 7.0 }, { "Reading", 1.3 } }
    local names = {}
    for i, a in ipairs(ACTS) do names[i] = a[1] end
    K.calcApp{ app = "calorieburn", title = "Calories Burned", on_close = on_close, inputs = {
        { key = "act", label = "Activity", default = ACTS[1][1], choices = names },
        { key = "kg", label = "Your weight (kg)", default = 70, num = true },
        { key = "min", label = "Minutes", default = 30, num = true },
    }, compute = function(v)
        local met = 3.5
        for _, a in ipairs(ACTS) do if a[1] == v.act then met = a[2] end end
        local kcal = met * 3.5 * v.kg / 200 * v.min
        return {
            { "Calories burned", K.fmt(kcal, 0) .. " kcal" }, { "Intensity", K.fmt(met, 1) .. " METs" .. (met < 3 and " (light)" or (met < 6 and " (moderate)" or " (vigorous)")) },
            { "Per hour", K.fmt(kcal / v.min * 60, 0) .. " kcal" }, { "Equivalent to", K.fmt(kcal / 90, 1) .. " apples or " .. K.fmt(kcal / 250, 1) .. " chocolate bars" },
            { "Note", "Estimates from the Compendium of Physical Activities; individuals vary." },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_calorieburn", is_doc_only = false }
