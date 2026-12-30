-- Money Jars: amounts to the cent. Run from the repo root: luajit apps/kt_moneyjars.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_moneyjars.koplugin/app.lua", { "amount", "addMoney", "money", "percent" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
eq(E.amount("12.50"), 12.5, "dot")
eq(E.amount("12,50"), 12.5, "decimal comma")
eq(E.amount(" 1 000 "), 1000, "spaces")
eq(E.amount("-20"), -20, "take out")
eq(E.amount("abc"), nil, "not a number")
eq(E.amount(""), nil, "empty")
local h = 0
for _ = 1, 3 do h = E.addMoney(h, 0.1) end
eq(h, 0.3, "0.10 three times is exactly 0.30")
eq(E.money(h), "0.30", "shown with cents")
h = 0
for _ = 1, 1000 do h = E.addMoney(h, 0.07) end
eq(E.money(h), "70", "1000 x 0.07 = 70")
eq(E.addMoney(250, -300), 0, "never below 0")
eq(E.addMoney(250, nil), 250, "bad input adds nothing")
eq(E.addMoney(199.6, 0.4), 200, "to the goal")
eq(E.money(250), "250", "whole")
eq(E.money(199.6), "199.60", "199.60 no longer shows as 200")
eq(E.money(12.345), "12.35", "rounded to the cent") -- 1234.5 rounds up
eq(E.percent(199.6, 200), 99, "99%, not 100%, until the goal is reached")
eq(E.percent(200, 200), 100, "goal reached")
eq(E.percent(500, 200), 100, "capped")
eq(E.percent(70, 0), 0, "zero goal")
eq(E.percent(0.3, 1), 30, "0.30 of 1 is 30%")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
