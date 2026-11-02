-- Calorie Needs: BMR and daily calorie needs (Mifflin-St Jeor) with activity levels and macros
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bmr = function(on_close)
    local K = require("ktkit")
    local ACT = { "Sedentary", "Light (1-3 days/wk)", "Moderate (3-5 days/wk)", "Active (6-7 days/wk)", "Very active" }
    local F = { 1.2, 1.375, 1.55, 1.725, 1.9 }
    K.calcApp{ app = "bmr", title = "Calorie Needs", on_close = on_close,
        inputs = { { key = "sex", label = "Sex", default = "female", choices = { "female", "male" } }, { key = "age", label = "Age", default = 35, num = true },
            { key = "kg", label = "Weight (kg)", default = 70, num = true }, { key = "cm", label = "Height (cm)", default = 170, num = true },
            { key = "act", label = "Activity", default = ACT[2], choices = ACT } },
        compute = function(v)
            local bmr = 10 * (v.kg or 0) + 6.25 * (v.cm or 0) - 5 * (v.age or 0) + (v.sex == "male" and 5 or -161)
            local f = 1.375
            for i, a in ipairs(ACT) do if a == v.act then f = F[i] end end
            local tdee = bmr * f
            return { { "BMR (at rest)", K.fmt(bmr, 0) .. " kcal" }, { "Maintenance", K.fmt(tdee, 0) .. " kcal/day" }, { "Mild loss (−0.25 kg/wk)", K.fmt(tdee - 275, 0) .. " kcal" },
                { "Loss (−0.5 kg/wk)", K.fmt(tdee - 550, 0) .. " kcal" }, { "Gain (+0.25 kg/wk)", K.fmt(tdee + 275, 0) .. " kcal" },
                { "Protein (1.6 g/kg)", K.fmt((v.kg or 0) * 1.6, 0) .. " g" }, { "Water (~35 ml/kg)", K.fmt((v.kg or 0) * 0.035, 1) .. " L" },
                { "Note", "Estimates only, not medical advice." } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bmr", is_doc_only = false }
