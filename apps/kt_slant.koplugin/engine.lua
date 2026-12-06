-- Slant engine: N×N cells hold 1 = "\" or 2 = "/"; vertices (N+1)² may carry a clue 0..4
-- (how many lines touch that corner). The lines must never close a loop.
local E = {}

-- vertex index of corner (r, c), r and c from 0..N
local function V(N, r, c) return r * (N + 1) + c + 1 end
E.V = V

-- the two corners a cell's line joins
function E.ends(N, i, v)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    if v == 1 then return V(N, r, c), V(N, r + 1, c + 1) end
    return V(N, r, c + 1), V(N, r + 1, c)
end

-- union-find with undo (no path compression)
local function UF(n)
    local p, sz, hist = {}, {}, {}
    for i = 1, n do p[i], sz[i] = i, 1 end
    local u = {}
    function u.find(a) while p[a] ~= a do a = p[a] end return a end
    function u.union(a, b)
        a, b = u.find(a), u.find(b)
        if a == b then return false end
        if sz[a] < sz[b] then a, b = b, a end
        p[b] = a; sz[a] = sz[a] + sz[b]
        hist[#hist + 1] = b
        return true
    end
    function u.mark() return #hist end
    function u.undo(m)
        while #hist > m do
            local b = table.remove(hist)
            local a = p[b]
            sz[a] = sz[a] - sz[b]; p[b] = b
        end
    end
    return u
end

-- cells that touch corner (r, c)
local function cellsOf(N, r, c)
    local t = {}
    for dr = -1, 0 do for dc = -1, 0 do
        local rr, cc = r + dr, c + dc
        if rr >= 0 and rr < N and cc >= 0 and cc < N then t[#t + 1] = rr * N + cc + 1 end
    end end
    return t
end

-- count solutions (up to limit) of clues; returns count and the first solution
function E.solve(N, clue, limit)
    limit = limit or 2
    local NV = (N + 1) * (N + 1)
    local touch, room = {}, {}
    for v = 1, NV do touch[v] = 0; room[v] = 0 end
    for r = 0, N do for c = 0, N do room[V(N, r, c)] = #cellsOf(N, r, c) end end
    local uf = UF(NV)
    local g = {}
    local count, first = 0, nil
    local function ok(v)
        local k = clue[v]
        if not k then return true end
        return touch[v] <= k and touch[v] + room[v] >= k
    end
    -- the four corners of a cell
    local corners = {}
    for i = 1, N * N do
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        corners[i] = { V(N, r, c), V(N, r, c + 1), V(N, r + 1, c), V(N, r + 1, c + 1) }
    end
    local function rec(i)
        if count >= limit then return end
        if i > N * N then
            count = count + 1
            if not first then first = {} for k = 1, N * N do first[k] = g[k] end end
            return
        end
        local cs = corners[i]
        for k = 1, 4 do room[cs[k]] = room[cs[k]] - 1 end
        for v = 1, 2 do
            local a, b = E.ends(N, i, v)
            local m = uf.mark()
            if uf.union(a, b) then
                touch[a] = touch[a] + 1; touch[b] = touch[b] + 1
                if ok(cs[1]) and ok(cs[2]) and ok(cs[3]) and ok(cs[4]) then
                    g[i] = v
                    rec(i + 1)
                end
                touch[a] = touch[a] - 1; touch[b] = touch[b] - 1
                uf.undo(m)
            end
            if count >= limit then break end
        end
        for k = 1, 4 do room[cs[k]] = room[cs[k]] + 1 end
    end
    rec(1)
    return count, first
end

-- does the filled-in grid g (0 = empty) hold a loop? returns a set of cells on loops
function E.loops(N, g)
    local NV = (N + 1) * (N + 1)
    -- edges as adjacency; a cell is on a loop if removing it keeps its ends connected
    local adj = {}
    for v = 1, NV do adj[v] = {} end
    for i = 1, N * N do
        if g[i] ~= 0 then
            local a, b = E.ends(N, i, g[i])
            adj[a][#adj[a] + 1] = { b, i }; adj[b][#adj[b] + 1] = { a, i }
        end
    end
    local bad = {}
    local any = false
    for i = 1, N * N do
        if g[i] ~= 0 then
            local a, b = E.ends(N, i, g[i])
            local seen, stack = { [a] = true }, { a }
            local found = false
            while #stack > 0 and not found do
                local v = table.remove(stack)
                for _, e in ipairs(adj[v]) do
                    if e[2] ~= i and not seen[e[1]] then
                        if e[1] == b then found = true break end
                        seen[e[1]] = true; stack[#stack + 1] = e[1]
                    end
                end
            end
            if found then bad[i] = true; any = true end
        end
    end
    return any and bad or nil
end

-- how many lines touch each corner in grid g
function E.touches(N, g)
    local t = {}
    for v = 1, (N + 1) * (N + 1) do t[v] = 0 end
    for i = 1, N * N do
        if g[i] ~= 0 then
            local a, b = E.ends(N, i, g[i])
            t[a] = t[a] + 1; t[b] = t[b] + 1
        end
    end
    return t
end

local function shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
end

-- random loop-free filling, then strip clues while the answer stays unique
function E.generate(N)
    local NV = (N + 1) * (N + 1)
    local uf = UF(NV)
    local sol = {}
    local order = {}
    for i = 1, N * N do order[i] = i end
    shuffle(order)
    for _, i in ipairs(order) do
        local v = math.random(2)
        local a, b = E.ends(N, i, v)
        if not uf.union(a, b) then
            v = 3 - v
            a, b = E.ends(N, i, v)
            assert(uf.union(a, b), "both diagonals close a loop")
        end
        sol[i] = v
    end
    local t = E.touches(N, sol)
    local clue = {}
    for v = 1, NV do clue[v] = t[v] end
    local vs = {}
    for v = 1, NV do vs[v] = v end
    shuffle(vs)
    for _, v in ipairs(vs) do
        local keep = clue[v]
        clue[v] = nil
        if E.solve(N, clue, 2) ~= 1 then clue[v] = keep end
    end
    return clue, sol
end

return E
