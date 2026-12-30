-- Suguru: every generated puzzle has exactly one answer, the stored one (counted by an independent
-- cell-by-cell solver), regions are whole and hold 1..5 cells, and the givens agree with the answer.
-- Run: luajit apps/kt_suguru.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local E = dofile("apps/kt_suguru.koplugin/engine.lua")

-- independent count: fill the most constrained empty cell first; a digit fits when no other cell of
-- its region and no touching cell (diagonals too) holds it
local function count(N, reg, giv, limit)
    local size, members = {}, {}
    for i = 1, N * N do
        local k = reg[i]
        size[k] = (size[k] or 0) + 1
        members[k] = members[k] or {}
        table.insert(members[k], i)
    end
    local g = {}
    for i = 1, N * N do g[i] = giv[i] or 0 end
    local function fits(i, d)
        if d > size[reg[i]] then return false end
        for _, j in ipairs(members[reg[i]]) do if j ~= i and g[j] == d then return false end end
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        for dr = -1, 1 do for dc = -1, 1 do
            local rr, cc = r + dr, c + dc
            if (dr ~= 0 or dc ~= 0) and rr >= 0 and rr < N and cc >= 0 and cc < N and g[rr * N + cc + 1] == d then return false end
        end end
        return true
    end
    for i = 1, N * N do
        if g[i] > 0 then local d = g[i]; g[i] = 0; if not fits(i, d) then return 0 end g[i] = d end
    end
    local found, sol = 0, nil
    local function rec()
        if found >= limit then return end
        local best, bopts
        for i = 1, N * N do
            if g[i] == 0 then
                local opts = {}
                for d = 1, size[reg[i]] do if fits(i, d) then opts[#opts + 1] = d end end
                if #opts == 0 then return end
                if not best or #opts < #bopts then best, bopts = i, opts end
                if #opts == 1 then break end
            end
        end
        if not best then
            found = found + 1
            sol = {}
            for i = 1, N * N do sol[i] = g[i] end
            return
        end
        for _, d in ipairs(bopts) do g[best] = d; rec(); g[best] = 0; if found >= limit then return end end
    end
    rec()
    return found, sol
end
local function connected(N, reg, k)
    local cells = {}
    for i = 1, N * N do if reg[i] == k then cells[#cells + 1] = i end end
    if #cells == 0 then return false end
    local seen, stack, m = { [cells[1]] = true }, { cells[1] }, 0
    while #stack > 0 do
        local i = table.remove(stack); m = m + 1
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        for _, j in ipairs({ r > 0 and i - N, r < N - 1 and i + N, c > 0 and i - 1, c < N - 1 and i + 1 }) do
            if j and reg[j] == k and not seen[j] then seen[j] = true; stack[#stack + 1] = j end
        end
    end
    return m == #cells and #cells <= 5
end

local t0 = os.clock()
math.randomseed(11)
-- the sizes and settings the app uses (level: size, extra clues, seconds)
for _, L in ipairs({ { 6, 0.12, 1.5, 100 }, { 7, 0.04, 3, 50 }, { 8, 0, 5, 25 } }) do
    local N, runs, good, givens = L[1], L[4], 0, 0
    for _ = 1, runs do
        local B, giv, sol = E.generate(N, L[2], L[3])
        local ok = B ~= nil
        if ok then
            local nreg = 0
            for i = 1, N * N do if B.reg[i] > nreg then nreg = B.reg[i] end end
            for k = 1, nreg do if not connected(N, B.reg, k) then ok = false end end
            for i = 1, N * N do
                if giv[i] > 0 then givens = givens + 1 end
                if giv[i] > 0 and giv[i] ~= sol[i] then ok = false end
            end
            local m, s = count(N, B.reg, giv, 2)
            if m ~= 1 then ok = false; print(N .. "x" .. N .. ": " .. m .. " answers") end
            for i = 1, N * N do if not s or s[i] ~= sol[i] then ok = false end end
        end
        if ok then good = good + 1 end
    end
    check(good == runs, N .. "x" .. N .. ": " .. good .. "/" .. runs .. " puzzles have whole regions and exactly one answer, the stored one")
    print(string.format("  %dx%d: %.1f givens per puzzle", N, N, givens / runs))
end
-- the app's own counter agrees with the test's on random region maps with a few givens
do
    local agree, total = 0, 0
    for _ = 1, 30 do
        local B, giv, sol = E.generate(6, 0, 0.3)
        -- take away three more givens: often several answers now
        local k = 0
        for i = 1, 36 do if giv[i] > 0 and k < 3 then giv[i] = 0; k = k + 1 end end
        local a = E.solve(B, giv, 2, { maxNodes = 1e6 })
        local b = count(6, B.reg, giv, 2)
        total = total + 1
        if a == b then agree = agree + 1 end
    end
    check(agree == total, "app and test counters agree on " .. total .. " loosened puzzles (" .. agree .. ")")
end
print(string.format("%.1f s", os.clock() - t0))
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
