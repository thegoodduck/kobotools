-- Habits: day numbers and streaks. Run from the repo root: luajit apps/kt_habits.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_habits.koplugin/app.lua", { "civil", "keyOf", "dayNum", "weekdayOf", "streaks" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end

-- keyOf / dayNum round trip, checked against the C library in UTC, 1999..2031
local d0 = E.civil(1999, 1, 1)
local trips = 0
for k = 0, 33 * 366 do
    local key = os.date("!%Y-%m-%d", (d0 + k) * 86400)
    if E.keyOf(d0 + k) ~= key or E.dayNum(key) ~= d0 + k then eq(E.keyOf(d0 + k), key, "round trip " .. key) break end
    trips = trips + 1
end
eq(trips, 33 * 366 + 1, "all days 1999..2031 round-trip")
eq(E.keyOf(E.civil(2026, 12, 30)), "2026-12-30", "today")
eq(E.keyOf(E.civil(2026, 12, 31) + 1), "2027-01-01", "year end")
eq(E.keyOf(E.civil(2028, 2, 28) + 1), "2028-02-29", "leap day 2028")
eq(E.keyOf(E.civil(2027, 2, 28) + 1), "2027-03-01", "no leap day 2027")
eq(E.keyOf(E.civil(2000, 2, 28) + 1), "2000-02-29", "leap day 2000")
eq(E.keyOf(E.civil(2100, 2, 28) + 1), "2100-03-01", "no leap day 2100")
eq(E.weekdayOf(E.civil(2026, 12, 30)), 3, "Dec 30 2026 is a Wednesday")
eq(E.weekdayOf(E.civil(2027, 1, 3)), 0, "Jan 3 2027 is a Sunday")
eq(E.weekdayOf(E.civil(2028, 2, 29)), 2, "Feb 29 2028 is a Tuesday")
eq(E.dayNum("junk"), nil, "bad key")
eq(E.dayNum("2026-1-5"), E.civil(2026, 1, 5), "short key")

local function set(list) local t = {} for _, k in ipairs(list) do t[k] = true end return t end
local today = E.civil(2026, 12, 30)
local c, b = E.streaks(set{}, today); eq(c, 0, "empty cur"); eq(b, 0, "empty best")
c, b = E.streaks(set{ "2026-12-28", "2026-12-29" }, today); eq(c, 2, "today pending keeps yesterday's streak"); eq(b, 2, "best 2")
c, b = E.streaks(set{ "2026-12-28", "2026-12-29", "2026-12-30" }, today); eq(c, 3, "done today"); eq(b, 3, "best 3")
c, b = E.streaks(set{ "2026-12-27", "2026-12-28" }, today); eq(c, 0, "missed yesterday"); eq(b, 2, "best stays 2")
-- across the year end
local t2 = E.civil(2027, 1, 2)
c, b = E.streaks(set{ "2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02" }, t2); eq(c, 4, "streak across New Year"); eq(b, 4, "best across New Year")
-- across Feb 29 2028
c, b = E.streaks(set{ "2028-02-28", "2028-02-29", "2028-03-01" }, E.civil(2028, 3, 1)); eq(c, 3, "leap day streak"); eq(b, 3, "leap best")
c, b = E.streaks(set{ "2027-02-28", "2027-03-01" }, E.civil(2027, 3, 1)); eq(c, 2, "no leap day in 2027"); eq(b, 2, "best 2027")
-- across daylight-saving changes (Europe and North America, spring and autumn)
c, b = E.streaks(set{ "2027-03-27", "2027-03-28", "2027-03-29" }, E.civil(2027, 3, 29)); eq(c, 3, "EU DST start"); eq(b, 3, "EU DST start best")
c, b = E.streaks(set{ "2027-10-30", "2027-10-31", "2027-11-01" }, E.civil(2027, 11, 1)); eq(c, 3, "EU DST end"); eq(b, 3, "EU DST end best")
c, b = E.streaks(set{ "2027-03-13", "2027-03-14", "2027-03-15" }, E.civil(2027, 3, 15)); eq(b, 3, "US DST start best")
-- a whole year done: 365 days
local all = {}
for k = 0, 364 do all[E.keyOf(E.civil(2027, 1, 1) + k)] = true end
c, b = E.streaks(all, E.civil(2027, 12, 31)); eq(c, 365, "full year cur"); eq(b, 365, "full year best")
-- false entries and junk keys are ignored
local mixed = set{ "2026-12-29", "2026-12-30" }; mixed["2026-12-28"] = false; mixed["oops"] = true
c, b = E.streaks(mixed, today); eq(c, 2, "false entry breaks the streak"); eq(b, 2, "junk ignored")

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
