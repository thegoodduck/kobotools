-- Subscriptions: billing periods and monthly cost. Run from the repo root: luajit apps/kt_subs.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_subs.koplugin/app.lua", { "period", "monthly", "nextRenewal" })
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
-- renewal dates roll forward to the next one on or after today (today: 2026-12-30)
local T = "2026-12-30"
local R = E.nextRenewal
eq(R("2026-03-15", "month", T), "2027-01-15", "monthly from March shows January (was March)")
eq(R("2026-03-31", "month", T), "2026-12-31", "monthly on the 31st: Dec 31")
eq(R("2026-12-30", "month", T), "2026-12-30", "renews today")
eq(R("2027-02-10", "month", T), "2027-02-10", "a future date stays")
eq(R("2026-01-31", "monthly", "2027-02-01"), "2027-02-28", "31st -> last day of February")
eq(R("2026-01-31", "monthly", "2027-03-01"), "2027-03-31", "back to the 31st in March")
eq(R("2026-01-31", "monthly", "2027-04-05"), "2027-04-30", "31st -> April 30")
eq(R("2026-01-30", "month", "2028-02-01"), "2028-02-29", "30th -> Feb 29 in a leap year")
eq(R("2026-12-29", "month", T), "2027-01-29", "yesterday's monthly -> next month, over the year end")
eq(R("2026-11-30", "month", T), "2026-12-30", "Nov 30 monthly -> Dec 30 (today)")
eq(R("2026-09-15", "quarter", T), "2027-03-15", "quarterly: Sep 15 -> Dec 15 (past) -> Mar 15")
eq(R("2026-10-31", "quarterly", T), "2027-01-31", "quarterly from Oct 31")
eq(R("2025-11-30", "quarter", "2026-02-27"), "2026-02-28", "quarterly 30th -> Feb 28")
eq(R("2026-06-30", "semi-annual", T), "2026-12-30", "half-yearly lands today")
eq(R("2026-06-29", "6 months", T), "2027-06-29", "half-yearly just past")
eq(R("2025-04-01", "year", T), "2027-04-01", "yearly")
eq(R("2024-02-29", "yearly", T), "2027-02-28", "Feb 29 yearly -> Feb 28 2027")
eq(R("2024-02-29", "yearly", "2027-03-01"), "2028-02-29", "... and Feb 29 again in 2028")
eq(R("2024-02-29", "annual", "2028-02-29"), "2028-02-29", "on Feb 29 2028 itself")
eq(R("2026-12-31", "year", T), "2026-12-31", "tomorrow, yearly")
eq(R("2025-12-30", "year", T), "2026-12-30", "yearly lands today")
eq(R("2025-12-29", "year", T), "2027-12-29", "yearly just past -> next year")
eq(R("2026-12-02", "week", T), "2026-12-30", "weekly from Wed Dec 2 -> Wed Dec 30 (today)")
eq(R("2026-12-03", "weekly", T), "2026-12-31", "weekly from Thu Dec 3 -> Thu Dec 31")
eq(R("2026-12-24", "week", T), "2026-12-31", "weekly")
eq(R("2026-12-27", "week", T), "2027-01-03", "weekly over the year end")
eq(R("2028-02-22", "week", "2028-02-28"), "2028-02-29", "weekly onto Feb 29 2028")
eq(R("2026-05-05", "daily", T), T, "daily renews today")
eq(R("", "month", T), nil, "no date")
eq(R("soon", "month", T), nil, "not a date")
eq(R("2026-02-30", "month", T), nil, "Feb 30 is not a date")
eq(R("2026-13-01", "month", T), nil, "month 13")
eq(R(" 2026-3-5 ", "month", T), "2027-01-05", "one-digit month and day")
-- every monthly start from 2024 on rolls to Dec 30 2026 .. Jan 29 2027, keeping its day (both months have 31)
for z = 0, 3 * 366 do
    local t = os.date("!*t", os.time{ year = 2024, month = 1, day = 1 + z, hour = 12 })
    local s = string.format("%04d-%02d-%02d", t.year, t.month, t.day)
    if s < T then
        local nx = R(s, "month", T)
        n = n + 1
        if not nx or nx < T or nx > "2027-01-29" or tonumber(nx:sub(9)) ~= t.day then
            bad = bad + 1; print("FAIL monthly roll " .. s .. " -> " .. tostring(nx))
        end
    end
end
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
