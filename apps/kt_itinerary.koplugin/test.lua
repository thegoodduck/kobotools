-- Trip Itinerary: stop order. Run from the repo root: luajit apps/kt_itinerary.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_itinerary.koplugin/app.lua", { "dateKey", "timeKey", "stopBefore" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
eq(E.timeKey("9:00"), "09:00", "9:00")
eq(E.timeKey("10:30"), "10:30", "10:30")
eq(E.timeKey("9.15"), "09:15", "9.15")
eq(E.timeKey("14h30"), "14:30", "14h30 (French style)")
eq(E.timeKey("2pm"), "14:00", "2pm")
eq(E.timeKey("2:30 PM"), "14:30", "2:30 PM")
eq(E.timeKey("12am"), "00:00", "12am")
eq(E.timeKey("12pm"), "12:00", "12pm")
eq(E.timeKey("9"), "09:00", "bare hour")
eq(E.timeKey(""), "", "no time")
eq(E.timeKey(nil), "", "nil time")
eq(E.timeKey("evening") > "23:59", true, "words after times")
eq(E.dateKey("2027-1-5"), "2027-01-05", "short date")
eq(E.dateKey("2027-01-10"), "2027-01-10", "full date")
eq(E.dateKey("tomorrow") > "9999", true, "text dates last")

local function order(list)
    table.sort(list, E.stopBefore)
    local t = {} for i, x in ipairs(list) do t[i] = x.what end
    return table.concat(t, ",")
end
eq(order{ { date = "2026-12-31", time = "10:00", what = "B" }, { date = "2026-12-31", time = "9:00", what = "A" } }, "A,B",
    "9:00 before 10:00 (plain text order had 10:00 first)")
eq(order{ { date = "2027-01-01", time = "", what = "C" }, { date = "2026-12-31", time = "23:30", what = "B" }, { date = "2026-12-31", time = "", what = "A" } },
    "A,B,C", "across New Year; untimed first in its day")
eq(order{ { date = "2027-01-10", time = "", what = "B" }, { date = "2027-1-5", time = "", what = "A" } }, "A,B", "2027-1-5 before 2027-01-10")
eq(order{ { date = "someday", time = "", what = "Z" }, { date = "2028-02-29", time = "8am", what = "A" }, { date = "2028-02-29", time = "1:15 pm", what = "B" } },
    "A,B,Z", "Feb 29 2028, am/pm, bad date last")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
