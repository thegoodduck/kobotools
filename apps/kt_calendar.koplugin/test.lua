-- Calendar: month lengths, weekdays, month grid, month stepping. Run: luajit apps/kt_calendar.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_calendar.koplugin/app.lua", { "daysIn", "weekday", "addMonths", "grid" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end

eq(E.weekday(2026, 12, 30), 3, "Dec 30 2026 is a Wednesday")
eq(E.weekday(2027, 1, 1), 5, "Jan 1 2027 is a Friday")
eq(E.weekday(2028, 2, 29), 2, "Feb 29 2028 is a Tuesday")
eq(E.weekday(2000, 1, 1), 6, "Jan 1 2000 was a Saturday")
eq(E.weekday(1970, 1, 1), 4, "Jan 1 1970 was a Thursday")
-- every day 1990..2040 against the C library in UTC (weekday and month length)
local ok, t = true, os.time{ year = 1990, month = 1, day = 1, hour = 12 }
local base = os.time{ year = 1970, month = 1, day = 1, hour = 12 }
local d0 = math.floor((t - base) / 86400 + 0.5)
for k = 0, 51 * 366 - 1 do
    local u = os.date("!*t", (d0 + k) * 86400 + 43200)
    if u.year > 2040 then break end
    if E.weekday(u.year, u.month, u.day) ~= u.wday - 1 then ok = false; print("weekday wrong", u.year, u.month, u.day) break end
    local nxt = os.date("!*t", (d0 + k + 1) * 86400 + 43200)
    if nxt.month ~= u.month and E.daysIn(u.year, u.month) ~= u.day then ok = false; print("length wrong", u.year, u.month) break end
end
eq(ok, true, "1990..2040 match the C library")
eq(E.daysIn(2027, 2), 28, "Feb 2027"); eq(E.daysIn(2028, 2), 29, "Feb 2028"); eq(E.daysIn(2100, 2), 28, "Feb 2100")
eq(E.daysIn(2000, 2), 29, "Feb 2000"); eq(E.daysIn(2026, 12), 31, "Dec"); eq(E.daysIn(2027, 4), 30, "April")
-- month stepping
local function step(y, m, d) local a, b = E.addMonths(y, m, d); return a .. "-" .. b end
eq(step(2026, 12, 1), "2027-1", "Dec -> Jan"); eq(step(2027, 1, -1), "2026-12", "Jan -> Dec")
eq(step(2026, 12, 13), "2028-1", "+13"); eq(step(2026, 1, -13), "2024-12", "-13"); eq(step(2026, 6, 0), "2026-6", "0")
eq(step(2026, 12, -24), "2024-12", "-24")
-- grids (offset, days, rows)
local function g(y, m, mf) local o, d, r = E.grid(y, m, mf); return o .. "/" .. d .. "/" .. r end
eq(g(2026, 12, true), "1/31/5", "Dec 2026, Monday first: starts Tuesday")
eq(g(2026, 12, false), "2/31/5", "Dec 2026, Sunday first")
eq(g(2027, 2, true), "0/28/4", "Feb 2027 Monday first: exactly 4 rows")
eq(g(2026, 2, false), "0/28/4", "Feb 2026 Sunday first: exactly 4 rows")
eq(g(2027, 5, true), "5/31/6", "May 2027 needs 6 rows")
eq(g(2028, 2, true), "1/29/5", "Feb 2028")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
