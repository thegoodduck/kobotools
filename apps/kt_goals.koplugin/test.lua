-- Goals: deadline text. Run from the repo root: luajit apps/kt_goals.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_goals.koplugin/app.lua", { "dueText" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function num(s) local y, m, d = s:match("(%d+)-(%d+)-(%d+)"); return math.floor(os.time{ year = y, month = m, day = d, hour = 12 } / 86400) end
local today = num("2026-12-30")
eq(E.dueText(num("2026-12-31"), today), "1 day left", "tomorrow")
eq(E.dueText(num("2027-01-01"), today), "2 days left", "across New Year")
eq(E.dueText(num("2026-12-30"), today), "due today", "today")
eq(E.dueText(num("2026-12-29"), today), "1 day overdue", "yesterday (was \"-1 days left\")")
eq(E.dueText(num("2026-12-01"), today), "29 days overdue", "past")
eq(E.dueText(num("2028-02-29"), num("2028-02-28")), "1 day left", "Feb 29 2028")
eq(E.dueText(num("2027-03-15"), num("2027-03-13")), "2 days left", "across DST start")
eq(E.dueText(num("2027-11-08"), num("2027-11-06")), "2 days left", "across DST end")
eq(E.dueText(nil, today), nil, "no deadline")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
