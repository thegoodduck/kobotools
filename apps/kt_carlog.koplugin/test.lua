-- Car Log: fuel consumption. Run from the repo root: luajit apps/kt_carlog.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_carlog.koplugin/app.lua", { "consumption" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function f(x, d) return x and string.format("%." .. d .. "f", x) end
-- newest first, as the app sorts them
local recs = { { odo = 11000, litres = 30, cost = 51 }, { odo = 10500, litres = 35, cost = 59.5 }, { odo = 10000, litres = 40, cost = 70 } }
local lp, cpk, km = E.consumption(recs)
eq(km, 1000, "1000 km"); eq(f(lp, 1), "6.5", "65 L over 1000 km = 6.5 L/100km (the first tank is not counted)")
eq(f(cpk, 4), "0.1105", "110.50 over 1000 km")
-- 6.5 L/100km is 36.2 mpg (US): 235.215 / 6.5
eq(f(235.215 / lp, 1), "36.2", "sanity: mpg conversion of the result")
table.insert(recs, { odo = 0, litres = 40, cost = 70 })
lp, cpk, km = E.consumption(recs)
eq(km, 1000, "a fill-up left at odometer 0 is skipped (was 11000 km)"); eq(f(lp, 1), "6.5", "same consumption")
eq(E.consumption({ recs[1] }), nil, "one fill-up: nothing yet")
eq(E.consumption({ { odo = 500, litres = 10, cost = 1 }, { odo = 500, litres = 10, cost = 1 } }), nil, "no distance")
eq(E.consumption({}), nil, "empty")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
