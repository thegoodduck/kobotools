-- Sleep Log: hours slept across midnight. Run from the repo root: luajit apps/kt_sleeplog.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_sleeplog.koplugin/app.lua", { "clockMin", "hours", "average" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
eq(E.clockMin("23:00"), 1380, "23:00"); eq(E.clockMin("07:30"), 450, "07:30"); eq(E.clockMin("7:30"), 450, "7:30")
eq(E.clockMin("23h30"), 1410, "23h30 (was unread: 0 h)"); eq(E.clockMin("23.30"), 1410, "23.30")
eq(E.clockMin("11pm"), 1380, "11pm"); eq(E.clockMin("12:15 am"), 15, "12:15 am"); eq(E.clockMin("6 AM"), 360, "6 AM")
eq(E.clockMin("0:00"), 0, "midnight"); eq(E.clockMin("24:00"), 0, "24:00 is midnight")
eq(E.clockMin("25:00"), nil, "25:00"); eq(E.clockMin("7:75"), nil, "7:75"); eq(E.clockMin(""), nil, "empty"); eq(E.clockMin("late"), nil, "word")
eq(E.hours{ bed = "23:00", wake = "07:00" }, 8, "23:00 -> 07:00 is 8 h")
eq(E.hours{ bed = "23h30", wake = "6h45" }, 7.25, "French times")
eq(E.hours{ bed = "01:00", wake = "09:30" }, 8.5, "after midnight")
eq(E.hours{ bed = "13:00", wake = "14:30" }, 1.5, "nap")
eq(E.hours{ bed = "22:00", wake = "22:00" }, 0, "same time")
eq(E.hours{ bed = "22:00" }, 0, "no wake time")
local recs = { { bed = "23:00", wake = "07:00" }, { bed = "x", wake = "y" }, { bed = "0:30", wake = "6:30" }, { bed = "22:00", wake = "6:00" } }
local a, c = E.average(recs, 7)
eq(c, 3, "unreadable night skipped"); eq(a, (8 + 6 + 8) / 3, "average of readable nights")
a, c = E.average(recs, 2)
eq(c, 2, "newest 2"); eq(a, 7, "(8 + 6) / 2")
eq(E.average({}, 7), nil, "no nights: no average (no divide by zero)")
-- with a date, the night the clocks change: checked in Montreal's zone in a child process
eq(E.hours{ date = "2026-12-30", bed = "23:00", wake = "07:00" }, 8, "ordinary dated night")
eq(E.hours{ date = "2028-03-01", bed = "23:00", wake = "07:00" }, 8, "night after Feb 29 2028")
eq(E.hours{ date = "2027-01-01", bed = "23:30", wake = "07:30" }, 8, "New Year's night")
if arg and arg[1] == "--dst" then
    print(E.hours{ date = "2027-03-14", bed = "23:00", wake = "07:00" }, E.hours{ date = "2027-11-07", bed = "23:00", wake = "07:00" },
        E.hours{ date = "2027-03-15", bed = "23:00", wake = "07:00" })
    os.exit(0)
end
local p = io.popen("TZ=America/Toronto luajit apps/kt_sleeplog.koplugin/test.lua --dst 2>&1")
local out = p and p:read("*a") or ""
if p then p:close() end
local fwd, back, after = out:match("(%S+)%s+(%S+)%s+(%S+)")
if fwd then
    eq(tonumber(fwd), 7, "clocks go forward (Mar 14 2027): 23:00 -> 07:00 is 7 h")
    eq(tonumber(back), 9, "clocks go back (Nov 7 2027): 9 h")
    eq(tonumber(after), 8, "the next night is 8 h again")
else
    print("note: no America/Toronto zone here, DST nights not checked")
end
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
