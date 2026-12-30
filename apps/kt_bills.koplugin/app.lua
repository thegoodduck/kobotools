-- Bills: Recurring bills with due dates, paid status and monthly total
-- ENGINE START
-- days since 1970-01-01 for a calendar date (pure arithmetic: no time zone or DST effects)
local function civil(y, m, d)
    y = (m <= 2) and y - 1 or y
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
    return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
end
local function daysIn(y, m)
    if m == 2 then return (y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)) and 29 or 28 end
    return (m == 4 or m == 6 or m == 9 or m == 11) and 30 or 31
end
-- A bill due on day `due` of each month (1-31; past the month's end it falls on the last day),
-- last marked paid in month `paid` ("YYYY-MM" or nil), looked at on y-m-d.
-- Returns the days until it is due (0 = today, negative = this month's bill is overdue) and whether
-- this month's bill is paid (then the count runs to next month's due day).
local function billDue(due, paid, y, m, d)
    due = math.max(1, math.min(31, math.floor(tonumber(due) or 1)))
    local paidThis = paid == string.format("%04d-%02d", y, m)
    local ty, tm = y, m
    if paidThis then
        tm = m + 1
        if tm > 12 then ty, tm = y + 1, 1 end
    end
    return civil(ty, tm, math.min(due, daysIn(ty, tm))) - civil(y, m, d), paidThis
end
local function dueText(days, paid)
    if paid then return "paid" end
    if days < 0 then return "overdue " .. -days .. "d" end
    if days == 0 then return "due today" end
    if days == 1 then return "due tomorrow" end
    return "due in " .. days .. "d"
end
-- ENGINE END
return function(on_close)
    local K = require("ktkit")
    local function nextDue(r)
        local t = os.date("*t")
        return billDue(r.day, r.paid, t.year, t.month, t.day)
    end
    K.records{ app = "bills", title = "Bills", noun = "bill", on_close = on_close,
        fields = { { key = "name", label = "Bill" }, { key = "amount", label = "Amount", num = true, default = 50 }, { key = "day", label = "Due day of month (1-31; 31 = last day)", num = true, default = 1 } },
        text = function(r) local d, paid = nextDue(r); return (paid and "✓ " or (d <= 3 and "⚠ " or "")) .. r.name end,
        mandatory = function(r) local d, paid = nextDue(r); return K.fmt(r.amount, 2) .. "  " .. dueText(d, paid) end,
        sort = function(a, b) return nextDue(a) < nextDue(b) end,
        summary = function(recs) local s, unpaid = 0, 0 for _, r in ipairs(recs) do s = s + (r.amount or 0); if r.paid ~= os.date("%Y-%m") then unpaid = unpaid + (r.amount or 0) end end
            return string.format("Monthly total %.2f · still to pay this month %.2f", s, unpaid) end,
        actions = { { text = "Mark paid this month", fn = function(r) r.paid = os.date("%Y-%m") end }, { text = "Mark unpaid", fn = function(r) r.paid = nil end } },
    }
end
