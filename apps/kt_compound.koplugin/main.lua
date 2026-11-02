-- Savings Growth: Compound interest: savings with monthly deposits, chart of growth
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.compound = function(on_close)
    local K = require("ktkit")
    local function calc(v)
        local bal, dep, r, yrs = v.p or 0, v.m or 0, (v.r or 0) / 100 / 12, v.y or 0
        local deposits = bal
        local by = {}
        for mth = 1, math.floor(yrs * 12) do
            bal = bal * (1 + r) + dep
            deposits = deposits + dep
            if mth % 12 == 0 then by[#by + 1] = { tostring(mth / 12), bal } end
        end
        return bal, deposits, by
    end
    K.calcApp{ app = "compound", title = "Savings Growth", on_close = on_close,
        inputs = { { key = "p", label = "Starting amount", default = 1000, num = true }, { key = "m", label = "Monthly deposit", default = 100, num = true },
            { key = "r", label = "Annual interest %", default = 5, num = true }, { key = "y", label = "Years", default = 10, num = true } },
        compute = function(v)
            local bal, dep, by = calc(v)
            local out = { { "Final balance", K.fmt(bal, 2) }, { "Total deposited", K.fmt(dep, 2) }, { "Interest earned", K.fmt(bal - dep, 2) },
                { "Doubling time (rule of 72)", (v.r or 0) > 0 and (K.fmt(72 / v.r, 1) .. " years") or "—" } }
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_compound", is_doc_only = false }
