-- Kropki: every generated puzzle has exactly one answer, the stored one (counted by an independent
-- row-by-row solver), all dots match the answer, and the dot rule the app checks with is the standard one.
-- Run: luajit apps/kt_kropki.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_kropki.koplugin/engine.lua")

-- the standard rule: white = the two numbers differ by one, black = one is twice the other,
-- no dot = neither (1 and 2 may carry either colour)
local function rule(dot, a, b)
    local white, black = math.abs(a - b) == 1, a == 2 * b or b == 2 * a
    if dot == 0 then return not white and not black end
    if dot == 1 then return white end
    return black
end
-- independent count: fill cells in reading order with row/column/dot checks against cells already filled
local function count(P, limit)
    local N = P.N
    local g = {}
    for i = 1, N * N do g[i] = P.giv[i] or 0 end
    local found, sol = 0, nil
    local function ok(i, d)
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        for k = 1, N do
            local a, b = (r - 1) * N + k, (k - 1) * N + c
            if a ~= i and g[a] == d then return false end
            if b ~= i and g[b] == d then return false end
        end
        if c > 1 and g[i - 1] > 0 and not rule(P.h[r][c - 1], g[i - 1], d) then return false end
        if c < N and g[i + 1] > 0 and not rule(P.h[r][c], d, g[i + 1]) then return false end
        if r > 1 and g[i - N] > 0 and not rule(P.v[r - 1][c], g[i - N], d) then return false end
        if r < N and g[i + N] > 0 and not rule(P.v[r][c], d, g[i + N]) then return false end
        return true
    end
    for i = 1, N * N do if g[i] > 0 then local d = g[i]; g[i] = 0; if not ok(i, d) then return 0 end g[i] = d end end
    local fixed = {}
    for i = 1, N * N do fixed[i] = g[i] > 0 end
    local function rec(i)
        if found >= limit then return end
        if i > N * N then
            found = found + 1
            sol = {}
            for k = 1, N * N do sol[k] = g[k] end
            return
        end
        if fixed[i] then return rec(i + 1) end
        for d = 1, N do
            if ok(i, d) then g[i] = d; rec(i + 1); g[i] = 0 end
            if found >= limit then return end
        end
    end
    rec(1)
    return found, sol
end

local t0 = os.clock()
math.randomseed(5)
-- the app's dot rule
local same = true
for dot = 0, 2 do for a = 1, 9 do for b = 1, 9 do
    if a ~= b and E.fits(dot, a, b) ~= rule(dot, a, b) then same = false; print("fits", dot, a, b) end
end end end
check(same, "E.fits (used by the app's clash check) follows the standard white/black/no-dot rule")
for N = 5, 8 do
    local runs = N <= 6 and 200 or 100
    local good, givens = 0, 0
    for _ = 1, runs do
        local P = E.generate(N, 3)
        local ok = P ~= nil
        if ok then
            local g = P.sol
            for r = 1, N do for c = 1, N do
                local a = g[(r - 1) * N + c]
                if c < N and not rule(P.h[r][c], a, g[(r - 1) * N + c + 1]) then ok = false end
                if r < N and not rule(P.v[r][c], a, g[r * N + c]) then ok = false end
            end end
            for i = 1, N * N do
                if P.giv[i] > 0 then givens = givens + 1 end
                if P.giv[i] > 0 and P.giv[i] ~= g[i] then ok = false end
            end
            local m, s = count(P, 2)
            if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " answers") end
            for i = 1, N * N do if not s or s[i] ~= g[i] then ok = false end end
        end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles: dots fit the answer, exactly one answer, the stored one")
    print(string.format("  %dx%d: %.1f givens per puzzle", N, N, givens / runs))
end
-- the counters agree on puzzles with their givens taken away
do
    local agree = 0
    for _ = 1, 40 do
        local P = E.generate(6, 3)
        for i = 1, 36 do P.giv[i] = 0 end
        local a = E.solve(P, 2, { maxNodes = 1e7 })
        if a == count(P, 2) then agree = agree + 1 end
    end
    check(agree == 40, "app and test counters agree on 40 puzzles without givens (" .. agree .. ")")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
