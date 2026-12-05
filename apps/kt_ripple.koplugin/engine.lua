-- Ripple Effect engine: regions of 1..5 cells hold the digits 1..size once each, and two equal digits d
-- in one row or column have at least d squares between them. Generator + solution counter.
local bit = require("bit")
local band, bor, bnot, lshift = bit.band, bit.bor, bit.bnot, bit.lshift
local E = {}

local POP = {}
for m = 0, 31 do local n, x = 0, m while x > 0 do n = n + x % 2; x = math.floor(x / 2) end POP[m] = n end
local LOW = {} -- lowest digit in a mask
for m = 1, 31 do for d = 1, 5 do if band(m, lshift(1, d - 1)) ~= 0 then LOW[m] = d break end end end

-- board description: N, reg[i] (region id of cell i, 1-based, i = (r-1)*N + c), returns helper tables
function E.prepare(N, reg)
    local cells, size = {}, {}
    for i = 1, N * N do
        local k = reg[i]
        cells[k] = cells[k] or {}
        table.insert(cells[k], i)
    end
    for k, list in pairs(cells) do size[k] = #list end
    -- hit[i][d]: the squares where d may not go once d is at i (its region, and d squares each way along the lines)
    local hit = {}
    for i = 1, N * N do
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        hit[i] = {}
        for d = 1, 5 do
            local list = {}
            for _, j in ipairs(cells[reg[i]]) do if j ~= i then list[#list + 1] = j end end
            for k = 1, d do
                for _, rc in ipairs({ { r - k, c }, { r + k, c }, { r, c - k }, { r, c + k } }) do
                    local rr, cc = rc[1], rc[2]
                    if rr >= 1 and rr <= N and cc >= 1 and cc <= N then
                        local j = (rr - 1) * N + cc
                        if reg[j] ~= reg[i] then list[#list + 1] = j end
                    end
                end
            end
            hit[i][d] = list
        end
    end
    return { N = N, reg = reg, cells = cells, size = size, hit = hit }
end

-- candidates from givens (0 = empty); nil if a given clashes
local function initial(B, giv)
    local cand = {}
    for i = 1, B.N * B.N do cand[i] = lshift(1, B.size[B.reg[i]]) - 1 end
    for i = 1, B.N * B.N do
        local v = giv[i] or 0
        if v > 0 then
            local m = lshift(1, v - 1)
            if band(cand[i], m) == 0 then return nil end
            cand[i] = m
        end
    end
    return cand
end

-- propagate singles until nothing changes; false on contradiction
local function propagate(B, cand, done)
    local n = B.N * B.N
    local changed = true
    while changed do
        changed = false
        for i = 1, n do
            local m = cand[i]
            if m == 0 then return false end
            if not done[i] and POP[m] == 1 then
                done[i] = true
                changed = true
                local nm = bnot(m)
                for _, j in ipairs(B.hit[i][LOW[m]]) do
                    local o = cand[j]
                    local x = band(o, nm)
                    if x ~= o then
                        if x == 0 then return false end
                        cand[j] = x
                    end
                end
            end
        end
        -- hidden singles: a digit that fits only one cell of its region
        for k, list in pairs(B.cells) do
            for d = 1, B.size[k] do
                local bitd, where, cnt = lshift(1, d - 1), nil, 0
                for _, i in ipairs(list) do
                    if band(cand[i], bitd) ~= 0 then cnt = cnt + 1; where = i; if cnt > 1 then break end end
                end
                if cnt == 0 then return false end
                if cnt == 1 and cand[where] ~= bitd then cand[where] = bitd; changed = true end
            end
        end
    end
    return true
end

-- count solutions up to limit. opts: maxNodes, random (shuffle digit order), keep (return first solution)
function E.solve(B, giv, limit, opts)
    opts = opts or {}
    local n = B.N * B.N
    local cand = initial(B, giv)
    if not cand then return 0 end
    local nodes, found, sol = 0, 0, nil
    local maxNodes = opts.maxNodes or 200000
    local function rec(cand, done)
        nodes = nodes + 1
        if nodes > maxNodes then return true end
        if not propagate(B, cand, done) then return false end
        local best, bp = nil, 9
        for i = 1, n do
            local p = POP[cand[i]]
            if p > 1 and p < bp then best, bp = i, p if p == 2 then break end end
        end
        if not best then
            found = found + 1
            if not sol then sol = {} for i = 1, n do sol[i] = LOW[cand[i]] end end
            return found >= limit
        end
        local ds = {}
        for d = 1, 5 do if band(cand[best], lshift(1, d - 1)) ~= 0 then ds[#ds + 1] = d end end
        if opts.random then for a = #ds, 2, -1 do local b = math.random(a) ds[a], ds[b] = ds[b], ds[a] end end
        for _, d in ipairs(ds) do
            local c2, d2 = {}, {}
            for i = 1, n do c2[i] = cand[i]; d2[i] = done[i] end
            c2[best] = lshift(1, d - 1)
            if rec(c2, d2) then return true end
        end
        return false
    end
    rec(cand, {})
    return found, sol, nodes > maxNodes
end

-- solvable by plain deduction (singles and hidden singles), without guessing?
function E.logical(B, giv)
    local cand = initial(B, giv)
    if not cand or not propagate(B, cand, {}) then return false end
    for i = 1, B.N * B.N do if POP[cand[i]] ~= 1 then return false end end
    return true
end

-- random partition into regions of at most 5 cells, few singletons
local function partition(N)
    local reg, nreg = {}, 0
    local order = {}
    for i = 1, N * N do order[i] = i end
    for a = #order, 2, -1 do local b = math.random(a) order[a], order[b] = order[b], order[a] end
    local function nbrs(i)
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local t = {}
        if r > 1 then t[#t + 1] = i - N end
        if r < N then t[#t + 1] = i + N end
        if c > 1 then t[#t + 1] = i - 1 end
        if c < N then t[#t + 1] = i + 1 end
        return t
    end
    local size = {}
    for _, s in ipairs(order) do
        if not reg[s] then
            nreg = nreg + 1
            local x = math.random()
            local want = x < 0.45 and 5 or x < 0.75 and 4 or x < 0.92 and 3 or 2
            local members = { s }
            reg[s] = nreg
            while #members < want do
                local front = {}
                for _, m in ipairs(members) do for _, j in ipairs(nbrs(m)) do if not reg[j] then front[#front + 1] = j end end end
                if #front == 0 then break end
                local j = front[math.random(#front)]
                reg[j] = nreg
                members[#members + 1] = j
            end
            size[nreg] = #members
        end
    end
    -- fold singletons (and some pairs) into a neighbouring region that still has room
    for pass = 1, 2 do
        for i = 1, N * N do
            local k = reg[i]
            if size[k] == pass then
                local opts = {}
                for _, j in ipairs(nbrs(i)) do if reg[j] ~= k and size[reg[j]] + size[k] <= 5 then opts[#opts + 1] = reg[j] end end
                if #opts > 0 and (pass == 1 or math.random() < 0.5) then
                    local t = opts[math.random(#opts)]
                    for j = 1, N * N do if reg[j] == k then reg[j] = t end end
                    size[t] = size[t] + size[k]; size[k] = 0
                end
            end
        end
    end
    -- renumber 1..n
    local map, n = {}, 0
    for i = 1, N * N do
        if not map[reg[i]] then n = n + 1; map[reg[i]] = n end
        reg[i] = map[reg[i]]
    end
    return reg, n
end

-- a puzzle: regions, givens (0 = blank), answer. extra = fraction of cells to give back as easy clues.
-- budget: seconds for removing clues.
function E.generate(N, extra, budget)
    local clock = os.clock
    local t0 = clock()
    local B, sol
    for _ = 1, 200 do
        local reg = partition(N)
        B = E.prepare(N, reg)
        local f, s, cut = E.solve(B, {}, 1, { random = true, maxNodes = 4000 })
        if f == 1 and not cut then sol = s break end
    end
    if not sol then return nil end
    local giv = {}
    for i = 1, N * N do giv[i] = sol[i] end
    local order = {}
    for i = 1, N * N do order[i] = i end
    for a = #order, 2, -1 do local b = math.random(a) order[a], order[b] = order[b], order[a] end
    local removed = {}
    for _, i in ipairs(order) do
        if clock() - t0 > budget then break end
        local v = giv[i]
        giv[i] = 0
        if E.logical(B, giv) then removed[#removed + 1] = i else giv[i] = v end
    end
    -- easier levels: put some clues back
    local back = math.floor(N * N * (extra or 0))
    for a = #removed, 2, -1 do local b = math.random(a) removed[a], removed[b] = removed[b], removed[a] end
    for k = 1, math.min(back, #removed) do giv[removed[k]] = sol[removed[k]] end
    return B, giv, sol
end

return E
