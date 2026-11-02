-- Subscriptions: Track subscriptions and their monthly and yearly cost
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.subs = function(on_close)
    local K = require("ktkit")
    local function monthly(r) local c = r.cost or 0; return r.per == "year" and c / 12 or (r.per == "week" and c * 52 / 12 or c) end
    K.records{ app = "subs", title = "Subscriptions", noun = "subscription", on_close = on_close,
        fields = { { key = "name", label = "Service" }, { key = "cost", label = "Cost", num = true, default = 9.99 }, { key = "per", label = "Per (month/year/week)", default = "month" },
            { key = "renew", label = "Next renewal YYYY-MM-DD", default = "" } },
        text = function(r) return r.name .. (r.renew ~= "" and ("  · renews " .. r.renew) or "") end,
        mandatory = function(r) return string.format("%.2f/mo", monthly(r)) end,
        sort = function(a, b) return monthly(a) > monthly(b) end,
        summary = function(recs) local s = 0 for _, r in ipairs(recs) do s = s + monthly(r) end return string.format("Total %.2f per month = %.2f per year", s, s * 12) end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_subs", is_doc_only = false }
