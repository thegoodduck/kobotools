-- Daily Log: on-this-day memories. Run from the repo root: luajit apps/kt_dailylog.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_dailylog.koplugin/app.lua", { "memories", "isLeap" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function mem(log, today) return table.concat(E.memories(log, today), ",") end
local log = { ["2024-02-29"] = "leap day", ["2023-02-28"] = "a", ["2020-02-29"] = "old leap", ["2025-02-28"] = "b",
    ["2024-02-28"] = "c", ["2024-03-01"] = "d", ["2026-12-30"] = "today", ["2019-12-30"] = "e", ["2025-12-30"] = "f" }
eq(E.isLeap(2024), true, "2024 leap"); eq(E.isLeap(2026), false, "2026"); eq(E.isLeap(1900), false, "1900"); eq(E.isLeap(2000), true, "2000")
eq(mem(log, "2026-12-30"), "2025-12-30,2019-12-30", "same day, newest first, not today itself")
eq(mem(log, "2027-02-28"), "2025-02-28,2024-02-29,2024-02-28,2023-02-28,2020-02-29", "Feb 28 2027 shows the Feb 29 entries too")
eq(mem(log, "2026-02-28"), "2025-02-28,2024-02-29,2024-02-28,2023-02-28,2020-02-29", "Feb 28 2026 (non-leap)")
eq(mem(log, "2028-02-28"), "2025-02-28,2024-02-28,2023-02-28", "in a leap year Feb 28 is only Feb 28 ...")
eq(mem(log, "2028-02-29"), "2024-02-29,2020-02-29", "... and Feb 29 has its own")
eq(mem(log, "2100-02-28"), "2025-02-28,2024-02-29,2024-02-28,2023-02-28,2020-02-29", "2100 is not a leap year")
eq(mem(log, "2027-03-01"), "2024-03-01", "Mar 1 does not take Feb 29")
eq(mem(log, "2024-02-29"), "2020-02-29", "on Feb 29 itself, not itself")
eq(mem({}, "2027-02-28"), "", "empty log")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
