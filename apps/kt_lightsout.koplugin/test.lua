-- Lights Out rules: presses toggle the plus shape (clipped at edges), the solver finds a
-- minimum solution (all-on needs 15, the known maximum), random levels are always solvable.
-- Run: luajit apps/kt_lightsout.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_lightsout.koplugin/app.lua",
    { "N", "MAXLEVEL", "press", "countOn", "solve", "scramble" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local N = E.N
local function zero() local g = {} for i = 1, N * N do g[i] = 0 end return g end

check(N == 5, "5x5 board")
do
    local g = zero(); E.press(g, 1)
    check(E.countOn(g) == 3 and g[1] == 1 and g[2] == 1 and g[6] == 1, "corner press lights 3")
    g = zero(); E.press(g, 3)
    check(E.countOn(g) == 4, "edge press lights 4")
    g = zero(); E.press(g, 13)
    check(E.countOn(g) == 5 and g[8] == 1 and g[12] == 1 and g[14] == 1 and g[18] == 1, "centre press lights 5")
    g = zero(); E.press(g, 5)
    check(g[6] == 0 and g[4] == 1 and g[10] == 1, "no wrap from the right edge to the next row")
    E.press(g, 5)
    check(E.countOn(g) == 0, "pressing twice undoes it")
end
-- the all-on board: solvable, minimum 15 presses
do
    local g = {}
    for i = 1, N * N do g[i] = 1 end
    local s = E.solve(g)
    check(s and #s == 15, "all lights on is solved in 15 presses (got " .. (s and #s or "none") .. ")")
    for _, i in ipairs(s or {}) do E.press(g, i) end
    check(E.countOn(g) == 0, "and those presses clear it")
end
-- 2^23 of 2^25 boards are solvable: a single light in a corner is not
do
    local g = zero(); g[1] = 1
    check(E.solve(g) == nil, "a lone corner light is unsolvable")
    local h = zero(); h[13] = 1
    check(E.solve(h) ~= nil, "a lone centre light is solvable")
    -- a single light is solvable only where both null-space patterns of the 5x5 game are 0:
    -- the centre and the four cells (2,2) (2,4) (4,2) (4,4)
    local list = {}
    for i = 1, N * N do local q = zero(); q[i] = 1; if E.solve(q) then list[#list + 1] = i end end
    check(table.concat(list, ",") == "7,9,13,17,19", "solvable single lights: 7,9,13,17,19 (got " .. table.concat(list, ",") .. ")")
end
-- random levels: solvable, and the solver's answer clears them and is never longer than the scramble
do
    math.randomseed(8)
    local okAll = true
    for level = 1, E.MAXLEVEL do
        for _ = 1, 50 do
            local g = E.scramble(level)
            local s = E.solve(g)
            if not s or #s > math.min(2 + level, 14) or E.countOn(g) < 2 then okAll = false break end
            for _, i in ipairs(s) do E.press(g, i) end
            if E.countOn(g) ~= 0 then okAll = false end
        end
    end
    check(okAll, "1000 random levels: solvable, at least 2 lights, minimum solution clears them")
end
-- the minimum is really minimal: compare with brute force over all 2^25 press sets for one board
-- (too slow); instead check on boards made from one press that the solver answers with 1 press
do
    local okAll = true
    for i = 1, N * N do
        local g = zero(); E.press(g, i)
        local s = E.solve(g)
        if not s or #s ~= 1 or s[1] ~= i then okAll = false end
    end
    check(okAll, "one-press boards are solved with that one press")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
