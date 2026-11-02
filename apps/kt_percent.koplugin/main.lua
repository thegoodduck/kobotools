-- Percentages: Percent of, change, increase/decrease, discount and tax
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.percent = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "percent", title = "Percentages", on_close = on_close,
        inputs = { { key = "a", label = "Value A", default = 80, num = true }, { key = "b", label = "Value B", default = 100, num = true },
            { key = "p", label = "Percent P", default = 15, num = true } },
        compute = function(v)
            local a, b, p = v.a or 0, v.b or 0, v.p or 0
            return {
                { "P% of B", K.fmt(b * p / 100, 2) },
                { "A is what % of B", b ~= 0 and (K.fmt(a / b * 100, 2) .. "%") or "—" },
                { "Change A → B", a ~= 0 and (K.fmt((b - a) / a * 100, 2) .. "%") or "—" },
                { "B + P%", K.fmt(b * (1 + p / 100), 2) },
                { "B − P% (discount)", K.fmt(b * (1 - p / 100), 2) },
                { "B before P% tax", K.fmt(b / (1 + p / 100), 2) },
                { "Tax in B at P%", K.fmt(b - b / (1 + p / 100), 2) },
                { "A:B ratio", b ~= 0 and K.fmt(a / b, 4) or "—" },
            }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_percent", is_doc_only = false }
