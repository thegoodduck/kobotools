-- Hidoku: every generated puzzle has exactly one answer, the stored one (counted by an independent
-- solver), the stored answer is a king's-move path through every square, and the givens agree with it.
-- Run: luajit apps/kt_hidoku.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_hidoku.koplugin/engine.lua")

local function dist(N, a, b)
    local ar, ac = math.floor((a - 1) / N), (a - 1) % N
    local br, bc = math.floor((b - 1) / N), (b - 1) % N
    return math.max(math.abs(ar - br), math.abs(ac - bc))
end
-- independent count: walk the numbers 1, 2, 3, ... placing each one next to the one before; a number that
-- is given must land on its square, and the next given must still be reachable in time.
local function count(N, given, limit)
    local NN = N * N
    local at, taken = {}, {}
    for i, k in pairs(given) do at[k] = i; taken[i] = k end
    local nextG = {}
    local g = nil
    for k = NN, 1, -1 do nextG[k] = g; if at[k] then g = k end end
    local cellOf = {}
    local found, sol = 0, nil
    local function rec(k)
        if found >= limit then return end
        if k > NN then
            found = found + 1
            sol = {}
            for j = 1, NN do sol[cellOf[j]] = j end
            return
        end
        local prev = cellOf[k - 1]
        local cands = {}
        if at[k] then
            if prev and dist(N, prev, at[k]) ~= 1 then return end
            cands = { at[k] }
        else
            for i = 1, NN do if not taken[i] and (not prev or dist(N, prev, i) == 1) then cands[#cands + 1] = i end end
        end
        for _, i in ipairs(cands) do
            local nk = nextG[k]
            if not nk or dist(N, i, at[nk]) <= nk - k then
                local mine = not at[k]
                if mine then taken[i] = k end
                cellOf[k] = i
                rec(k + 1)
                cellOf[k] = nil
                if mine then taken[i] = nil end
                if found >= limit then return end
            end
        end
    end
    rec(1)
    return found, sol
end

local t0 = os.clock()
math.randomseed(9)
for _, L in ipairs({ { 5, 100 }, { 6, 40 }, { 7, 8 }, { 8, 3 } }) do
    local N, runs, good, givens = L[1], L[2], 0, 0
    for _ = 1, runs do
        local P = E.generate(N)
        local ok = P ~= nil
        if ok then
            local where = {}
            for i = 1, N * N do where[P.sol[i]] = i end
            for k = 1, N * N - 1 do if not where[k] or not where[k + 1] or dist(N, where[k], where[k + 1]) ~= 1 then ok = false end end
            for i, k in pairs(P.given) do givens = givens + 1; if P.sol[i] ~= k then ok = false end end
            if not P.given[where[1]] or not P.given[where[N * N]] then ok = false end
            local m, s = count(N, P.given, 2)
            if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " answers") end
            for i = 1, N * N do if not s or s[i] ~= P.sol[i] then ok = false end end
        end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles: a king's path, exactly one answer, the stored one")
    print(string.format("  %dx%d: %.1f givens per puzzle", N, N, givens / runs))
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
