-- Bills: due-day rules. Run from the repo root: luajit apps/kt_bills.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_bills.koplugin/app.lua", { "civil", "daysIn", "billDue", "dueText" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end

-- calendar arithmetic
eq(E.civil(1970, 1, 1), 0, "epoch")
eq(E.civil(2000, 3, 1) - E.civil(2000, 2, 28), 2, "2000 is a leap year")
eq(E.civil(1900, 3, 1) - E.civil(1900, 2, 28), 1, "1900 is not")
eq(E.civil(2027, 1, 1) - E.civil(2026, 12, 31), 1, "year boundary")
eq(E.civil(2028, 3, 1) - E.civil(2028, 2, 28), 2, "2028 has Feb 29")
eq(E.civil(2026, 12, 30), 20817, "today's day number")
for y = 1999, 2030 do
    for m = 1, 12 do
        local nm, ny = m + 1, y
        if nm > 12 then nm, ny = 1, y + 1 end
        eq(E.civil(ny, nm, 1) - E.civil(y, m, 1), E.daysIn(y, m), "month length " .. y .. "-" .. m)
        eq(os.date("!%Y-%m-%d", E.civil(y, m, 15) * 86400), string.format("%04d-%02d-15", y, m), "matches os.date " .. y .. "-" .. m)
    end
end
eq(E.daysIn(2027, 2), 28, "Feb 2027"); eq(E.daysIn(2028, 2), 29, "Feb 2028"); eq(E.daysIn(2100, 2), 28, "Feb 2100")

local function due(day, paid, y, m, d) local a, p = E.billDue(day, paid, y, m, d); return a, p end
-- today is 2026-12-30
eq(due(31, nil, 2026, 12, 30), 1, "rent on the 31st, Dec 30: due tomorrow")
eq(due(30, nil, 2026, 12, 30), 0, "due today")
eq(due(1, nil, 2026, 12, 30), -29, "unpaid bill from Dec 1 shows overdue")
eq(select(2, due(1, "2026-12", 2026, 12, 30)), true, "paid flag")
eq(due(1, "2026-12", 2026, 12, 30), 2, "paid: next one Jan 1 (year boundary)")
eq(due(31, "2026-12", 2026, 12, 31), 31, "paid Dec 31 bill: next Jan 31")
eq(due(1, "2026-12", 2027, 1, 1), 0, "new month: Jan 1 bill due today even though December was paid")
-- day 31 in short months falls on the last day, not the 28th
eq(due(31, nil, 2027, 2, 1), 27, "Feb 2027: day 31 -> Feb 28")
eq(due(31, nil, 2028, 2, 1), 28, "Feb 2028: day 31 -> Feb 29")
eq(due(30, nil, 2027, 4, 29), 1, "April 30")
eq(due(31, nil, 2027, 4, 29), 1, "day 31 in April -> April 30")
eq(due(31, "2027-01", 2027, 1, 31), 28, "paid in Jan, next is Feb 28")
eq(due(29, "2028-01", 2028, 1, 29), 31, "paid in Jan 2028, next Feb 29")
eq(due(15, nil, 2027, 3, 14), 1, "across DST start (Mar 14 2027) still 1 day")
eq(due(10, nil, 2027, 11, 7), 3, "across DST end")
-- old data (1-28) and odd input
eq(due(28, nil, 2027, 2, 27), 1, "old day 28")
eq(due("5", nil, 2027, 1, 1), 4, "string day")
eq(due(nil, nil, 2027, 1, 3), -2, "missing day -> 1st")
eq(due(0, nil, 2027, 1, 1), 0, "day 0 -> 1st")
eq(due(99, nil, 2027, 6, 1), 29, "day 99 -> last day")
eq(due(7.6, nil, 2027, 1, 1), 6, "fractional day -> 7")
-- labels
eq(E.dueText(-3, false), "overdue 3d", "overdue label"); eq(E.dueText(0, false), "due today", "today label")
eq(E.dueText(1, false), "due tomorrow", "tomorrow label"); eq(E.dueText(12, false), "due in 12d", "days label")
eq(E.dueText(5, true), "paid", "paid label")

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
