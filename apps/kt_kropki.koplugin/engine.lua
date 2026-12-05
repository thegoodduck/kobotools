-- Kropki engine: an N×N Latin square (each row and column holds 1..N once). Between two side-by-side squares a
-- white dot means the numbers are consecutive, a black dot that one is double the other, no dot: neither.
-- (1 and 2 are both, so they get either dot.) All dots are shown. A few given numbers make the answer unique.
local bit = require("bit")
local band, bor, bnot, lshift = bit.band, bit.bor, bit.bnot, bit.lshift
local E = {}

local POP, LOW = {}, {}
for m = 0, 1023 do
    local n, x = 0, m
    while x > 0 do n = n + x % 2; x = math.floor(x / 2) end
    POP[m] = n
    for d = 1, 10 do if band(m, lshift(1, d - 1)) ~= 0 then LOW[m] = d break end end
end
local function rel(a, b) -- 1 white, 2 black, 3 both (1,2), 0 none
    local w = math.abs(a - b) == 1
    local k = a == 2 * b or b == 2 * a
    return (w and 1 or 0) + (k and 2 or 0)
end
local function fits(dot, a, b)
    local r = rel(a, b)
    if dot == 0 then return r == 0 end
    return band(r, dot) ~= 0
end
E.rel = rel
E.fits = fits

-- P = { N, h[r][c] dot between (r,c) and (r,c+1), v[r][c] dot between (r,c) and (r+1,c), giv[i] }
-- count solutions up to limit
function E.solve(P, limit, opts)
    opts = opts or {}
    local N = P.N
    local n = N * N
    local full = lshift(1, N) - 1
    -- compatible masks: allowed[dot][a] = mask of b values that fit
    local allowed = { [0] = {}, {}, {} }
    for dot = 0, 2 do for a = 1, N do
        local m = 0
        for b = 1, N do if a ~= b and fits(dot, a, b) then m = bor(m, lshift(1, b - 1)) end end
        allowed[dot][a] = m
    end end
    local nb = {}
    for i = 1, n do
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local t = {}
        if c < N then t[#t + 1] = { i + 1, P.h[r][c] } end
        if c > 1 then t[#t + 1] = { i - 1, P.h[r][c - 1] } end
        if r < N then t[#t + 1] = { i + N, P.v[r][c] } end
        if r > 1 then t[#t + 1] = { i - N, P.v[r - 1][c] } end
        nb[i] = t
    end
    local peers = {}
    for i = 1, n do
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        local t = {}
        for k = 0, N - 1 do
            if k ~= c then t[#t + 1] = r * N + k + 1 end
            if k ~= r then t[#t + 1] = k * N + c + 1 end
        end
        peers[i] = t
    end
    local cand = {}
    for i = 1, n do cand[i] = full end
    local nodes, found, sol = 0, 0, nil
    local maxNodes = opts.maxNodes or 300000
    -- assign v at i: remove v from peers, restrict dot neighbours; false on a wipe-out
    local function assign(cand, i, v, queue)
        cand[i] = lshift(1, v - 1)
        local nm = bnot(cand[i])
        for _, j in ipairs(peers[i]) do
            local o = cand[j]
            local x = band(o, nm)
            if x ~= o then
                if x == 0 then return false end
                cand[j] = x
                if POP[x] == 1 then queue[#queue + 1] = j end
            end
        end
        for _, e in ipairs(nb[i]) do
            local j = e[1]
            local o = cand[j]
            local x = band(o, allowed[e[2]][v])
            if x ~= o then
                if x == 0 then return false end
                cand[j] = x
                if POP[x] == 1 then queue[#queue + 1] = j end
            end
        end
        return true
    end
    local function settle(cand, done, queue)
        while #queue > 0 do
            local i = table.remove(queue)
            if not done[i] then
                done[i] = true
                if not assign(cand, i, LOW[cand[i]], queue) then return false end
            end
        end
        -- hidden singles in rows and columns
        for u = 0, N - 1 do
            for d = 1, N do
                local bd = lshift(1, d - 1)
                for kind = 1, 2 do
                    local cnt, where = 0, nil
                    for k = 0, N - 1 do
                        local i = kind == 1 and (u * N + k + 1) or (k * N + u + 1)
                        if band(cand[i], bd) ~= 0 then cnt = cnt + 1; where = i end
                    end
                    if cnt == 0 then return false end
                    if cnt == 1 and not done[where] then
                        cand[where] = bd
                        queue[#queue + 1] = where
                        return settle(cand, done, queue)
                    end
                end
            end
        end
        return true
    end
    local function rec(cand, done, queue)
        nodes = nodes + 1
        if nodes > maxNodes then return true end
        if not settle(cand, done, queue) then return false end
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
        for d = 1, N do if band(cand[best], lshift(1, d - 1)) ~= 0 then ds[#ds + 1] = d end end
        if opts.random then for a = #ds, 2, -1 do local b = math.random(a) ds[a], ds[b] = ds[b], ds[a] end end
        for _, d in ipairs(ds) do
            local c2, d2 = {}, {}
            for i = 1, n do c2[i] = cand[i]; d2[i] = done[i] end
            c2[best] = lshift(1, d - 1)
            if rec(c2, d2, { best }) then return true end
        end
        return false
    end
    local queue = {}
    for i = 1, n do
        local g = P.giv and P.giv[i] or 0
        if g > 0 then
            if band(cand[i], lshift(1, g - 1)) == 0 then return 0 end
            cand[i] = lshift(1, g - 1)
            queue[#queue + 1] = i
        end
    end
    rec(cand, {}, queue)
    return found, sol, nodes > maxNodes
end

-- dots of a filled grid (1-2 pairs get a random colour)
local function dotsOf(N, g)
    local h, v = {}, {}
    for r = 1, N do
        h[r], v[r] = {}, {}
        for c = 1, N do
            local a = g[(r - 1) * N + c]
            if c < N then local x = rel(a, g[(r - 1) * N + c + 1]) if x == 3 then x = math.random(2) end h[r][c] = x end
            if r < N then local x = rel(a, g[r * N + c]) if x == 3 then x = math.random(2) end v[r][c] = x end
        end
    end
    return h, v
end

function E.generate(N, budget)
    local t0 = os.clock()
    while true do
        -- a random Latin square: fill square by square with shuffled numbers, backtracking
        local function sh(t) for x = #t, 2, -1 do local y = math.random(x) t[x], t[y] = t[y], t[x] end end
        local g = {}
        local steps = 0
        local function fill(i)
            if i > N * N then return true end
            steps = steps + 1
            if steps > 20000 then return false end
            local r, c = math.floor((i - 1) / N), (i - 1) % N
            local ds = {}
            for d = 1, N do ds[d] = d end
            sh(ds)
            for _, d in ipairs(ds) do
                local ok = true
                for k = 0, c - 1 do if g[r * N + k + 1] == d then ok = false break end end
                if ok then for k = 0, r - 1 do if g[k * N + c + 1] == d then ok = false break end end end
                if ok then
                    g[i] = d
                    if fill(i + 1) then return true end
                    g[i] = nil
                end
            end
            return false
        end
        if fill(1) then
        -- mix it further with random intercalate-free swaps: re-solve from a few random givens
        local h, v = dotsOf(N, g)
        local P = { N = N, h = h, v = v, giv = {} }
        for i = 1, N * N do P.giv[i] = 0 end
        local f, sol, cut = E.solve(P, 2, { maxNodes = 50000 })
        if not cut and f >= 1 then
            -- add givens from the answer until it is unique
            local order = {}
            for i = 1, N * N do order[i] = i end
            sh(order)
            local k = 0
            while f > 1 and k < #order do
                k = k + 1
                P.giv[order[k]] = g[order[k]]
                f, _, cut = E.solve(P, 2, { maxNodes = 50000 })
                if cut then break end
            end
            if f == 1 and not cut then
                -- then drop any given that isn't needed
                for _, i in ipairs(order) do
                    if P.giv[i] > 0 then
                        local keep = P.giv[i]
                        P.giv[i] = 0
                        local f2, _, c2 = E.solve(P, 2, { maxNodes = 50000 })
                        if f2 ~= 1 or c2 then P.giv[i] = keep end
                    end
                end
                P.sol = g
                return P
            end
        end
        end
        if os.clock() - t0 > budget then return nil end
    end
end

return E
