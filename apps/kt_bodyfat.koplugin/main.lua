-- Body Fat Estimate: US Navy tape-measure body fat estimate from height, neck and waist (and hips), with category
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bodyfat = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "bodyfat", title = "Body Fat Estimate", on_close = on_close, inputs = {
        { key = "sex", label = "Sex", default = "Female", choices = { "Female", "Male" } },
        { key = "h", label = "Height (cm)", default = 170, num = true },
        { key = "neck", label = "Neck (cm)", default = 34, num = true },
        { key = "waist", label = "Waist at navel (cm)", default = 80, num = true },
        { key = "hip", label = "Hips (cm, women)", default = 98, num = true },
    }, compute = function(v)
        local log10 = function(n) return math.log(n) / math.log(10) end
        local bf
        if v.sex == "Male" then bf = 495 / (1.0324 - 0.19077 * log10(v.waist - v.neck) + 0.15456 * log10(v.h)) - 450
        else bf = 495 / (1.29579 - 0.35004 * log10(v.waist + v.hip - v.neck) + 0.22100 * log10(v.h)) - 450 end
        local cats = v.sex == "Male" and { { 6, "essential" }, { 14, "athletic" }, { 18, "fit" }, { 25, "average" }, { 99, "above average" } } or { { 14, "essential" }, { 21, "athletic" }, { 25, "fit" }, { 32, "average" }, { 99, "above average" } }
        local cat = "?"
        for _, c in ipairs(cats) do if bf < c[1] then cat = c[2]; break end end
        return { { "Body fat", K.fmt(bf, 1) .. "%" }, { "Category", cat }, { "Method", "U.S. Navy circumference formula, typically within ±3–4%" } }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bodyfat", is_doc_only = false }
