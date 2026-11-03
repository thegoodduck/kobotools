-- Grade Calculator: Weighted average of marks, what you need on the final exam, and letter grade
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.grades = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "grades", title = "Grade Calculator", on_close = on_close,
        inputs = { { key = "m", label = "Marks as score/max@weight, comma separated", default = "78/100@20, 85/100@20, 18/20@10", multiline = true },
            { key = "target", label = "Target overall %", default = 80, num = true }, { key = "fw", label = "Final exam weight %", default = 50, num = true } },
        compute = function(v)
            local sw, s = 0, 0
            local n = 0
            for sc, mx, wt in tostring(v.m or ""):gmatch("([%d%.]+)%s*/%s*([%d%.]+)%s*@%s*([%d%.]+)") do
                sc, mx, wt = tonumber(sc), tonumber(mx), tonumber(wt)
                if mx and mx > 0 then s = s + sc / mx * wt; sw = sw + wt; n = n + 1 end
            end
            if sw == 0 then return "Enter marks like 78/100@20" end
            local avg = s / sw * 100
            local done = s -- weighted points earned out of sw
            local total = sw + (v.fw or 0)
            local need = ((v.target or 80) / 100 * total - done) / math.max(0.0001, (v.fw or 0)) * 100
            local letter = avg >= 90 and "A" or (avg >= 80 and "B" or (avg >= 70 and "C" or (avg >= 60 and "D" or "F")))
            return { { "Assessments", n }, { "Weighted average", K.fmt(avg, 2) .. "% (" .. letter .. ")" }, { "Weight counted", K.fmt(sw, 1) .. "%" },
                { "Needed on final for " .. (v.target or 80) .. "%", (v.fw or 0) > 0 and (K.fmt(need, 1) .. "%" .. (need > 100 and " (not reachable)" or (need <= 0 and " (already secured!)" or ""))) or "—" } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_grades", is_doc_only = false }
