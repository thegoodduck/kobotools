-- LITS engine. N×N grid cut into regions (region[i]); shade one tetromino per region so that all shaded
-- squares join up, no 2×2 is shaded, and two same-shaped tetrominoes (rotations/mirrors count as the same)
-- never touch side to side.
local E = {}

local function shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
end

-- the letter of a 4-cell shape given as {r,c} list
local function letter(cells)
    local minr, minc, maxr, maxc = 99, 99, -1, -1
    for _, p in ipairs(cells) do
        minr = math.min(minr, p[1]); minc = math.min(minc, p[2]); maxr = math.max(maxr, p[1]); maxc = math.max(maxc, p[2])
    end
    local h, w = maxr - minr + 1, maxc - minc + 1
    if h == 4 or w == 4 then return "I" end
    if h == 2 and w == 2 then return "O" end
    -- 3×2 or 2×3: T has a cell with 3 neighbours, S has two cells... count cells with 3 shape-neighbours
    local set = {}
    for _, p in ipairs(cells) do set[p[1] * 16 + p[2]] = true end
    local deg3, deg1 = 0, 0
    for _, p in ipairs(cells) do
        local d = 0
        for _, q in ipairs{ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do if set[(p[1] + q[1]) * 16 + p[2] + q[2]] then d = d + 1 end end
        if d == 3 then deg3 = deg3 + 1 elseif d == 1 then deg1 = deg1 + 1 end
    end
    if deg3 == 1 then return "T" end
    -- L: the long side has 3 in a line; S: no 3 in a line
    for _, p in ipairs(cells) do
        if (set[(p[1] + 1) * 16 + p[2]] and set[(p[1] + 2) * 16 + p[2]]) or (set[p[1] * 16 + p[2] + 1] and set[p[1] * 16 + p[2] + 2]) then return "L" end
    end
    return "S"
end
E.letter = letter

-- every connected 4-cell subset of a region (no O pieces: they are a 2×2)
local function placements(N, cells)
    local inR = {}
    for _, i in ipairs(cells) do inR[i] = true end
    local seen, out = {}, {}
    local function nbs(i)
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        local t = {}
        if r > 0 and inR[i - N] then t[#t + 1] = i - N end
        if r < N - 1 and inR[i + N] then t[#t + 1] = i + N end
        if c > 0 and inR[i - 1] then t[#t + 1] = i - 1 end
        if c < N - 1 and inR[i + 1] then t[#t + 1] = i + 1 end
        return t
    end
    local function grow(set)
        if #set == 4 then
            local s = {}
            for k, v in ipairs(set) do s[k] = v end
            table.sort(s)
            local key = table.concat(s, ",")
            if not seen[key] then
                seen[key] = true
                local rc = {}
                for k, v in ipairs(s) do rc[k] = { math.floor((v - 1) / N), (v - 1) % N } end
                local L = letter(rc)
                if L ~= "O" then out[#out + 1] = { cells = s, L = L } end
            end
            return
        end
        local inSet = {}
        for _, v in ipairs(set) do inSet[v] = true end
        for _, v in ipairs(set) do
            for _, j in ipairs(nbs(v)) do
                if not inSet[j] then set[#set + 1] = j; grow(set); set[#set] = nil end
            end
        end
    end
    for _, i in ipairs(cells) do grow({ i }) end
    return out
end
E.placements = placements

-- random regions of 4..maxSize cells
function E.regions(N, maxSize)
    for _ = 1, 200 do
        local reg = {}
        local nreg = 0
        local order = {}
        for i = 1, N * N do order[i] = i end
        shuffle(order)
        local function free(i) return not reg[i] end
        local function nbs(i)
            local r, c = math.floor((i - 1) / N), (i - 1) % N
            local t = {}
            if r > 0 then t[#t + 1] = i - N end
            if r < N - 1 then t[#t + 1] = i + N end
            if c > 0 then t[#t + 1] = i - 1 end
            if c < N - 1 then t[#t + 1] = i + 1 end
            return t
        end
        for _, s in ipairs(order) do
            if free(s) then
                nreg = nreg + 1
                reg[s] = nreg
                local size, target = 1, math.random(4, maxSize)
                local members = { s }
                while size < target do
                    local cand = {}
                    for _, m in ipairs(members) do for _, j in ipairs(nbs(m)) do if free(j) then cand[#cand + 1] = j end end end
                    if #cand == 0 then break end
                    local j = cand[math.random(#cand)]
                    reg[j] = nreg; members[#members + 1] = j; size = size + 1
                end
            end
        end
        -- merge regions smaller than 4 into a neighbour
        local sizes = {}
        for i = 1, N * N do sizes[reg[i]] = (sizes[reg[i]] or 0) + 1 end
        local changed = true
        while changed do
            changed = false
            for i = 1, N * N do
                if sizes[reg[i]] < 4 then
                    local best
                    for _, j in ipairs(nbs(i)) do if reg[j] ~= reg[i] and (not best or sizes[reg[j]] < sizes[best]) then best = reg[j] end end
                    if best then
                        local old = reg[i]
                        for k = 1, N * N do if reg[k] == old then reg[k] = best; sizes[best] = sizes[best] + 1 end end
                        sizes[old] = 0
                        changed = true
                    end
                end
            end
        end
        -- renumber 1..n
        local map, n = {}, 0
        for i = 1, N * N do if not map[reg[i]] then n = n + 1; map[reg[i]] = n end; reg[i] = map[reg[i]] end
        local ok = true
        local cnt = {}
        for i = 1, N * N do cnt[reg[i]] = (cnt[reg[i]] or 0) + 1 end
        for k = 1, n do if cnt[k] > maxSize + 3 then ok = false end end
        if ok then return reg, n end
    end
end

-- shaded squares one group (through "maybe" squares when given)
local function joined(N, g, maybe)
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
            if j and not seen[j] and (g[j] == 1 or (maybe and maybe[j])) then
                seen[j] = true; stack[#stack + 1] = j
                if g[j] == 1 then got = got + 1 end
            end
        end
    end
    return got == total
end
E.joined = joined

function E.blocks(N, g)
    local out = {}
    for r = 1, N - 1 do for c = 1, N - 1 do
        local i = (r - 1) * N + c
        if g[i] == 1 and g[i + 1] == 1 and g[i + N] == 1 and g[i + N + 1] == 1 then out[#out + 1] = i end
    end end
    return out
end

-- count solutions up to limit; returns count, first, second (each: cell → 1/0)
function E.solve(N, reg, nreg, limit, rand, budget)
    limit = limit or 2
    local cellsOf = {}
    for k = 1, nreg do cellsOf[k] = {} end
    for i = 1, N * N do local t = cellsOf[reg[i]]; t[#t + 1] = i end
    local P = {}
    for k = 1, nreg do
        P[k] = placements(N, cellsOf[k])
        if #P[k] == 0 then return 0 end
        if rand then shuffle(P[k]) end
    end
    local order = {}
    for k = 1, nreg do order[k] = k end
    table.sort(order, function(a, b) return #P[a] < #P[b] end)
    local g, L, placed = {}, {}, {}
    for i = 1, N * N do g[i] = 0 end
    local count, first, second, steps = 0, nil, nil, 0
    local function nbs(i)
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        return r > 0 and i - N, r < N - 1 and i + N, c > 0 and i - 1, c < N - 1 and i + 1
    end
    local function fits(p)
        for _, i in ipairs(p.cells) do
            local a, b, c, d = nbs(i)
            for _, j in ipairs{ a or 0, b or 0, c or 0, d or 0 } do
                if j > 0 and g[j] == 1 and reg[j] ~= reg[i] and L[j] == p.L then return false end
            end
        end
        return true
    end
    local function rec(n)
        if count >= limit then return end
        steps = steps + 1
        if budget and steps > budget then count = limit; return end
        if n > nreg then
            if joined(N, g) then
                count = count + 1
                local copy = {}
                for i = 1, N * N do copy[i] = g[i] end
                if not first then first = copy elseif not second then second = copy end
            end
            return
        end
        local k = order[n]
        placed[k] = true
        for _, p in ipairs(P[k]) do
            if fits(p) then
                for _, i in ipairs(p.cells) do g[i] = 1; L[i] = p.L end
                local ok = true
                -- 2×2 check around the new cells
                for _, i in ipairs(p.cells) do
                    local r, c = math.floor((i - 1) / N), (i - 1) % N
                    for dr = -1, 0 do for dc = -1, 0 do
                        local rr, cc = r + dr, c + dc
                        if rr >= 0 and cc >= 0 and rr < N - 1 and cc < N - 1 then
                            local a = rr * N + cc + 1
                            if g[a] == 1 and g[a + 1] == 1 and g[a + N] == 1 and g[a + N + 1] == 1 then ok = false end
                        end
                    end end
                end
                if ok then
                    -- shaded must still be able to join through regions not yet placed
                    local maybe = {}
                    for i = 1, N * N do if not placed[reg[i]] then maybe[i] = true end end
                    ok = joined(N, g, maybe)
                end
                if ok then rec(n + 1) end
                for _, i in ipairs(p.cells) do g[i] = 0; L[i] = nil end
                if count >= limit then break end
            end
        end
        placed[k] = nil
    end
    rec(1)
    return count, first, second
end

local BUDGET = 40000
-- is region k (cells with reg == k) still one connected piece of at least 4?
local function regionOK(N, reg, k)
    local start, total = nil, 0
    for i = 1, N * N do if reg[i] == k then total = total + 1; start = start or i end end
    if total < 4 then return false end
    local seen, stack, got = { [start] = true }, { start }, 1
    while #stack > 0 do
        local i = table.remove(stack)
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        local nb = { r > 0 and i - N, r < N - 1 and i + N, c > 0 and i - 1, c < N - 1 and i + 1 }
        for q = 1, 4 do
            local j = nb[q]
            if j and not seen[j] and reg[j] == k then seen[j] = true; stack[#stack + 1] = j; got = got + 1 end
        end
    end
    return got == total
end
function E.generate(N, maxSize)
    maxSize = maxSize or (N <= 6 and 6 or 5)
    for _ = 1, 300 do
        local reg, n = E.regions(N, maxSize)
        if reg then
            for _ = 1, 6 * N do
                local c, s1, s2 = E.solve(N, reg, n, 2, false, BUDGET)
                if c == 1 then return reg, n, s1 end
                if c == 0 or not s2 then break end
                -- move a square where the two answers differ into a neighbouring region
                local diff = {}
                for i = 1, N * N do if s1[i] ~= s2[i] then diff[#diff + 1] = i end end
                shuffle(diff)
                local moved = false
                for _, i in ipairs(diff) do
                    local r, cc = math.floor((i - 1) / N), (i - 1) % N
                    local nb = { r > 0 and i - N, r < N - 1 and i + N, cc > 0 and i - 1, cc < N - 1 and i + 1 }
                    shuffle(nb)
                    for _, j in ipairs(nb) do
                        if j and reg[j] ~= reg[i] then
                            local old = reg[i]
                            reg[i] = reg[j]
                            if regionOK(N, reg, old) then moved = true break end
                            reg[i] = old
                        end
                    end
                    if moved then break end
                end
                if not moved then break end
            end
        end
    end
end

return E
