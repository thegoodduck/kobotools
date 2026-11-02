-- Bills: Recurring bills with due dates, paid status and monthly total
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bills = function(on_close)
    local K = require("ktkit")
    local function nextDue(r)
        local day = tonumber(r.day) or 1
        local t = os.date("*t")
        local due = os.time{ year = t.year, month = t.month, day = math.min(day, 28), hour = 12 }
        local paidThis = r.paid == os.date("%Y-%m")
        if paidThis or due < os.time{ year = t.year, month = t.month, day = t.day, hour = 0 } then
            due = os.time{ year = t.year, month = t.month + 1, day = math.min(day, 28), hour = 12 }
        end
        return math.floor((due - os.time()) / 86400) + 1, paidThis
    end
    K.records{ app = "bills", title = "Bills", noun = "bill", on_close = on_close,
        fields = { { key = "name", label = "Bill" }, { key = "amount", label = "Amount", num = true, default = 50 }, { key = "day", label = "Due day of month (1-28)", num = true, default = 1 } },
        text = function(r) local d, paid = nextDue(r); return (paid and "✓ " or (d <= 3 and "⚠ " or "")) .. r.name end,
        mandatory = function(r) local d, paid = nextDue(r); return K.fmt(r.amount, 2) .. (paid and "  paid" or ("  due in " .. d .. "d")) end,
        sort = function(a, b) return nextDue(a) < nextDue(b) end,
        summary = function(recs) local s, unpaid = 0, 0 for _, r in ipairs(recs) do s = s + (r.amount or 0); if r.paid ~= os.date("%Y-%m") then unpaid = unpaid + (r.amount or 0) end end
            return string.format("Monthly total %.2f · still to pay this month %.2f", s, unpaid) end,
        actions = { { text = "Mark paid this month", fn = function(r) r.paid = os.date("%Y-%m") end }, { text = "Mark unpaid", fn = function(r) r.paid = nil end } },
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bills", is_doc_only = false }
