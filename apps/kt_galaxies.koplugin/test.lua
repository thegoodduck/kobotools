-- Galaxies: every generated puzzle has exactly one answer, the stored one (counted by an independent
-- solver that hands out cells in mirror pairs), and the stored answer is whole and symmetric.
-- Run: luajit apps/kt_galaxies.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_galaxies.koplugin/engine.lua")

-- dot (y, x) in doubled coordinates: cell (r, c) has its centre at (2r+1, 2c+1); the mirror of a cell
-- about the dot is the cell whose centre is the point reflection of this one
local function mirrorCell(N, dot, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local yr, xc = dot[1] * 2 - (2 * r + 1), dot[2] * 2 - (2 * c + 1)
    local mr, mc = (yr - 1) / 2, (xc - 1) / 2
    if mr < 0 or mr >= N or mc < 0 or mc >= N then return nil end
    return mr * N + mc + 1
end
-- cells whose centre is within half a square of the dot (those must belong to it)
local function under(N, dot)
    local out = {}
    for i = 1, N * N do
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        if math.abs(2 * r + 1 - dot[1]) <= 1 and math.abs(2 * c + 1 - dot[2]) <= 1 then out[#out + 1] = i end
    end
    return out
end
local function adj(N, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local t = {}
    if r > 0 then t[#t + 1] = i - N end
    if r < N - 1 then t[#t + 1] = i + N end
    if c > 0 then t[#t + 1] = i - 1 end
    if c < N - 1 then t[#t + 1] = i + 1 end
    return t
end
-- a piece of galaxy d (cells owned by d, joined side to side) that has no unowned neighbour, while d owns
-- cells outside it: then d can never be one piece
local function stuck(N, own, d)
    local seen, pieces, closed = {}, 0, false
    for s = 1, N * N do
        if own[s] == d and not seen[s] then
            pieces = pieces + 1
            local stack, open = { s }, false
            seen[s] = true
            while #stack > 0 do
                local i = table.remove(stack)
                for _, j in ipairs(adj(N, i)) do
                    if own[j] == nil then open = true
                    elseif own[j] == d and not seen[j] then seen[j] = true; stack[#stack + 1] = j end
                end
            end
            if not open then closed = true end
        end
    end
    return closed and pieces > 1
end
local function count(N, dots, limit)
    local own = {}
    for d, dot in ipairs(dots) do
        for _, i in ipairs(under(N, dot)) do
            if own[i] and own[i] ~= d then return 0 end
            own[i] = d
        end
    end
    local found, sol = 0, nil
    local function rec(i)
        if found >= limit then return end
        while i <= N * N and own[i] do i = i + 1 end
        if i > N * N then
            for d = 1, #dots do if stuck(N, own, d) then return end end
            found = found + 1
            sol = {}
            for k = 1, N * N do sol[k] = own[k] end
            return
        end
        for d, dot in ipairs(dots) do
            local m = mirrorCell(N, dot, i)
            if m and (own[m] == nil or own[m] == d) then
                local was = own[m]
                own[i], own[m] = d, d
                local ok = true
                for e = 1, #dots do if stuck(N, own, e) then ok = false break end end
                if ok then rec(i + 1) end
                own[i] = nil
                own[m] = was
                if found >= limit then return end
            end
        end
    end
    rec(1)
    return found, sol
end
local function whole(N, dots, own)
    for i = 1, N * N do
        local d = own[i]
        if not d or not dots[d] or own[mirrorCell(N, dots[d], i) or 0] ~= d then return false end
    end
    for d = 1, #dots do
        for _, i in ipairs(under(N, dots[d])) do if own[i] ~= d then return false end end
        if stuck(N, own, d) then return false end
    end
    return true
end

local t0 = os.clock()
math.randomseed(6)
-- the app's mirror (used by its win check) is the point reflection
do
    local same = true
    for _ = 1, 500 do
        local N = 7
        local dot = { math.random(1, 2 * N - 1), math.random(1, 2 * N - 1) }
        local i = math.random(N * N)
        if E.mi(N, dot, i) ~= mirrorCell(N, dot, i) then same = false end
    end
    check(same, "the app's mirror cell matches the test's point reflection on 500 random cases")
end
for _, L in ipairs({ { 6, 150 }, { 7, 100 }, { 8, 40 }, { 9, 20 } }) do
    local N, runs, good, dots, none = L[1], L[2], 0, 0, 0
    for _ = 1, runs do
        local P = E.generate(N, 3, N <= 7 and 12 or 16)
        local ok = P ~= nil
        if not ok then none = none + 1 end
        if ok then
            dots = dots + #P.dots
            ok = whole(N, P.dots, P.sol)
            local m, s = count(N, P.dots, 2)
            if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " answers") end
            for i = 1, N * N do if not s or s[i] ~= P.sol[i] then ok = false end end
        end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles: whole symmetric galaxies, exactly one answer, the stored one")
    print(string.format("  %dx%d: %.1f dots per puzzle, %d times no puzzle in 3 s", N, N, dots / runs, none))
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
