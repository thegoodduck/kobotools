-- Hidoku: numbers 1..N² form a path where each number touches the next, sideways or diagonally.
-- P = { N, given = {[cell] = number} }
local E = {}
local function rc(N, i) return math.floor((i - 1) / N) + 1, (i - 1) % N + 1 end
local function cheb(N, a, b)
    local ar, ac = rc(N, a)
    local br, bc = rc(N, b)
    return math.max(math.abs(ar - br), math.abs(ac - bc))
end
E.cheb = cheb
local function neighbours(N, i)
    local r, c = rc(N, i)
    local t = {}
    for dr = -1, 1 do for dc = -1, 1 do
        if dr ~= 0 or dc ~= 0 then
            local p, q = r + dr, c + dc
            if p >= 1 and p <= N and q >= 1 and q <= N then t[#t + 1] = (p - 1) * N + q end
        end
    end end
    return t
end
E.neighbours = neighbours
function E.solve(P, limit, budget)
    local N = P.N
    local NN = N * N
    local nb = {}
    for i = 1, NN do nb[i] = neighbours(N, i) end
    local posOf, numAt = {}, {}
    for i, k in pairs(P.given) do posOf[k] = i; numAt[i] = k end
    -- the next given number after each k
    local nextGiven = {}
    local ng
    for k = NN, 1, -1 do nextGiven[k] = ng; if posOf[k] then ng = k end end
    local used = {}
    for i in pairs(numAt) do used[i] = true end
    local cellOf = {}
    local count, sol, steps = 0, nil, 0
    local function rec(k, at)
        steps = steps + 1
        if budget and steps > budget then return true end
        if k > NN then
            count = count + 1
            if count == 1 then sol = {} for j = 1, NN do sol[cellOf[j]] = j end end
            return count >= limit
        end
        local function try(i)
            local g = nextGiven[k]
            if g and cheb(N, i, posOf[g]) > g - k then return false end
            cellOf[k] = i
            local wasUsed = used[i]
            used[i] = true
            local stop = rec(k + 1, i)
            if not wasUsed or posOf[k] ~= i then used[i] = wasUsed end
            return stop
        end
        if posOf[k] then
            if at and cheb(N, at, posOf[k]) ~= 1 then return false end
            return try(posOf[k])
        end
        local list = at and nb[at] or nil
        if not list then list = {} for i = 1, NN do list[i] = i end end
        for _, i in ipairs(list) do
            if not used[i] then
                -- a free square with no free or matching neighbour left is a dead end: skip obvious traps
                if try(i) then return true end
            end
        end
        return false
    end
    rec(1, nil)
    return count, sol, steps
end
-- a random path through every square, moving like a king (Warnsdorff's rule with random ties)
local function randomPath(N)
    local NN = N * N
    for _ = 1, 200 do
        local seen, path = {}, {}
        local cur = math.random(NN)
        seen[cur] = true; path[1] = cur
        local ok = true
        for _ = 2, NN do
            local best, bd = {}, nil
            for _, j in ipairs(neighbours(N, cur)) do
                if not seen[j] then
                    local d = 0
                    for _, x in ipairs(neighbours(N, j)) do if not seen[x] then d = d + 1 end end
                    if not bd or d < bd then best, bd = { j }, d elseif d == bd then best[#best + 1] = j end
                end
            end
            if #best == 0 then ok = false break end
            cur = best[math.random(#best)]
            seen[cur] = true; path[#path + 1] = cur
        end
        if ok then return path end
    end
end
function E.generate(N, budget)
    budget = budget or 200000
    local NN = N * N
    for _ = 1, 20 do
        local path = randomPath(N)
        if path then
            local given = {}
            for k, i in ipairs(path) do given[i] = k end
            local P = { N = N, given = given }
            -- take numbers away while the answer stays unique; 1 and the last stay
            local order = {}
            for k = 2, NN - 1 do order[#order + 1] = k end
            for a = #order, 2, -1 do local b = math.random(a) order[a], order[b] = order[b], order[a] end
            for _, k in ipairs(order) do
                local i = path[k]
                given[i] = nil
                local n, _, steps = E.solve(P, 2, budget)
                if steps > budget or n ~= 1 then given[i] = k end
            end
            local sol = {}
            for k, i in ipairs(path) do sol[i] = k end
            P.sol = sol
            return P
        end
    end
end
return E
