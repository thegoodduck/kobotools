-- Gratitude Journal: streaks. Run from the repo root: luajit apps/kt_gratitude.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_gratitude.koplugin/app.lua", { "streak" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
-- day numbers in plain UTC so the test does not depend on the machine's time zone
local function ymd(d) return os.date("!%Y-%m-%d", d * 86400) end
local function num(s) local y, m, d = s:match("(%d+)-(%d+)-(%d+)"); return math.floor(os.time{ year = y, month = m, day = d, hour = 12 } / 86400) end
local function set(t) local h = {} for _, k in ipairs(t) do h[k] = true end return h end
local today = num("2026-12-30")
eq(ymd(today), "2026-12-30", "test clock")
eq(E.streak(set{}, today, ymd), 0, "no entries")
eq(E.streak(set{ "2026-12-28", "2026-12-29" }, today, ymd), 2, "today not written yet: yesterday's streak still counts")
eq(E.streak(set{ "2026-12-28", "2026-12-29", "2026-12-30" }, today, ymd), 3, "today written")
eq(E.streak(set{ "2026-12-27", "2026-12-28" }, today, ymd), 0, "missed yesterday: streak over")
eq(E.streak(set{ "2026-12-30" }, today, ymd), 1, "only today")
eq(E.streak(set{ "2026-12-31", "2027-01-01" }, num("2027-01-01"), ymd), 2, "across New Year")
eq(E.streak(set{ "2026-12-30", "2026-12-31" }, num("2027-01-01"), ymd), 2, "New Year's Day not written yet")
eq(E.streak(set{ "2028-02-28", "2028-02-29", "2028-03-01" }, num("2028-03-01"), ymd), 3, "through Feb 29 2028")
eq(E.streak(set{ "2027-02-28", "2027-03-01" }, num("2027-03-01"), ymd), 2, "no Feb 29 in 2027")
eq(E.streak(set{ "2027-03-13", "2027-03-14", "2027-03-15" }, num("2027-03-15"), ymd), 3, "across DST start")
eq(E.streak(set{ "2027-11-06", "2027-11-07", "2027-11-08" }, num("2027-11-08"), ymd), 3, "across DST end")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
