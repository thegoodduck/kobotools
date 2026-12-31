-- Calculator: parser answers and display format. Run from the repo root: luajit apps/kt_calc.koplugin/test.lua
local P = dofile("apps/kt_calc.koplugin/exprparser.lua")
local n, bad = 0, 0
local function eq(a, b, what) n = n + 1; if a ~= b then bad = bad + 1; print("FAIL " .. what .. ": got " .. tostring(a) .. ", want " .. tostring(b)) end end
local function show(s, deg, ans)
    local v, e = P.eval(s, { deg = deg ~= false, ans = ans or 0 })
    return v and P.format(v) or ("Error: " .. tostring(e))
end
local X, D, M, R, PI = "\u{d7}", "\u{f7}", "\u{2212}", "\u{221a}", "\u{3c0}"
local cases = {
    -- precedence and associativity
    { "2+3*4", "14" }, { "(2+3)*4", "20" }, { "10-4-3", "3" }, { "100/10/5", "2" }, { "2^3^2", "512" },
    { "-2^2", "-4" }, { "(-2)^2", "4" }, { "2^-3", "0.125" }, { "3--2", "5" }, { "-(-3)", "3" },
    { "6/2(1+2)", "9" }, { "2(3)(4)", "24" }, { "2" .. PI, "6.28318530718" }, { "7" .. M .. "2" .. X .. "3", "1" },
    { "8" .. D .. "2" .. D .. "2", "2" }, { "1+2" .. X .. "3^2", "19" },
    -- float noise must not show
    { "0.1+0.2", "0.3" }, { "0.1*3", "0.3" }, { "1.1*1.1", "1.21" }, { "1/3*3", "1" }, { "0.7+0.1", "0.8" },
    { "1-0.9", "0.1" }, { "4.35*100", "435" }, { "1.15*3", "3.45" }, { "10/3", "3.33333333333" }, { "2/3", "0.666666666667" },
    -- division by zero and domain errors
    { "1/0", "Error: Divide by zero" }, { "7" .. D .. "0", "Error: Divide by zero" }, { "1/(2-2)", "Error: Divide by zero" },
    { "0/5", "0" }, { "ln(0)", "Error: Domain error" }, { "sqrt(-1)", "Error: Domain error" }, { "(-8)^(1/3)", "Error: Domain error" },
    { "asin(2)", "Error: Domain error" }, { "tan(90)", "Error: Undefined" },
    -- very large and very small numbers
    { "1e308*10", "Error: Overflow" }, { "2^1024", "Error: Overflow" }, { "123456789*1000000", "123456789000000" },
    { "123456789012345678", "1.23456789012e17" }, { "1e15", "1e15" }, { "1e-7", "1e-7" }, { "-1e-7*3", "-3e-7" },
    { "2^53+1", "9.00719925474e15" }, { "0*-1", "0" }, { "-0", "0" },
    -- percent, functions, constants (degrees)
    { "5%", "0.05" }, { "200*15%", "30" }, { "sin(30)", "0.5" }, { "sin(180)", "0" }, { "cos(90)", "0" }, { "tan(45)", "1" },
    { "log(1000)", "3" }, { "ln(e)", "1" }, { R .. "(16)", "4" }, { R .. "16", "4" }, { "4" .. R .. "9", "12" }, { R .. "2^2", "2" },
    { "abs(-3)", "3" }, { "exp(0)", "1" }, { "e", "2.71828182846" },
    -- keys pressed side by side: names run together (these said "Unknown: ..." before)
    { R .. PI, "1.77245385091" }, { R .. "(" .. PI, "1.77245385091" }, { PI .. R .. "4", "6.28318530718" }, { PI .. "e", "8.53973422267" },
    { "e" .. PI, "8.53973422267" }, { PI .. PI, "9.86960440109" }, { "ee", "7.38905609893" }, { PI .. "sin(90)", "3.14159265359" },
    { "esin(30)", "1.35914091423" }, { "2" .. PI .. "e", "17.0794684453" }, { "lne", "1" }, { "pie", "8.53973422267" },
    { "foo", "Error: Unknown: foo" }, { "sinx", "Error: Unknown: sinx" },
    -- incomplete input, auto-closed brackets
    { "5-", "Error: Incomplete" }, { "(2+3", "5" }, { "sin(30", "0.5" }, { "2)", "Error: Unexpected )" }, { "1.2.3", "Error: Bad number" },
    { "", "Error: Empty" }, { ".", "Error: Bad number" }, { "2e3", "2000" },
}
for _, c in ipairs(cases) do eq(show(c[1]), c[2], c[1]) end
eq(show("sin(" .. PI .. "/2)", false), "1", "radians")
eq(show("ans*2", true, 21), "42", "ans")
-- results fed back in (history reuse, operator after =) parse to the same value
for _, v in ipairs({ 1 / 3, 2 / 3, 1e-7, -3e-7, 1.23456789012e17, 9.00719925474e15, 435, -12.5 }) do
    local s = P.format(v)
    local back = P.eval(s)
    eq(back and P.format(back), s, "reparse " .. s)
end
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
