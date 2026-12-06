-- Tapa engine. Grid N×N, cell i = (r-1)*N + c. A clue cell holds a list of run lengths: the shaded
-- runs among its 8 neighbours, read round the ring. Shaded cells form one orthogonal group, no 2×2.
local bit = require("bit")
local band, bor, lshift = bit.band, bit.bor, bit.lshift
local E = {}

-- ring order: NW N NE E SE S SW W (each next to the one before, cyclically)
local RING = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 }, { 1, 0 }, { 1, -1 }, { 0, -1 } }
E.RING = RING

-- runs of a ring mask, as a sorted key like "1,3"; 0 → "0"
local KEY = {}
for m = 0, 255 do
    local runs = {}
    if m == 255 then runs = { 8 }
    elseif m == 0 then runs = { 0 }
    else
        -- start just after an empty slot so runs do not wrap
        local s = 0
        while band(m, lshift(1, s)) ~= 0 do s = s + 1 end
        local len = 0
        for k = 1, 8 do
            local b = (s + k) % 8
            if band(m, lshift(1, b)) ~= 0 then len = len + 1
            elseif len > 0 then runs[#runs + 1] = len; len = 0 end
        end
        if len > 0 then runs[#runs + 1] = len end
    end
    table.sort(runs)
    KEY[m] = table.concat(runs, ",")
end
E.KEY = KEY
function E.key(list) local t = {} for i, v in ipairs(list) do t[i] = v end table.sort(t) return table.concat(t, ",") end

-- neighbours of cell i on the ring (nil when off the board)
local function ringCells(N, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local out = {}
    for k = 1, 8 do
        local rr, cc = r + RING[k][1], c + RING[k][2]
        out[k] = (rr >= 0 and rr < N and cc >= 0 and cc < N) and (rr * N + cc + 1) or false
    end
    return out
end
E.ringCells = ringCells

-- the clue a cell would show in grid g (1 = shaded)
function E.clueOf(N, g, i)
    local rc = ringCells(N, i)
    local m = 0
    for k = 1, 8 do if rc[k] and g[rc[k]] == 1 then m = bor(m, lshift(1, k - 1)) end end
    local out = {}
    for v in KEY[m]:gmatch("%d+") do out[#out + 1] = tonumber(v) end
    return out
end

-- are the shaded cells of g one orthogonal group? (cells with value 1; "through" may also pass value -1)
local function oneGroup(N, g, through)
    local start, total = nil, 0
    for i = 1, N * N do if g[i] == 1 then total = total + 1; start = start or i end end
    if total == 0 then return true end
    local seen, stack, got = { [start] = true }, { start }, 1
    while #stack > 0 do
        local i = table.remove(stack)
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        local nb = { r > 0 and i - N, r < N - 1 and i + N, c > 0 and i - 1, c < N - 1 and i + 1 }
        for k = 1, 4 do
            local j = nb[k]
            if j and not seen[j] and (g[j] == 1 or (through and g[j] == -1)) then
                seen[j] = true; stack[#stack + 1] = j
                if g[j] == 1 then got = got + 1 end
            end
        end
    end
    return got == total
end
E.oneGroup = oneGroup

-- a 2×2 of shaded cells anywhere? returns the top-left cells of each
function E.blocks(N, g)
    local out = {}
    for r = 1, N - 1 do for c = 1, N - 1 do
        local i = (r - 1) * N + c
        if g[i] == 1 and g[i + 1] == 1 and g[i + N] == 1 and g[i + N + 1] == 1 then out[#out + 1] = i end
    end end
    return out
end

-- count solutions (up to limit). clues: map cell → list of runs. Returns count and the first solution.
function E.solve(N, clues, limit)
    limit = limit or 2
    local g = {}
    for i = 1, N * N do g[i] = clues[i] and 0 or -1 end
    -- per clue: ring cells and the masks it allows
    local info = {}
    local watch = {} -- cell → clues whose ring holds it
    for i = 1, N * N do watch[i] = {} end
    for i, list in pairs(clues) do
        local rc = ringCells(N, i)
        local k = E.key(list)
        local fixed0 = 0
        for b = 1, 8 do if not rc[b] or clues[rc[b]] then fixed0 = bor(fixed0, lshift(1, b - 1)) end end
        local allowed = {}
        for m = 0, 255 do if KEY[m] == k and band(m, fixed0) == 0 then allowed[#allowed + 1] = m end end
        local inf = { rc = rc, allowed = allowed }
        info[#info + 1] = inf
        for b = 1, 8 do if rc[b] and not clues[rc[b]] then local w = watch[rc[b]]; w[#w + 1] = inf end end
    end
    for _, inf in ipairs(info) do if #inf.allowed == 0 then return 0 end end
    local function ok(inf)
        local K, V = 0, 0
        local rc = inf.rc
        for b = 1, 8 do
            local j = rc[b]
            local bitv = lshift(1, b - 1)
            if not j then K = bor(K, bitv)
            else
                local v = g[j]
                if v == 0 then K = bor(K, bitv)
                elseif v == 1 then K = bor(K, bitv); V = bor(V, bitv) end
            end
        end
        for _, m in ipairs(inf.allowed) do if band(m, K) == V then return true end end
        return false
    end
    local vars = {}
    for i = 1, N * N do if not clues[i] then vars[#vars + 1] = i end end
    local count, first = 0, nil
    local function no2x2(i)
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        for dr = -1, 0 do for dc = -1, 0 do
            local rr, cc = r + dr, c + dc
            if rr >= 0 and cc >= 0 and rr < N - 1 and cc < N - 1 then
                local a = rr * N + cc + 1
                if g[a] == 1 and g[a + 1] == 1 and g[a + N] == 1 and g[a + N + 1] == 1 then return false end
            end
        end end
        return true
    end
    local function rec(k)
        if count >= limit then return end
        if k > #vars then
            if oneGroup(N, g) then
                count = count + 1
                if not first then first = {} for i = 1, N * N do first[i] = g[i] end end
            end
            return
        end
        local i = vars[k]
        for v = 1, 0, -1 do
            g[i] = v
            local good = (v == 0 or no2x2(i))
            if good then for _, inf in ipairs(watch[i]) do if not ok(inf) then good = false break end end end
            -- at the end of each row, shaded cells must still be able to join up
            if good and (i % N == 0 or k == #vars) and not oneGroup(N, g, true) then good = false end
            if good then rec(k + 1) end
            if count >= limit then break end
        end
        g[i] = -1
    end
    rec(1)
    return count, first
end

local function shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
end

-- a random connected shaded wall with no 2×2
local function wall(N, frac)
    local g = {}
    for i = 1, N * N do g[i] = 0 end
    local function would2x2(i)
        g[i] = 1
        local bad = #E.blocks(N, g) > 0
        g[i] = 0
        return bad
    end
    local start = math.random(N * N)
    g[start] = 1
    local n = 1
    local target = math.floor(N * N * frac)
    while n < target do
        local cand = {}
        for i = 1, N * N do
            if g[i] == 0 then
                local r, c = math.floor((i - 1) / N), (i - 1) % N
                local adj = (r > 0 and g[i - N] == 1) or (r < N - 1 and g[i + N] == 1) or (c > 0 and g[i - 1] == 1) or (c < N - 1 and g[i + 1] == 1)
                if adj and not would2x2(i) then cand[#cand + 1] = i end
            end
        end
        if #cand == 0 then break end
        g[cand[math.random(#cand)]] = 1
        n = n + 1
    end
    return g
end

-- clues: map cell → runs; sol: 1/0 per cell
function E.generate(N)
    for _ = 1, 50 do
        local sol = wall(N, 0.55)
        local clues = {}
        local order = {}
        for i = 1, N * N do if sol[i] == 0 then clues[i] = E.clueOf(N, sol, i); order[#order + 1] = i end end
        if E.solve(N, clues, 2) == 1 then
            shuffle(order)
            -- empty-ring clues ("0") say little and look dull: try dropping them first
            table.sort(order, function(a, b) return (clues[a][1] == 0 and 0 or 1) < (clues[b][1] == 0 and 0 or 1) end)
            for _, i in ipairs(order) do
                local keep = clues[i]
                clues[i] = nil
                if E.solve(N, clues, 2) ~= 1 then clues[i] = keep end
            end
            return clues, sol
        end
    end
end

return E
