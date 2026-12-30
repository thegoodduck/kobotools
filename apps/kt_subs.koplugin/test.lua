-- Subscriptions: billing periods and monthly cost. Run from the repo root: luajit apps/kt_subs.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_subs.koplugin/app.lua", { "period", "monthly" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function c(x) return string.format("%.2f", x) end
for _, w in ipairs({ "year", "Year", "YEAR", " yearly", "annual", "Annually", "an", "année", "12 months", "yr" }) do eq(E.period(w), "year", w) end
for _, w in ipairs({ "week", "Weekly", "wk", "semaine", "7 days" }) do eq(E.period(w), "week", w) end
for _, w in ipairs({ "month", "Month", "monthly", "mo", "mois", "", nil }) do eq(E.period(w), "month", tostring(w)) end
for _, w in ipairs({ "quarter", "Quarterly", "trimestre", "3 months" }) do eq(E.period(w), "quarter", w) end
for _, w in ipairs({ "semi-annual", "Half-yearly", "6 months" }) do eq(E.period(w), "half", w) end
eq(c(E.monthly{ cost = 60, per = "semiannually" }), "10.00", "semi-annual")
for _, w in ipairs({ "day", "daily", "jour" }) do eq(E.period(w), "day", w) end
eq(c(E.monthly{ cost = 119.88, per = "Year" }), "9.99", "119.88 per Year = 9.99/mo (was 119.88/mo)")
eq(c(E.monthly{ cost = 9.99, per = "month" }), "9.99", "monthly")
eq(c(E.monthly{ cost = 2.5, per = "Weekly" } * 12), "130.00", "2.50 a week = 130.00 a year")
eq(c(E.monthly{ cost = 30, per = "quarterly" }), "10.00", "quarterly")
eq(c(E.monthly{ cost = 1, per = "daily" } * 12), "365.00", "1 a day = 365 a year")
eq(c(E.monthly{ cost = nil, per = "year" }), "0.00", "no cost")
-- many small prices keep their cents in the total
local s = 0
for _ = 1, 100 do s = s + E.monthly{ cost = 0.1, per = "month" } end
eq(c(s), "10.00", "100 x 0.10")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
