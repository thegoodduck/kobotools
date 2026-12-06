-- Sudoku variants: Diagonal (X), Thermo and Sandwich. A bitmask solver with the variant's extra rules,
-- a random full grid, then givens taken away while the answer stays unique.
local bit = require("bit")
local band, bor, bnot, lshift = bit.band, bit.bor, bit.bnot, bit.lshift
local E = {}
local ALL = 0x3FE -- bits 1..9

local function popcount(m) local n = 0 while m ~= 0 do m = band(m, m - 1); n = n + 1 end return n end
E.popcount = popcount
local function rc(i) return math.floor((i - 1) / 9) + 1, (i - 1) % 9 + 1 end
local function box(r, c) return math.floor((r - 1) / 3) * 3 + math.floor((c - 1) / 3) + 1 end

-- P = { kind = "x"|"thermo"|"sandwich", thermos = { {cells...} }, rowSum = {9}, colSum = {9} }
-- grid: cell → digit or 0. Counts answers up to limit; returns count, first answer.
function E.solve(P, grid, limit, rand)
    limit = limit or 2
    local v = {}
    local rowM, colM, boxM, d1M, d2M = {}, {}, {}, 0, 0
    for k = 1, 9 do rowM[k], colM[k], boxM[k] = 0, 0, 0 end
    local X = P.kind == "x"
    -- thermo: cell → { thermo, position }
    local thermoOf = {}
    if P.kind == "thermo" then
        for t, th in ipairs(P.thermos) do for k, i in ipairs(th) do thermoOf[i] = { t, k } end end
    end
    local function place(i, d)
        local r, c = rc(i)
        local b = lshift(1, d)
        v[i] = d
        rowM[r] = bor(rowM[r], b); colM[c] = bor(colM[c], b); boxM[box(r, c)] = bor(boxM[box(r, c)], b)
        if X then
            if r == c then d1M = bor(d1M, b) end
            if r + c == 10 then d2M = bor(d2M, b) end
        end
    end
    local function unplace(i)
        local r, c = rc(i)
        local b = bnot(lshift(1, v[i]))
        v[i] = 0
        rowM[r] = band(rowM[r], b); colM[c] = band(colM[c], b); boxM[box(r, c)] = band(boxM[box(r, c)], b)
        if X then
            if r == c then d1M = band(d1M, b) end
            if r + c == 10 then d2M = band(d2M, b) end
        end
    end
    for i = 1, 81 do v[i] = 0 end
    for i = 1, 81 do
        local d = grid[i] or 0
        if d > 0 then
            local r, c = rc(i)
            local b = lshift(1, d)
            if band(bor(rowM[r], colM[c], boxM[box(r, c)]), b) ~= 0 then return 0 end
            place(i, d)
        end
    end
    -- the digits a sandwich line still allows: checks the line once it can be judged
    local function sandwichOK(cells, want)
        local p1, p9
        for k, i in ipairs(cells) do if v[i] == 1 then p1 = k elseif v[i] == 9 then p9 = k end end
        if not p1 or not p9 then return true end
        local a, b = math.min(p1, p9), math.max(p1, p9)
        local sum, open = 0, 0
        for k = a + 1, b - 1 do if v[cells[k]] > 0 then sum = sum + v[cells[k]] else open = open + 1 end end
        if sum > want then return false end
        if open == 0 then return sum == want end
        -- the open cells take distinct digits from 2..8
        local lo, hi = 0, 0
        for k = 1, open do lo = lo + (k + 1); hi = hi + (9 - k) end
        return sum + lo <= want and sum + hi >= want
    end
    local rowCells, colCells = {}, {}
    for k = 1, 9 do
        rowCells[k], colCells[k] = {}, {}
        for j = 1, 9 do rowCells[k][j] = (k - 1) * 9 + j; colCells[k][j] = (j - 1) * 9 + k end
    end
    local function cands(i)
        local r, c = rc(i)
        local used = bor(rowM[r], colM[c], boxM[box(r, c)])
        if X then
            if r == c then used = bor(used, d1M) end
            if r + c == 10 then used = bor(used, d2M) end
        end
        local m = band(ALL, bnot(used))
        local to = thermoOf[i]
        if to then
            local th = P.thermos[to[1]]
            local k = to[2]
            local lo, hi = k, 9 - (#th - k)
            for j = 1, #th do
                local d = v[th[j]]
                if d > 0 then
                    if j < k then lo = math.max(lo, d + (k - j)) elseif j > k then hi = math.min(hi, d - (j - k)) end
                end
            end
            local mask = 0
            for d = lo, hi do mask = bor(mask, lshift(1, d)) end
            m = band(m, mask)
        end
        return m
    end
    local count, first = 0, nil
    local sandwich = P.kind == "sandwich"
    local nodes = 0
    local budget = P.budget or 400000
    local function rec()
        nodes = nodes + 1
        if nodes > budget then count = limit + 1 return end
        local best, bm, bn
        for i = 1, 81 do
            if v[i] == 0 then
                local m = cands(i)
                local n = popcount(m)
                if n == 0 then return end
                if not bn or n < bn then best, bm, bn = i, m, n; if n == 1 then break end end
            end
        end
        if not best then
            count = count + 1
            if count == 1 then first = {}; for i = 1, 81 do first[i] = v[i] end end
            return
        end
        local ds = {}
        for d = 1, 9 do if band(bm, lshift(1, d)) ~= 0 then ds[#ds + 1] = d end end
        if rand then for k = #ds, 2, -1 do local j = math.random(k); ds[k], ds[j] = ds[j], ds[k] end end
        local r, c = rc(best)
        for _, d in ipairs(ds) do
            place(best, d)
            if not sandwich or (sandwichOK(rowCells[r], P.rowSum[r]) and sandwichOK(colCells[c], P.colSum[c])) then rec() end
            unplace(best)
            if count >= limit then return end
        end
    end
    rec()
    return count, first, nodes
end

function E.sandwichSums(sol)
    local rowSum, colSum = {}, {}
    for k = 1, 9 do
        for pass = 1, 2 do
            local p1, p9
            for j = 1, 9 do
                local i = pass == 1 and (k - 1) * 9 + j or (j - 1) * 9 + k
                if sol[i] == 1 then p1 = j elseif sol[i] == 9 then p9 = j end
            end
            local s = 0
            for j = math.min(p1, p9) + 1, math.max(p1, p9) - 1 do
                s = s + sol[pass == 1 and (k - 1) * 9 + j or (j - 1) * 9 + k]
            end
            if pass == 1 then rowSum[k] = s else colSum[k] = s end
        end
    end
    return rowSum, colSum
end

-- thermometers that follow increasing digits of the answer: walks to a side neighbour with a bigger digit
function E.thermos(sol, want)
    local used = {}
    local list = {}
    local tries = 0
    while #list < want and tries < 400 do
        tries = tries + 1
        local i = math.random(81)
        if not used[i] and sol[i] <= 5 then
            local path = { i }
            local seen = { [i] = true }
            local L = math.random(3, 6)
            while #path < L do
                local cur = path[#path]
                local r, c = rc(cur)
                local opts = {}
                for dr = -1, 1 do for dc = -1, 1 do
                    if (dr == 0) ~= (dc == 0) then -- side neighbours only: straight thermometers read clearly
                        local rr, cc = r + dr, c + dc
                        if rr >= 1 and rr <= 9 and cc >= 1 and cc <= 9 then
                            local j = (rr - 1) * 9 + cc
                            -- small steps up make tighter thermometers
                            if not used[j] and not seen[j] and sol[j] > sol[cur] and sol[j] - sol[cur] <= 3 then opts[#opts + 1] = j end
                        end
                    end
                end end
                if #opts == 0 then break end
                local j = opts[math.random(#opts)]
                path[#path + 1] = j; seen[j] = true
            end
            if #path >= 3 then
                for _, j in ipairs(path) do used[j] = true end
                list[#list + 1] = path
            end
        end
    end
    return list
end

-- level 1..3: fewer givens each level (see KEEP)
function E.generate(kind, level)
    local P = { kind = kind }
    local _, sol = E.solve({ kind = "plain" }, {}, 1, true)
    if kind == "x" then
        -- a full grid that also has 1..9 on both diagonals
        P.kind = "x"
        _, sol = E.solve(P, {}, 1, true)
    elseif kind == "thermo" then
        P.thermos = E.thermos(sol, 8 + level)
    elseif kind == "sandwich" then
        P.rowSum, P.colSum = E.sandwichSums(sol)
    end
    P.budget = 60000
    local grid = {}
    for i = 1, 81 do grid[i] = sol[i] end
    -- the fewest givens to stop at, by variant and level (the variant's clues do more of the work in the harder ones)
    local KEEP = { x = { 32, 26, 0 }, thermo = { 26, 20, 14 }, sandwich = { 28, 22, 18 } }
    local keep = KEEP[kind][level] or 0
    local order = {}
    for i = 1, 81 do order[i] = i end
    for i = 81, 2, -1 do local j = math.random(i); order[i], order[j] = order[j], order[i] end
    local givens = 81
    for _, i in ipairs(order) do
        if givens <= keep then break end
        local d = grid[i]
        grid[i] = 0
        if E.solve(P, grid, 2) == 1 then givens = givens - 1 else grid[i] = d end
    end
    P.budget = nil
    return P, grid, sol
end
return E
