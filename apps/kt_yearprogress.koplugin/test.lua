-- Year Progress: fractions and the day line. Run from the repo root: luajit apps/kt_yearprogress.koplugin/test.lua
-- (local time; also worth running with TZ=America/Montreal and TZ=Europe/London for the DST days)
local E = dofile("tools/lib/engine.lua")("apps/kt_yearprogress.koplugin/app.lua", { "progress", "dayLine" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function near(a, b, what) eq(math.abs(a - b) < 1e-9, true, what .. " (" .. a .. " vs " .. b .. ")") end
local function at(y, m, d, hh, mm) return os.time{ year = y, month = m, day = d, hour = hh, min = mm or 0 } end

local p = E.progress(at(2026, 12, 30, 0, 0))
near(p[1][2], 0, "midnight: day 0%")
eq(p[2][1], "This week", "labels")
near(p[2][2], 2 / 7, "Wed 00:00 = 2/7 of the week (weeks start Monday)")
near(p[4][2], 363 / 365, "Dec 30 00:00 = 363/365 of 2026")
eq(p[5][1], "2020s", "decade label")
p = E.progress(at(2026, 12, 30, 12, 0))
near(p[1][2], 0.5, "noon: 50%")
p = E.progress(at(2027, 1, 4, 0, 0)) -- Monday
near(p[2][2], 0, "Monday 00:00 = 0% of the week")
near(p[4][2], 3 / 365, "Jan 4 2027")
p = E.progress(at(2027, 1, 3, 23, 59)) -- Sunday night
eq(p[2][2] > 0.99 and p[2][2] < 1, true, "Sunday 23:59 almost the whole week")
p = E.progress(at(2028, 2, 29, 0, 0))
near(p[3][2], 28 / 29, "Feb 29 2028 starts 28/29 of February")
near(p[4][2], 59 / 366, "and 59/366 of 2028")
-- a daylight-saving day: midnight to midnight is 0..1 whatever its length
for _, d in ipairs({ { 2027, 3, 14 }, { 2027, 11, 7 }, { 2027, 3, 28 }, { 2027, 10, 31 } }) do
    local a, b = at(d[1], d[2], d[3], 0, 0), at(d[1], d[2], d[3] + 1, 0, 0)
    near(E.progress(a)[1][2], 0, "DST day starts at 0%")
    eq(E.progress(b - 60)[1][2] > 0.99, true, "DST day ends near 100% " .. d[2] .. "/" .. d[3])
    near(E.progress(math.floor((a + b) / 2))[1][2], 0.5, "DST day's middle is 50%")
end
-- every value stays within 0..1 across a year, hour by hour
local ok = true
for h = 0, 366 * 24, 7 do
    for _, b in ipairs(E.progress(at(2027, 1, 1, 0) + h * 3600)) do if b[2] < 0 or b[2] > 1 then ok = false end end
end
eq(ok, true, "all fractions in 0..1")
eq(E.dayLine(at(2026, 12, 30, 9)), "Day 364 — 1 day left this year", "Dec 30 2026")
eq(E.dayLine(at(2026, 12, 31, 9)), "Day 365 — 0 days left this year", "Dec 31 2026")
eq(E.dayLine(at(2027, 1, 1, 9)), "Day 1 — 364 days left this year", "Jan 1 2027")
eq(E.dayLine(at(2028, 12, 31, 9)), "Day 366 — 0 days left this year", "Dec 31 2028 (leap)")
eq(E.dayLine(at(2028, 2, 29, 9)), "Day 60 — 306 days left this year", "Feb 29 2028")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
