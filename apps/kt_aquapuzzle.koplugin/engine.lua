-- Aquarium engine. The grid is split into tanks; water in a tank lies flat: if a square holds water, every
-- square of the same tank in that row and below holds water too. Numbers outside say how many squares
-- of each row and column hold water. A tank's state is its water level L: rows >= L are full.
local E = {}

local function nbrs(N, r, c)
    local t = {}
    if r > 1 then t[#t + 1] = { r - 1, c } end
    if r < N then t[#t + 1] = { r + 1, c } end
    if c > 1 then t[#t + 1] = { r, c - 1 } end
    if c < N then t[#t + 1] = { r, c + 1 } end
    return t
end

-- regions: reg[r][c] = id; returns info per tank: top, bottom row, and cells per row
function E.tanks(N, reg)
    local T = {}
    for r = 1, N do for c = 1, N do
        local k = reg[r][c]
        local t = T[k]
        if not t then t = { top = r, bot = r, rows = {} } T[k] = t end
        if r < t.top then t.top = r end
        if r > t.bot then t.bot = r end
        t.rows[r] = t.rows[r] or {}
        table.insert(t.rows[r], c)
    end end
    return T
end

-- count solutions (up to limit): choose a level per tank so row and column totals match
function E.count(N, reg, rowN, colN, limit, maxNodes)
    local T = E.tanks(N, reg)
    local order = {}
    for k in pairs(T) do order[#order + 1] = k end
    -- tanks top to bottom: rows fill up in order, so the row checks bite early
    table.sort(order, function(a, b) if T[a].bot ~= T[b].bot then return T[a].bot < T[b].bot end return a < b end)
    local rc, cc, rleft, cleft = {}, {}, {}, {}
    for i = 1, N do rc[i], cc[i], rleft[i], cleft[i] = 0, 0, 0, 0 end
    for _, t in pairs(T) do for r, cs in pairs(t.rows) do
        rleft[r] = rleft[r] + #cs
        for _, c in ipairs(cs) do cleft[c] = cleft[c] + 1 end
    end end
    local found, nodes, sol = 0, 0, nil
    local level = {}
    local function ok(t)
        for r in pairs(t.rows) do if rc[r] > rowN[r] or rc[r] + rleft[r] < rowN[r] then return false end end
        for _, cs in pairs(t.rows) do for _, c in ipairs(cs) do if cc[c] > colN[c] or cc[c] + cleft[c] < colN[c] then return false end end end
        return true
    end
    local function rec(i)
        nodes = nodes + 1
        if nodes > (maxNodes or 1e6) then return true end
        if i > #order then
            found = found + 1
            if not sol then sol = {} for k, v in pairs(level) do sol[k] = v end end
            return found >= limit
        end
        local k = order[i]
        local t = T[k]
        -- take this tank out of the "still possible" counts
        for r, cs in pairs(t.rows) do
            rleft[r] = rleft[r] - #cs
            for _, c in ipairs(cs) do cleft[c] = cleft[c] - 1 end
        end
        local stop = false
        for L = t.top, t.bot + 1 do
            for r, cs in pairs(t.rows) do if r >= L then
                rc[r] = rc[r] + #cs
                for _, c in ipairs(cs) do cc[c] = cc[c] + 1 end
            end end
            if ok(t) then
                level[k] = L
                if rec(i + 1) then stop = true end
            end
            for r, cs in pairs(t.rows) do if r >= L then
                rc[r] = rc[r] - #cs
                for _, c in ipairs(cs) do cc[c] = cc[c] - 1 end
            end end
            if stop then break end
        end
        for r, cs in pairs(t.rows) do
            rleft[r] = rleft[r] + #cs
            for _, c in ipairs(cs) do cleft[c] = cleft[c] + 1 end
        end
        return stop
    end
    rec(1)
    return found, sol, nodes > (maxNodes or 1e6)
end

local function partition(N, maxSize)
    local reg, n = {}, 0
    for r = 1, N do reg[r] = {} end
    local cells = {}
    for r = 1, N do for c = 1, N do cells[#cells + 1] = { r, c } end end
    for a = #cells, 2, -1 do local b = math.random(a) cells[a], cells[b] = cells[b], cells[a] end
    local size = {}
    for _, s in ipairs(cells) do
        if not reg[s[1]][s[2]] then
            n = n + 1
            local want = math.random(2, maxSize)
            local members = { s }
            reg[s[1]][s[2]] = n
            while #members < want do
                local front = {}
                for _, m in ipairs(members) do for _, q in ipairs(nbrs(N, m[1], m[2])) do if not reg[q[1]][q[2]] then front[#front + 1] = q end end end
                if #front == 0 then break end
                local q = front[math.random(#front)]
                reg[q[1]][q[2]] = n
                members[#members + 1] = q
            end
            size[n] = #members
        end
    end
    -- fold single squares into a neighbour
    for r = 1, N do for c = 1, N do
        local k = reg[r][c]
        if size[k] == 1 then
            local nb = nbrs(N, r, c)
            local q = nb[math.random(#nb)]
            local t = reg[q[1]][q[2]]
            reg[r][c] = t; size[t] = size[t] + 1; size[k] = 0
        end
    end end
    local map, m = {}, 0
    for r = 1, N do for c = 1, N do
        local k = reg[r][c]
        if not map[k] then m = m + 1 map[k] = m end
        reg[r][c] = map[k]
    end end
    return reg, m
end

-- a puzzle with exactly one answer: regions, row and column totals, the answer's levels
function E.generate(N, budget)
    local t0 = os.clock()
    local best
    local tries = 0
    while true do
        tries = tries + 1
        local reg = partition(N, N <= 6 and 5 or 6)
        local T = E.tanks(N, reg)
        local level = {}
        for k, t in pairs(T) do
            -- mostly partly filled tanks; some empty, some full
            local x = math.random()
            if x < 0.2 then level[k] = t.bot + 1 elseif x < 0.35 then level[k] = t.top
            else level[k] = math.random(t.top, t.bot + 1) end
        end
        local rowN, colN = {}, {}
        for i = 1, N do rowN[i], colN[i] = 0, 0 end
        for k, t in pairs(T) do for r, cs in pairs(t.rows) do if r >= level[k] then
            rowN[r] = rowN[r] + #cs
            for _, c in ipairs(cs) do colN[c] = colN[c] + 1 end
        end end end
        local f, _, cut = E.count(N, reg, rowN, colN, 2, 200000)
        if f == 1 and not cut then return { reg = reg, rowN = rowN, colN = colN, level = level, tries = tries } end
        if os.clock() - t0 > budget then return nil, tries end
    end
end

return E
