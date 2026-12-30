-- Expenses: money format, typed amounts, dates, sums. Run from the repo root: luajit apps/kt_expenses.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_expenses.koplugin/app.lua", { "moneyFmt", "parseAmount", "validDate", "sumCents" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end

eq(E.moneyFmt(0, "$"), "$0.00", "zero")
eq(E.moneyFmt(12.5, "$"), "$12.50", "cents")
eq(E.moneyFmt(1234567.891, "$"), "$1,234,567.89", "thousands")
eq(E.moneyFmt(999.999, "$"), "$1,000.00", "rounds up across a thousand")
eq(E.moneyFmt(100, "$"), "$100.00", "no stray comma")
eq(E.moneyFmt(1e9, "\u{20AC}"), "\u{20AC}1,000,000,000.00", "a billion euros")
eq(E.moneyFmt(-42.1, "$"), "-$42.10", "negative")
eq(E.moneyFmt(-0.001, "$"), "$0.00", "no '-$0.00'")
eq(E.moneyFmt(7, "kr"), "kr 7.00", "letters get a space")
eq(E.moneyFmt(0.1 + 0.2, "$"), "$0.30", "0.1+0.2")

eq(E.parseAmount("12.50"), 12.5, "plain"); eq(E.parseAmount("12,50"), 12.5, "comma decimal")
eq(E.parseAmount(" 3 "), 3, "spaces"); eq(E.parseAmount("1 000"), 1000, "space thousands")
eq(E.parseAmount("1.005"), 1.01, "half cent rounds up"); eq(E.parseAmount("2.675"), 2.68, "2.675")
eq(E.parseAmount("19.999"), 20, "19.999")
eq(E.parseAmount("0.004"), nil, "rounds to zero: refused (was stored as 0.00)")
eq(E.parseAmount("0.005"), 0.01, "half a cent -> 1 cent")
eq(E.parseAmount("0"), nil, "zero"); eq(E.parseAmount("-5"), nil, "negative"); eq(E.parseAmount("abc"), nil, "text")
eq(E.parseAmount(""), nil, "empty"); eq(E.parseAmount("2e9"), nil, "too big"); eq(E.parseAmount("1e999"), nil, "inf")
eq(E.parseAmount("1,234.56"), nil, "mixed separators refused, not misread")

eq(E.validDate("2026-12-30"), true, "today"); eq(E.validDate("2028-02-29"), true, "leap day 2028")
eq(E.validDate("2027-02-29"), false, "no Feb 29 2027"); eq(E.validDate("2100-02-29"), false, "no Feb 29 2100")
eq(E.validDate("2000-02-29"), true, "Feb 29 2000"); eq(E.validDate("2027-04-31"), false, "April 31")
eq(E.validDate("2027-12-31"), true, "Dec 31"); eq(E.validDate("2027-13-01"), false, "month 13")
eq(E.validDate("2027-00-10"), false, "month 0"); eq(E.validDate("2027-01-00"), false, "day 0")
eq(E.validDate("2027-1-5"), false, "needs two digits"); eq(E.validDate(nil), false, "nil")

local function id(x) return x end
local tenths = {} for i = 1, 1000 do tenths[i] = 0.1 end
eq(E.sumCents(tenths, id), 100, "1000 x 0.10 is exactly 100")
eq(E.moneyFmt(E.sumCents({ 19.99, 5.01, 0.1, 0.2 }, id), "$"), "$25.30", "small sum")
local many = {} for i = 1, 5000 do many[i] = 12.34 end
eq(E.moneyFmt(E.sumCents(many, id), "$"), "$61,700.00", "5000 x 12.34")
eq(E.sumCents({}, id), 0, "empty sum")
eq(E.sumCents({ { a = 1.25 }, { a = 2.5 } }, function(x) return x.a end), 3.75, "getter")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
