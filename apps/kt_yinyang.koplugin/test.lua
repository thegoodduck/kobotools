-- Yin-Yang: every generated puzzle has exactly one answer, the stored one (counted by an independent
-- row-by-row solver), and the rules the app's win check uses (E.connected, no 2×2 of one colour) are right.
-- Run: luajit apps/kt_yinyang.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_yinyang.koplugin/engine.lua")

-- pieces of colour v among rows 1..rows: list of { touchesLastRow }
local function pieces(N, g, v, rows)
    local seen, out = {}, {}
    for s = 1, rows * N do
        if g[s] == v and not seen[s] then
            local stack, touch = { s }, false
            seen[s] = true
            while #stack > 0 do
                local i = table.remove(stack)
                local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
                if r == rows then touch = true end
                for _, j in ipairs({ r > 1 and i - N, r < rows and i + N, c > 1 and i - 1, c < N and i + 1 }) do
                    if j and g[j] == v and not seen[j] then seen[j] = true; stack[#stack + 1] = j end
                end
            end
            out[#out + 1] = touch
        end
    end
    return out
end
-- independent count: cells in reading order; a 2×2 of one colour is refused when its last cell is set;
-- after each row a colour may not have a piece cut off from the row below while it has other pieces
local function count(N, giv, limit)
    local g = {}
    local found, sol = 0, nil
    local function rec(i)
        if found >= limit then return end
        if i > N * N then
            for v = 1, 2 do if #pieces(N, g, v, N) > 1 then return end end
            found = found + 1
            sol = {}
            for k = 1, N * N do sol[k] = g[k] end
            return
        end
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        for v = 1, 2 do
            if (giv[i] or 0) == 0 or giv[i] == v then
                g[i] = v
                local ok = true
                if r > 1 and c > 1 then
                    local a, b, d = g[i - N - 1], g[i - N], g[i - 1]
                    -- one colour, or a checkerboard (its two diagonals could never both join up on a flat grid)
                    if (a == v and b == v and d == v) or (a == v and b ~= v and d ~= v) then ok = false end
                end
                if ok and c == N and r < N then
                    for w = 1, 2 do
                        local p = pieces(N, g, w, r)
                        if #p > 1 then for _, t in ipairs(p) do if not t then ok = false end end end
                    end
                end
                if ok then rec(i + 1) end
                g[i] = nil
                if found >= limit then return end
            end
        end
    end
    rec(1)
    return found, sol
end

local t0 = os.clock()
local ctime = 0
math.randomseed(3)
for _, L in ipairs({ { 6, 25 }, { 7, 10 }, { 8, 3 }, { 9, 1 } }) do
    local N, runs, good, givens = L[1], L[2], 0, 0
    for _ = 1, runs do
        local giv, sol = E.generate(N)
        local ok = true
        for i = 1, N * N do
            if giv[i] ~= 0 then givens = givens + 1 end
            if giv[i] ~= 0 and giv[i] ~= sol[i] then ok = false end
        end
        local tc = os.clock()
        local m, s = count(N, giv, 2)
        ctime = ctime + os.clock() - tc
        if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " answers") end
        for i = 1, N * N do if not s or s[i] ~= sol[i] then ok = false end end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles have exactly one answer, the stored one")
    print(string.format("  %dx%d: %.1f givens per puzzle, count %.1f s", N, N, givens / runs, ctime)) ctime = 0
end
-- the win check's pieces: E.connected on a full grid matches the test's piece count, and the 2×2 rule
do
    local agree = 0
    for _ = 1, 300 do
        local N = 5
        local g = {}
        for i = 1, N * N do g[i] = math.random(2) end
        local okA = true
        for v = 1, 2 do if not E.connected(N, g, v) then okA = false end end
        local okB = #pieces(N, g, 1, N) <= 1 and #pieces(N, g, 2, N) <= 1
        if okA == okB then agree = agree + 1 end
    end
    check(agree == 300, "E.connected agrees with the test on 300 random full grids (" .. agree .. ")")
    local giv, sol = E.generate(6)
    local okSol = E.connected(6, sol, 1) and E.connected(6, sol, 2)
    for i = 1, 36 do if E.blockBad(6, sol, i) then okSol = false end end
    check(okSol, "the stored answer passes the app's rules")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
