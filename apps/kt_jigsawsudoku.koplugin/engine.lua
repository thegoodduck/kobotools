-- Jigsaw sudoku engine: an N×N grid (N = 6 or 9) split into N irregular regions of N squares; every row,
-- column and region holds 1..N once. Region maker, solution counter, deduction check, puzzle generator.
local bit = require("bit")
local band, bnot, lshift = bit.band, bit.bnot, bit.lshift
local E = {}

local POP, LOW = {}, {}
for m = 0, 511 do
    local n, x = 0, m
    while x > 0 do n = n + x % 2; x = math.floor(x / 2) end
    POP[m] = n
    for d = 1, 9 do if band(m, lshift(1, d - 1)) ~= 0 then LOW[m] = d break end end
end

local function boxes(N)
    local bh, bw = N == 9 and 3 or 2, 3
    local reg = {}
    for i = 1, N * N do
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        reg[i] = math.floor(r / bh) * (N / bw) + math.floor(c / bw) + 1
    end
    return reg
end

local function nbrs(N, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local t = {}
    if r > 0 then t[#t + 1] = i - N end
    if r < N - 1 then t[#t + 1] = i + N end
    if c > 0 then t[#t + 1] = i - 1 end
    if c < N - 1 then t[#t + 1] = i + 1 end
    return t
end
local function connected(N, reg, k)
    local start, total = nil, 0
    for i = 1, N * N do if reg[i] == k then total = total + 1; start = start or i end end
    if not start then return false end
    local seen, stack, n = { [start] = true }, { start }, 1
    while #stack > 0 do
        local i = table.remove(stack)
        for _, j in ipairs(nbrs(N, i)) do
            if reg[j] == k and not seen[j] then seen[j] = true; n = n + 1; stack[#stack + 1] = j end
        end
    end
    return n == total
end
-- start from the usual boxes and trade squares across borders, keeping every region in one piece
local function regions1(N, swaps)
    local reg = boxes(N)
    local done, tries = 0, 0
    while done < swaps and tries < swaps * 40 do
        tries = tries + 1
        local a = math.random(N * N)
        local A = reg[a]
        local nb = nbrs(N, a)
        local b0 = nb[math.random(#nb)]
        local B = reg[b0]
        if B ~= A then
            -- give a to B, and take back some square of B that touches A (not a's neighbour b0 necessarily)
            local cands = {}
            for i = 1, N * N do
                if reg[i] == B and i ~= b0 then
                    for _, j in ipairs(nbrs(N, i)) do if reg[j] == A and j ~= a then cands[#cands + 1] = i break end end
                end
            end
            if #cands > 0 then
                local b = cands[math.random(#cands)]
                reg[a], reg[b] = B, A
                if connected(N, reg, A) and connected(N, reg, B) then done = done + 1
                else reg[a], reg[b] = A, B end
            end
        end
    end
    return reg
end

-- no region may be a whole row or column (it would add nothing)
function E.regions(N, swaps)
    for _ = 1, 50 do
        local reg = regions1(N, swaps)
        local ok = true
        for k = 1, N do
            local rows, cols = {}, {}
            local nr, nc = 0, 0
            for i = 1, N * N do
                if reg[i] == k then
                    local r, c = math.floor((i - 1) / N), (i - 1) % N
                    if not rows[r] then rows[r] = true; nr = nr + 1 end
                    if not cols[c] then cols[c] = true; nc = nc + 1 end
                end
            end
            if nr == 1 or nc == 1 then ok = false break end
        end
        if ok then return reg end
    end
    return regions1(N, swaps)
end

function E.prepare(N, reg)
    local units = {}
    for r = 0, N - 1 do local u = {} for c = 1, N do u[#u + 1] = r * N + c end units[#units + 1] = u end
    for c = 1, N do local u = {} for r = 0, N - 1 do u[#u + 1] = r * N + c end units[#units + 1] = u end
    local byReg = {}
    for i = 1, N * N do byReg[reg[i]] = byReg[reg[i]] or {}; table.insert(byReg[reg[i]], i) end
    for k = 1, N do units[#units + 1] = byReg[k] end
    local peers = {}
    for i = 1, N * N do
        local set = {}
        for _, u in ipairs(units) do
            local has = false
            for _, j in ipairs(u) do if j == i then has = true break end end
            if has then for _, j in ipairs(u) do if j ~= i then set[j] = true end end end
        end
        local list = {}
        for j in pairs(set) do list[#list + 1] = j end
        peers[i] = list
    end
    return { N = N, reg = reg, units = units, peers = peers, full = lshift(1, N) - 1 }
end

local function initial(B, giv)
    local cand = {}
    for i = 1, B.N * B.N do cand[i] = B.full end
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
local function propagate(B, cand, done)
    local n, N = B.N * B.N, B.N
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
                for _, j in ipairs(B.peers[i]) do
                    local o = cand[j]
                    local x = band(o, nm)
                    if x ~= o then
                        if x == 0 then return false end
                        cand[j] = x
                    end
                end
            end
        end
        for _, u in ipairs(B.units) do
            for d = 1, N do
                local bd, where, cnt = lshift(1, d - 1), nil, 0
                for _, i in ipairs(u) do
                    if band(cand[i], bd) ~= 0 then cnt = cnt + 1; where = i; if cnt > 1 then break end end
                end
                if cnt == 0 then return false end
                if cnt == 1 and cand[where] ~= bd then cand[where] = bd; changed = true end
            end
        end
    end
    return true
end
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
        local best, bp = nil, 99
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
        for d = 1, B.N do if band(cand[best], lshift(1, d - 1)) ~= 0 then ds[#ds + 1] = d end end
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
function E.logical(B, giv)
    local cand = initial(B, giv)
    if not cand or not propagate(B, cand, {}) then return false end
    for i = 1, B.N * B.N do if POP[cand[i]] ~= 1 then return false end end
    return true
end

-- logicOnly: keep every puzzle solvable by singles and hidden singles; extra: fraction of cells given back
function E.generate(N, logicOnly, extra, budget)
    local t0 = os.clock()
    local B, sol
    for _ = 1, 50 do
        B = E.prepare(N, E.regions(N, N * N))
        local f, s, cut = E.solve(B, {}, 1, { random = true, maxNodes = 20000 })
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
        if os.clock() - t0 > budget then break end
        local v = giv[i]
        giv[i] = 0
        local ok
        if logicOnly then ok = E.logical(B, giv)
        else
            local f, _, cut = E.solve(B, giv, 2, { maxNodes = 30000 })
            ok = f == 1 and not cut
        end
        if ok then removed[#removed + 1] = i else giv[i] = v end
    end
    local back = math.floor(N * N * (extra or 0))
    for a = #removed, 2, -1 do local b = math.random(a) removed[a], removed[b] = removed[b], removed[a] end
    for k = 1, math.min(back, #removed) do giv[removed[k]] = sol[removed[k]] end
    return B, giv, sol
end

return E
