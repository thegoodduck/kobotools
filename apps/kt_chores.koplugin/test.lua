-- Chore Rota: week counting across New Year. Run from the repo root: luajit apps/kt_chores.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_chores.koplugin/app.lua", { "civil", "weekIndex", "isoWeek", "weekLabel", "assignee" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end

-- today, Wednesday 2026-12-30, is in ISO week 53 of 2026 (2026 has 53 ISO weeks)
eq(E.weekIndex(2026, 12, 30), 53, "today's index")
eq(E.weekLabel(53), "2026-W53", "today's label")
eq(E.weekIndex(2027, 1, 3), 53, "Sunday Jan 3 2027 still in 2026-W53")
eq(E.weekIndex(2027, 1, 4), 54, "Monday Jan 4 2027 starts the next week")
eq(E.weekLabel(54), "2027-W01", "next week is 2027-W01")
eq(E.weekLabel(1), "2026-W01", "index 1")
eq(E.weekLabel(0), "2025-W52", "index 0 (previous week)")
eq(E.weekIndex(2025, 12, 29), 1, "base Monday")
eq(E.weekIndex(2025, 12, 28), 0, "Sunday before base")
eq(E.weekLabel(E.weekIndex(2028, 2, 29)), "2028-W09", "Feb 29 2028")
eq(E.weekLabel(E.weekIndex(2020, 12, 31)), "2020-W53", "2020 had 53 weeks")
eq(E.weekLabel(E.weekIndex(2021, 1, 1)), "2020-W53", "Jan 1 2021 is in 2020-W53")

-- index -> label agrees with the C library's %G-W%V for every day 2019..2032, and the index
-- goes up by exactly one each Monday
local d0, d1 = E.civil(2019, 1, 1), E.civil(2032, 12, 31)
local okDays, prev = 0, nil
for d = d0, d1 do
    local t = os.date("!*t", d * 86400)
    local idx = E.weekIndex(t.year, t.month, t.day)
    local want = os.date("!%G-W%V", d * 86400)
    if E.weekLabel(idx) ~= want then eq(E.weekLabel(idx), want, "label " .. os.date("!%F", d * 86400)) break end
    if prev and idx ~= prev + ((t.wday == 2) and 1 or 0) then eq(idx, prev, "step " .. os.date("!%F", d * 86400)) break end
    prev = idx; okDays = okDays + 1
end
eq(okDays, d1 - d0 + 1, "all days 2019..2032 match %G-W%V")

-- all through 2026 the rota is the same as the old ISO-week formula
local same = true
for w = 1, 53 do for i = 1, 6 do for np = 1, 5 do
    if E.assignee(i, w, np) ~= ((i + w - 2) % np) + 1 then same = false end
end end end
eq(same, true, "2026 assignments unchanged")
-- across New Year everyone gets a different chore than the week before (the old formula
-- went 53 -> 1 and repeated last week's rota for 2, 4, 13 ... people)
for np = 2, 6 do
    for i = 1, 6 do
        local a, b = E.assignee(i, 53, np), E.assignee(i, 54, np)
        eq(a ~= b, true, np .. " people, chore " .. i .. ": W53 -> 2027-W01 rotates")
        eq(b, (a % np) + 1, np .. " people, chore " .. i .. ": next person")
    end
end
eq(((1 + 53 - 2) % 2) + 1 == ((1 + 1 - 2) % 2) + 1, true, "the old formula did repeat for 2 people")
eq(E.assignee(1, 54, 0), 1, "no people: no crash")

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
