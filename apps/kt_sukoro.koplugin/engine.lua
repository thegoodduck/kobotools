-- Sukoro: put numbers in some squares of an N×N grid. Each number tells how many of its (up to four) side
-- neighbours hold numbers too; two equal numbers never sit side by side; all numbered squares form one group.
-- A puzzle shows some of the numbers; the rest must be found. Cells are 1..N*N; sol[i] = number or 0.
local E = {}
local function nbrs(N, i)
    local x, y = (i - 1) % N, math.floor((i - 1) / N)
    local t = {}
    if x > 0 then t[#t + 1] = i - 1 end
    if x < N - 1 then t[#t + 1] = i + 1 end
    if y > 0 then t[#t + 1] = i - N end
    if y < N - 1 then t[#t + 1] = i + N end
    return t
end
E.nbrs = nbrs
function E.numbers(N, filled)
    local v = {}
    for i = 1, N * N do
        if filled[i] then
            local n = 0
            for _, j in ipairs(nbrs(N, i)) do if filled[j] then n = n + 1 end end
            v[i] = n
        else v[i] = 0 end
    end
    return v
end
function E.valid(N, filled)
    local v = E.numbers(N, filled)
    local first, count = nil, 0
    for i = 1, N * N do
        if filled[i] then
            count = count + 1; first = first or i
            if v[i] == 0 then return false end
            for _, j in ipairs(nbrs(N, i)) do if filled[j] and v[j] == v[i] then return false end end
        end
    end
    if count == 0 then return false end
    -- connected
    local seen, q = { [first] = true }, { first }
    local k = 1
    while k <= #q do
        for _, j in ipairs(nbrs(N, q[k])) do if filled[j] and not seen[j] then seen[j] = true; q[#q + 1] = j end end
        k = k + 1
    end
    return #q == count
end
-- count answers (up to limit) for givens (cell → number); returns count, first answer (filled set)
function E.solve(N, givens, limit, budget)
    limit = limit or 2
    budget = budget or 60000
    local M = N * N
    local f = {} -- nil undecided, true filled, false empty
    local NB = {}
    for i = 1, M do NB[i] = nbrs(N, i) end
    for i, _ in pairs(givens) do f[i] = true end
    local count, first, nodes = 0, nil, 0
    -- check what can be checked around cell i
    local function cnt(i)
        local filledN, open = 0, 0
        for _, j in ipairs(NB[i]) do if f[j] == true then filledN = filledN + 1 elseif f[j] == nil then open = open + 1 end end
        return filledN, open
    end
    local function okAround(i)
        -- i and its neighbours: given counts reachable; complete counts distinct from complete neighbours
        local cells = { i }
        for _, j in ipairs(NB[i]) do cells[#cells + 1] = j end
        for _, c in ipairs(cells) do
            if f[c] == true then
                local a, o = cnt(c)
                local g = givens[c]
                if g and (a > g or a + o < g) then return false end
                if a + o == 0 then return false end
                if o == 0 then
                    for _, j in ipairs(NB[c]) do
                        if f[j] == true then
                            local b, o2 = cnt(j)
                            if o2 == 0 and b == a then return false end
                        end
                    end
                end
            end
        end
        return true
    end
    -- every filled square must still be able to join the others through filled or undecided squares
    local function canConnect()
        local start
        for k = 1, M do if f[k] == true then start = k break end end
        if not start then return true end
        local seen, q = { [start] = true }, { start }
        local k = 1
        while k <= #q do
            for _, j in ipairs(NB[q[k]]) do if f[j] ~= false and not seen[j] then seen[j] = true; q[#q + 1] = j end end
            k = k + 1
        end
        for c = 1, M do if f[c] == true and not seen[c] then return false end end
        return true
    end
    local function rec(i)
        nodes = nodes + 1
        if nodes > budget then count = limit + 1 return end
        if i > M then
            local fl = {}
            for k = 1, M do fl[k] = f[k] == true end
            if E.valid(N, fl) then
                count = count + 1
                if count == 1 then first = fl end
            end
            return
        end
        if givens[i] then return rec(i + 1) end
        for _, v in ipairs({ false, true }) do
            f[i] = v
            if okAround(i) and (v or (i % N ~= 0) or canConnect()) then rec(i + 1) end
            f[i] = nil
            if count >= limit then return end
        end
    end
    for i in pairs(givens) do if not okAround(i) then return 0 end end
    rec(1)
    return count, first, nodes
end
-- how far a set of squares is from following the rules (0 = valid)
local function badness(N, filled, target)
    local v = E.numbers(N, filled)
    local bad, count, first = 0, 0, nil
    for i = 1, N * N do
        if filled[i] then
            count = count + 1; first = first or i
            if v[i] == 0 then bad = bad + 2 end
            for _, j in ipairs(nbrs(N, i)) do if j > i and filled[j] and v[j] == v[i] then bad = bad + 1 end end
        end
    end
    if count == 0 then return 99 end
    local comps, seen = 0, {}
    for i = 1, N * N do
        if filled[i] and not seen[i] then
            comps = comps + 1
            seen[i] = true
            local q, k = { i }, 1
            while k <= #q do
                for _, j in ipairs(nbrs(N, q[k])) do if filled[j] and not seen[j] then seen[j] = true; q[#q + 1] = j end end
                k = k + 1
            end
        end
    end
    bad = bad + (comps - 1) * 2
    if count < target then bad = bad + (target - count) * 0.5 end
    return bad
end
-- a random group of squares that follows the rules (local search: flip squares while it helps)
function E.shape(N, target)
    for _ = 1, 60 do
        local filled = {}
        for i = 1, N * N do filled[i] = math.random() < target / (N * N) end
        local cur = badness(N, filled, target)
        for step = 1, 3000 do
            if cur == 0 then return filled end
            local i = math.random(N * N)
            filled[i] = not filled[i]
            local nb = badness(N, filled, target)
            if nb <= cur or math.random() < 0.02 then cur = nb else filled[i] = not filled[i] end
        end
    end
end
function E.generate(N, target)
    for _ = 1, 50 do
        local filled = E.shape(N, target)
        if filled then
            local v = E.numbers(N, filled)
            local givens = {}
            local order = {}
            for i = 1, N * N do if filled[i] then givens[i] = v[i]; order[#order + 1] = i end end
            if E.solve(N, givens, 2) == 1 then
                for k = #order, 2, -1 do local j = math.random(k); order[k], order[j] = order[j], order[k] end
                for _, i in ipairs(order) do
                    local g = givens[i]
                    givens[i] = nil
                    if E.solve(N, givens, 2) ~= 1 then givens[i] = g end
                end
                return { N = N, givens = givens, sol = v }
            end
        end
    end
end
return E
