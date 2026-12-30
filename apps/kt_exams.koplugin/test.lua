-- Exam Countdown: countdown text and topics per day. Run from the repo root: luajit apps/kt_exams.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_exams.koplugin/app.lua", { "countdown", "perDay" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function num(s) local y, m, d = s:match("(%d+)-(%d+)-(%d+)"); return math.floor(os.time{ year = y, month = m, day = d, hour = 12 } / 86400) end
local today = num("2026-12-30")
eq(E.countdown(num("2027-01-09") - today), "10 days", "across New Year")
eq(E.countdown(num("2026-12-31") - today), "tomorrow", "tomorrow")
eq(E.countdown(0), "TODAY", "today"); eq(E.countdown(-2), "done", "past")
eq(E.countdown(nil), "date?", "unreadable date (was TODAY)")
eq(E.countdown(num("2028-03-01") - num("2028-02-28")), "2 days", "Feb 29 2028")
eq(E.perDay(10, 4), 2.5, "10 topics in 4 days"); eq(E.perDay(10, 3), 3.3, "rounded to 0.1")
eq(E.perDay(7, 0), 7, "exam today: all of it"); eq(E.perDay(-3, 5), 0, "over-revised")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
