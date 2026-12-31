-- Birthdays: countdown and age rules. Run from the repo root: luajit apps/kt_birthdays.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_birthdays.koplugin/app.lua", { "civil", "isLeap", "nextIn" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function nx(date, y, m, d) return E.nextIn(date, y, m, d) end

-- today is Wed 2026-12-30
eq(nx("1990-12-30", 2026, 12, 30), 0, "birthday today")
eq(select(3, nx("1990-12-30", 2026, 12, 30)), 36, "turns 36 today")
eq(nx("1990-12-31", 2026, 12, 30), 1, "tomorrow")
eq(nx("2000-01-01", 2026, 12, 30), 2, "across the year end")
eq(select(2, nx("2000-01-01", 2026, 12, 30)), 2027, "next celebration in 2027")
eq(select(3, nx("2000-01-01", 2026, 12, 30)), 27, "turns 27 (in 2027)")
eq(nx("12-29", 2026, 12, 30), 364, "yesterday -> 364 days (2027 not leap)")
eq(select(3, nx("12-29", 2026, 12, 30)), nil, "no year, no age")
eq(nx("1985-12-29", 2027, 12, 30), 365, "yesterday in 2027 -> 365 days (2028 is leap)")
eq(select(3, nx("1985-12-29", 2026, 12, 30)), 42, "already had it this year: next age is 42")
-- Feb 29 birthdays
eq(nx("2000-02-29", 2027, 2, 28), 1, "2027: celebrated Mar 1")
eq(nx("2000-02-29", 2027, 3, 1), 0, "Mar 1 2027 is the day")
eq(select(3, nx("2000-02-29", 2027, 3, 1)), 27, "turns 27 on Mar 1 2027 (old code said 28)")
eq(nx("2000-02-29", 2027, 3, 2), 364, "after it: next is Feb 29 2028")
eq(nx("2000-02-29", 2028, 2, 29), 0, "2028 is leap: Feb 29 itself")
eq(select(3, nx("2000-02-29", 2028, 2, 29)), 28, "turns 28")
eq(nx("2000-02-29", 2028, 2, 28), 1, "Feb 28 2028: tomorrow")
eq(nx("02-29", 2100, 2, 28), 1, "2100 is not leap: Mar 1")
-- leap year in between
eq(nx("03-01", 2028, 2, 28), 2, "2028: Feb 29 in between")
eq(nx("03-01", 2027, 2, 28), 1, "2027: no Feb 29")
-- DST does not change day counts
eq(nx("03-15", 2027, 3, 13), 2, "across DST start")
eq(nx("11-08", 2027, 11, 6), 2, "across DST end")
-- bad input
eq(nx("", 2026, 12, 30), 999, "empty")
eq(nx("hello", 2026, 12, 30), 999, "text")
eq(nx("2020-13-01", 2026, 12, 30), 999, "month 13")
eq(nx("2020-00-10", 2026, 12, 30), 999, "month 0")
eq(nx(nil, 2026, 12, 30), 999, "nil")
eq(nx("1990-5-7", 2027, 5, 7), 0, "single-digit month and day")
eq(nx("1990-05-17 ", 2027, 5, 10), 7, "trailing space")
-- every day of a year: countdown is within 0..365 and hits 0 on the day
local zero = 0
for k = 0, 364 do
    local t = os.date("!*t", (E.civil(2027, 1, 1) + k) * 86400)
    local v = nx("1999-07-04", t.year, t.month, t.day)
    if v == 0 then zero = zero + 1 end
    eq(v >= 0 and v <= 365, true, "range on day " .. k)
end
eq(zero, 1, "exactly one birthday per year")

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
