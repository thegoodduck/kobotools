-- Reading Plan: pages per day. Run from the repo root: luajit apps/kt_readplan.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_readplan.koplugin/app.lua", { "plan" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function ymd(d) return os.date("!%Y-%m-%d", d * 86400) end
local function num(s) local y, m, d = s:match("(%d+)-(%d+)-(%d+)"); return math.floor(os.time{ year = y, month = m, day = d, hour = 12 } / 86400) end
local function get(out, label) for _, r in ipairs(out) do if r[1] == label then return r[2] end end end
local today = num("2026-12-30")
local v = { total = 320, cur = 20, speed = 40 }
local o = E.plan(v, num("2027-01-09"), today, ymd)
eq(get(o, "Pages left"), 300, "left"); eq(get(o, "Days left"), 10, "10 days across New Year")
eq(get(o, "Pages per day"), 30, "30 a day"); eq(get(o, "Minutes per day"), 45, "45 min at 40 p/h")
eq(get(o, "Progress"), "6.3%", "progress"); eq(get(o, "Total reading time left"), "7.5 h", "time left")
eq(get(o, "At 10 pages/day finish"), "2027-01-29", "at 10/day: 30 days from Dec 30")
eq(get(o, "At 50 pages/day finish"), "2027-01-05", "at 50/day: 6 days")
o = E.plan(v, today, today, ymd)
eq(get(o, "Deadline"), "today", "deadline today"); eq(get(o, "Pages today"), 300, "all pages today (was no answer)")
eq(get(o, "Minutes today"), 450, "minutes today")
o = E.plan(v, num("2026-12-27"), today, ymd)
eq(get(o, "Deadline"), "passed 3 days ago", "passed")
o = E.plan(v, nil, today, ymd)
eq(get(o, "Deadline"), "type a date as YYYY-MM-DD", "bad date")
o = E.plan({ total = 300, cur = 300, speed = 40 }, num("2027-01-09"), today, ymd)
eq(get(o, "Finished"), "well done!", "finished"); eq(get(o, "Progress"), "100%", "100%")
o = E.plan({ total = 300, cur = 450, speed = 40 }, num("2027-01-09"), today, ymd)
eq(get(o, "Progress"), "100%", "capped at 100% (was 150%)"); eq(get(o, "Pages left"), 0, "none left")
o = E.plan({ total = 290, cur = 0, speed = 0 }, num("2028-03-01"), num("2028-02-28"), ymd)
eq(get(o, "Days left"), 2, "Feb 29 2028 counted"); eq(get(o, "Pages per day"), 145, "145")
o = E.plan({ total = 100, cur = 0, speed = 30 }, num("2027-03-15"), num("2027-03-13"), ymd)
eq(get(o, "Days left"), 2, "across DST")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
