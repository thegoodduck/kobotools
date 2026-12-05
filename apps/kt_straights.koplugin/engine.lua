-- Straights engine. N×N; black squares split rows and columns into compartments of white squares.
-- Fill whites with 1..N: no number twice in a row or column (numbers in black squares count too),
-- and every compartment holds a run of consecutive numbers in any order (like 4 6 5).
local bit = require("bit")
local band, bor, bnot, lshift = bit.band, bit.bor, bit.bnot, bit.lshift
local E = {}
local POP, LOW, HIGH = {}, {}, {}
for m = 0, 1023 do
    local n = 0
    for d = 1, 10 do if band(m, lshift(1, d - 1)) ~= 0 then n = n + 1; HIGH[m] = d; LOW[m] = LOW[m] or d end end
    POP[m] = n
end

-- P = { N, black[i] = true, bnum[i] = number in a black square or nil, giv[i] = given white number or nil }
local function compartments(P)
    local N = P.N
    local comps, of = {}, {}
    for i = 1, N * N do of[i] = {} end
    for dir = 1, 2 do
        for a = 1, N do
            local run = {}
            local function flush()
                if #run > 0 then
                    comps[#comps + 1] = run
                    for _, i in ipairs(run) do of[i][#of[i] + 1] = #comps end
                end
                run = {}
            end
            for b = 1, N do
                local i = dir == 1 and (a - 1) * N + b or (b - 1) * N + a
                if P.black[i] then flush() else run[#run + 1] = i end
            end
            flush()
        end
    end
    return comps, of
end
E.compartments = compartments

-- count solutions up to limit
function E.solve(P, limit, maxNodes, randomize)
    local N = P.N
    local full = lshift(1, N) - 1
    local comps, of = compartments(P)
    local rowU, colU = {}, {}
    for k = 1, N do rowU[k] = 0; colU[k] = 0 end
    local val = {}
    local whites = {}
    for i = 1, N * N do
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local v = P.black[i] and P.bnum[i] or P.giv[i]
        if v then
            local bm = lshift(1, v - 1)
            if band(rowU[r], bm) ~= 0 or band(colU[c], bm) ~= 0 then return 0 end
            rowU[r] = bor(rowU[r], bm); colU[c] = bor(colU[c], bm)
        end
        if not P.black[i] then
            val[i] = P.giv[i] or 0
            if val[i] == 0 then whites[#whites + 1] = i end
        end
    end
    -- compartment state: mask of values in it
    local cm = {}
    for k, run in ipairs(comps) do
        local m = 0
        for _, i in ipairs(run) do if val[i] > 0 then m = bor(m, lshift(1, val[i] - 1)) end end
        if m ~= 0 and HIGH[m] - LOW[m] > #run - 1 then return 0 end
        cm[k] = m
    end
    -- candidates for cell i given compartment spreads
    local function cands(i)
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local m = band(full, bnot(bor(rowU[r], colU[c])))
        for _, k in ipairs(of[i]) do
            local x = cm[k]
            if x ~= 0 then
                local L = #comps[k]
                -- the value must keep max - min <= L - 1
                local lo, hi = HIGH[x] - L + 1, LOW[x] + L - 1
                local w = 0
                for d = math.max(1, lo), math.min(N, hi) do w = bor(w, lshift(1, d - 1)) end
                m = band(m, w)
            else
                -- empty compartment: no restriction beyond the range itself
            end
        end
        return m
    end
    local found, sol, nodes = 0, nil, 0
    local filled = {}
    local function rec(left)
        nodes = nodes + 1
        if nodes > maxNodes then return true end
        if left == 0 then
            found = found + 1
            if not sol then sol = {} for i = 1, N * N do sol[i] = val[i] or 0 end end
            return found >= limit
        end
        -- most constrained empty white
        local best, bm, bp = nil, 0, 99
        for _, i in ipairs(whites) do
            if val[i] == 0 then
                local m = cands(i)
                local p = POP[m]
                if p == 0 then return false end
                if p < bp then best, bm, bp = i, m, p if p == 1 then break end end
            end
        end
        local ds = {}
        for d = 1, N do if band(bm, lshift(1, d - 1)) ~= 0 then ds[#ds + 1] = d end end
        if randomize then for a = #ds, 2, -1 do local b = math.random(a) ds[a], ds[b] = ds[b], ds[a] end end
        local r, c = math.floor((best - 1) / N) + 1, (best - 1) % N + 1
        local saveCm = {}
        for _, d in ipairs(ds) do
            local x = lshift(1, d - 1)
            val[best] = d
            rowU[r] = bor(rowU[r], x); colU[c] = bor(colU[c], x)
            for j, k in ipairs(of[best]) do saveCm[j] = cm[k]; cm[k] = bor(cm[k], x) end
            if rec(left - 1) then return true end
            for j, k in ipairs(of[best]) do cm[k] = saveCm[j] end
            rowU[r] = band(rowU[r], bnot(x)); colU[c] = band(colU[c], bnot(x))
            val[best] = 0
        end
        return false
    end
    rec(#whites)
    return found, sol, nodes > maxNodes
end

-- a puzzle: random symmetric black squares, a random valid filling, a few numbers in black squares,
-- then given numbers removed while the answer stays unique
function E.generate(N, budget, density)
    local t0 = os.clock()
    while os.clock() - t0 < budget do
        local P = { N = N, black = {}, bnum = {}, giv = {} }
        local nb = math.floor(N * N * (density or 0.22) / 2)
        for _ = 1, nb do
            local i = math.random(N * N)
            P.black[i] = true; P.black[N * N + 1 - i] = true
        end
        local f, sol, cut = E.solve(P, 1, 20000, true)
        if f == 1 and not cut then
            -- numbers in some black squares: any number not in that row/column of the answer
            for i = 1, N * N do
                if P.black[i] and math.random() < 0.35 then
                    local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
                    local used = {}
                    for k = 1, N do
                        local a, b = (r - 1) * N + k, (k - 1) * N + c
                        used[sol[a]] = true; used[sol[b]] = true
                        if P.bnum[a] then used[P.bnum[a]] = true end
                        if P.bnum[b] then used[P.bnum[b]] = true end
                    end
                    local free = {}
                    for d = 1, N do if not used[d] then free[#free + 1] = d end end
                    if #free > 0 then P.bnum[i] = free[math.random(#free)] end
                end
            end
            -- start from every white given, remove in random order while unique
            local order = {}
            for i = 1, N * N do if not P.black[i] then P.giv[i] = sol[i]; order[#order + 1] = i end end
            for a = #order, 2, -1 do local b = math.random(a) order[a], order[b] = order[b], order[a] end
            local ok = true
            for _, i in ipairs(order) do
                local keep = P.giv[i]
                P.giv[i] = nil
                local f2, _, c2 = E.solve(P, 2, 60000)
                if f2 ~= 1 or c2 then P.giv[i] = keep end
                if os.clock() - t0 > budget * 2 then ok = false break end
            end
            if ok then P.sol = sol; return P end
        end
    end
end
return E
