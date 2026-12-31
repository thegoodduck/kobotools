-- Time Tracker: Adjust actions keep the running timer. Run from the repo root: luajit apps/kt_timelog.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_timelog.koplugin/app.lua", { "adjust" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function fresh() return { { name = "Reading", secs = 600 }, { name = "Work", secs = 3600 }, { name = "Chess", secs = 0 } } end
local T = 1000000

-- Work has been running for 10 minutes; +15 min on Reading keeps Work running
local P = fresh()
local r = E.adjust(P, { i = 2, since = T }, 1, 1, T + 600)
eq(r and r.i, 2, "Work still running after adjusting Reading")
eq(r.since, T + 600, "elapsed time banked")
eq(P[2].secs, 4200, "Work got its 10 minutes")
eq(P[1].secs, 1500, "Reading +15 min")
-- reset on the running project clears its running minutes too
P = fresh()
r = E.adjust(P, { i = 2, since = T }, 2, 3, T + 600)
eq(P[2].secs, 0, "reset clears banked time")
eq(r.i == 2 and r.since == T + 600, true, "and keeps timing from now")
-- subtract never goes below zero
P = fresh()
r = E.adjust(P, nil, 1, 2, T)
eq(P[1].secs, 0, "600 - 900 -> 0"); eq(r, nil, "nothing running")
-- delete a project before the running one: running index follows
P = fresh()
r = E.adjust(P, { i = 3, since = T }, 1, 5, T + 60)
eq(#P, 2, "deleted"); eq(r.i, 2, "Chess is now project 2 and still running"); eq(P[2].name, "Chess", "right project")
eq(P[2].secs, 60, "Chess banked its minute")
-- delete the running project: timer stops
P = fresh()
r = E.adjust(P, { i = 2, since = T }, 2, 5, T + 60)
eq(r, nil, "deleting the running project stops it"); eq(P[2].name, "Chess", "Chess moved up")
-- delete after the running one: index unchanged
P = fresh()
r = E.adjust(P, { i = 1, since = T }, 3, 5, T + 60)
eq(r.i, 1, "index unchanged"); eq(P[1].secs, 660, "banked")
-- a clock that went backwards banks nothing negative
P = fresh()
r = E.adjust(P, { i = 1, since = T }, 2, 1, T - 500)
eq(P[1].secs, 600, "no negative time")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
