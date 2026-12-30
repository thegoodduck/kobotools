-- Workout Log: weekly totals. Run from the repo root: luajit apps/kt_workouts.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_workouts.koplugin/app.lua", { "totals" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function num(s) local y, m, d = tostring(s):match("^(%d+)-(%d+)-(%d+)$"); if not y then return nil end return math.floor(os.time{ year = y, month = m, day = d, hour = 12 } / 86400) end
local today = num("2026-12-30")
local recs = {
    { date = "2026-12-30", min = 30 }, { date = "2026-12-24", min = 45 }, { date = "2026-12-23", min = 60 },
    { date = "2027-12-30", min = 90 }, { date = "junk", min = 10 }, { date = "2026-12-28", min = 12.5 },
}
local w, t = E.totals(recs, today, num)
eq(w, 87.5, "today, Dec 24 (6 days ago) and Dec 28 count; Dec 23 and a 2027 typo do not")
eq(t, 247.5, "all time counts everything")
w = E.totals({ { date = "2026-12-31", min = 20 }, { date = "2027-01-01", min = 25 } }, num("2027-01-06"), num)
eq(w, 45, "across New Year")
w = E.totals({ { date = "2028-02-29", min = 20 } }, num("2028-03-06"), num)
eq(w, 20, "Feb 29 2028 is 6 days before Mar 6")
w = E.totals({ { date = "2027-03-08", min = 15 } }, num("2027-03-14"), num)
eq(w, 15, "across DST")
w, t = E.totals({}, today, num)
eq(w, 0, "empty"); eq(t, 0, "empty total")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
