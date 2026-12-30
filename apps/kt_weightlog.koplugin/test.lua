-- Weight Log: units, BMI and height parsing. Run from the repo root: luajit apps/kt_weightlog.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_weightlog.koplugin/app.lua", { "toUnit", "fromUnit", "bmi", "bmiClass", "parseHeight", "fmtHeight" })
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function f1(x) return x and string.format("%.1f", x) end
-- kg <-> lb display
eq(E.toUnit(70, "kg"), 70, "kg shows as kg")
eq(f1(E.toUnit(70, "lb")), "154.3", "70 kg = 154.3 lb")
eq(f1(E.toUnit(100, "lb")), "220.5", "100 kg = 220.5 lb")
eq(f1(E.toUnit(45.36, "lb")), "100.0", "45.36 kg = 100.0 lb")
eq(f1(E.fromUnit(154.3, "lb")), "70.0", "154.3 lb typed = 70.0 kg")
eq(f1(E.fromUnit(200, "lb")), "90.7", "200 lb = 90.7 kg")
eq(E.fromUnit(80, "kg"), 80, "kg typed stays kg")
eq(E.toUnit(nil, "lb"), nil, "no weight")
-- round trip of the shown lb value keeps the kg within 0.05 lb
for kg = 40, 160, 0.7 do
    local lb = E.toUnit(kg, "lb")
    n = n + 1
    if math.abs(E.fromUnit(lb, "lb") - kg) > 0.05 / 2.2046 + 1e-9 then bad = bad + 1; print("FAIL round trip " .. kg) end
end
-- BMI = kg / m^2
eq(f1(E.bmi(70, 175)), "22.9", "70 kg, 175 cm")
eq(f1(E.bmi(90, 180)), "27.8", "90 kg, 180 cm")
eq(f1(E.bmi(50, 170)), "17.3", "50 kg, 170 cm")
eq(f1(E.bmi(E.fromUnit(180, "lb"), E.parseHeight("5'10", "lb"))), "25.8", "180 lb at 5'10 (the US formula 703*lb/in^2 gives 25.8)")
eq(E.bmi(70, nil), nil, "no height, no BMI")
eq(E.bmi(0, 175), nil, "no weight, no BMI")
eq(E.bmiClass(17.3), "underweight", "<18.5")
eq(E.bmiClass(18.5), "healthy", "18.5")
eq(E.bmiClass(24.99), "healthy", "24.99")
eq(E.bmiClass(25), "overweight", "25")
eq(E.bmiClass(30), "obese", "30")
eq(E.bmiClass(nil), nil, "none")
-- heights
eq(E.parseHeight("175", "kg"), 175, "175 cm")
eq(E.parseHeight(" 1,75 ", "kg"), 175, "1,75 m")
eq(E.parseHeight("1.8m", "kg"), 180, "1.8m")
eq(f1(E.parseHeight("69", "lb")), "175.3", "69 inches")
eq(f1(E.parseHeight("5'9", "lb")), "175.3", "5'9")
eq(f1(E.parseHeight("5' 9\"", "lb")), "175.3", "5' 9\"")
eq(f1(E.parseHeight("5 ft 9 in", "lb")), "175.3", "5 ft 9 in")
eq(f1(E.parseHeight("6'", "lb")), "182.9", "6'")
eq(E.parseHeight("180 cm", "lb"), 180, "cm typed in lb mode")
eq(f1(E.parseHeight("70 in", "kg")), "177.8", "inches typed in kg mode")
eq(E.parseHeight("", "kg"), false, "empty clears")
eq(E.parseHeight("tall", "kg"), nil, "text")
eq(E.parseHeight("17500", "kg"), nil, "too tall")
eq(E.parseHeight("5'x", "lb"), nil, "5'x")
eq(E.fmtHeight(175.3, "lb"), "5'9\"", "shown in feet and inches")
eq(E.fmtHeight(182.88, "lb"), "6'0\"", "6 feet")
eq(E.fmtHeight(175.4, "kg"), "175 cm", "shown in cm")
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
