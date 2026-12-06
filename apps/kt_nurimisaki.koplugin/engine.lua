-- Nurimisaki: shade squares so the unshaded ones form one connected area with no 2×2 block. A circle marks an
-- unshaded square with exactly one unshaded neighbour (a cape); every such square has a circle. A number on a
-- circle counts the unshaded squares in the straight line from it into the area, itself included.
-- P = { N, circ = {[i] = n or 0 (0 = no number)} }; solution w[i] = 1 unshaded (white), 0 shaded
local E = {}
function E.solve(P, limit, budget)
    local N, circ = P.N, P.circ
    local NN = N * N
    local w = {}
    local count, sol, sol2, steps = 0, nil, nil, 0
    local function at(r, c) if r < 1 or r > N or c < 1 or c > N then return 0 end return w[(r - 1) * N + c] end
    -- once all four neighbours of (r, c) are known: capes exactly at circles, numbers right
    local function cellOK(r, c)
        local i = (r - 1) * N + c
        if w[i] ~= 1 then return true end
        local n = 0
        for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do if at(r + d[1], c + d[2]) == 1 then n = n + 1 end end
        if circ[i] then
            if n ~= 1 then return false end
        elseif n < 2 then return false end
        return true
    end
    -- a numbered circle: the run from it, once its whole line is known
    local function numOK(r, c, final)
        local i = (r - 1) * N + c
        local k = circ[i]
        if not k or k == 0 then return true end
        for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
            local v = at(r + d[1], c + d[2])
            if v == 1 then
                local len, rr, cc = 1, r + d[1], c + d[2]
                while at(rr, cc) == 1 do len = len + 1; rr, cc = rr + d[1], cc + d[2] end
                local nxt = at(rr, cc)
                if nxt == nil then return len <= k end -- still open
                return len == k
            end
        end
        return not final
    end
    local function connected()
        local start
        local total = 0
        for i = 1, NN do if w[i] == 1 then total = total + 1; start = start or i end end
        if not start then return false end
        local seen, n, st = { [start] = true }, 1, { start }
        while #st > 0 do
            local x = table.remove(st)
            local r, c = math.floor((x - 1) / N) + 1, (x - 1) % N + 1
            for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
                local p, q = r + d[1], c + d[2]
                if p >= 1 and p <= N and q >= 1 and q <= N then
                    local j = (p - 1) * N + q
                    if w[j] == 1 and not seen[j] then seen[j] = true; n = n + 1; st[#st + 1] = j end
                end
            end
        end
        return n == total
    end
    -- after finishing row r: every unshaded patch in rows 1..r must reach row r (or be the only one, and nothing below)
    local function frontierOK(r)
        local comp = {}
        local id = 0
        local reach = {}
        for i = 1, r * N do
            if w[i] == 1 and not comp[i] then
                id = id + 1
                local st = { i }
                comp[i] = id
                while #st > 0 do
                    local x = table.remove(st)
                    local rr, cc = math.floor((x - 1) / N) + 1, (x - 1) % N + 1
                    if rr == r then reach[id] = true end
                    for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
                        local p, q = rr + d[1], cc + d[2]
                        if p >= 1 and p <= r and q >= 1 and q <= N then
                            local j = (p - 1) * N + q
                            if w[j] == 1 and not comp[j] then comp[j] = id; st[#st + 1] = j end
                        end
                    end
                end
            end
        end
        for k = 1, id do if not reach[k] and id > 1 then return false end end
        -- a single closed patch is only fine if every square still to come is shaded: let the search find out
        return true, id, reach
    end
    local function rec(i)
        steps = steps + 1
        if budget and steps > budget then return true end
        if i > NN then
            for c = 1, N do if not cellOK(N, c) then return false end end
            for k = 1, NN do if circ[k] and not numOK(math.floor((k - 1) / N) + 1, (k - 1) % N + 1, true) then return false end end
            if not connected() then return false end
            count = count + 1
            local s = {}
            for k = 1, NN do s[k] = w[k] end
            if count == 1 then sol = s else sol2 = s end
            return count >= limit
        end
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        for _, val in ipairs(circ[i] and { 1 } or { 1, 0 }) do
            w[i] = val
            local ok = true
            -- no 2×2 unshaded
            if val == 1 and r > 1 and c > 1 and w[i - 1] == 1 and w[i - N] == 1 and w[i - N - 1] == 1 then ok = false end
            -- the square above has all its neighbours known now
            if ok and r > 1 and not cellOK(r - 1, c) then ok = false end
            if ok then
                -- numbers along this row and column that might now be decided or broken
                for k = 1, NN do
                    if circ[k] and circ[k] > 0 then
                        local kr, kc = math.floor((k - 1) / N) + 1, (k - 1) % N + 1
                        if (kr == r or kc == c) and k <= i + N and not numOK(kr, kc, false) then ok = false break end
                    end
                end
            end
            if ok and c == N and r > 1 then
                local fine, id, reach = frontierOK(r)
                if not fine then ok = false
                elseif id == 1 and not reach[1] then
                    -- the area is closed above: the rest must be all shaded, which a later check settles
                end
            end
            if ok then if rec(i + 1) then return true end end
        end
        w[i] = nil
        return false
    end
    rec(1)
    return count, sol, steps, sol2
end

-- a random unshaded area: grow a tree-like patch with no 2×2 block
local function randomArea(N)
    local NN = N * N
    local w = {}
    for i = 1, NN do w[i] = 0 end
    local function at(r, c) if r < 1 or r > N or c < 1 or c > N then return 0 end return w[(r - 1) * N + c] end
    local function makes2x2(r, c)
        for _, o in ipairs({ { 0, 0 }, { -1, 0 }, { 0, -1 }, { -1, -1 } }) do
            local a, b = r + o[1], c + o[2]
            local n = 0
            for _, d in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
                local p, q = a + d[1], b + d[2]
                if p == r and q == c then n = n + 1 elseif at(p, q) == 1 then n = n + 1 end
            end
            if n == 4 then return true end
        end
        return false
    end
    local r0, c0 = math.random(N), math.random(N)
    w[(r0 - 1) * N + c0] = 1
    local target = math.floor(NN * (0.5 + math.random() * 0.15))
    local size, fails = 1, 0
    while size < target and fails < 2000 do
        local i = math.random(NN)
        if w[i] == 0 then
            local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
            local nb = at(r - 1, c) + at(r + 1, c) + at(r, c - 1) + at(r, c + 1)
            if nb >= 1 and not makes2x2(r, c) then w[i] = 1; size = size + 1 else fails = fails + 1 end
        end
    end
    return w
end
E.randomArea = randomArea
function E.generate(N, budget)
    budget = budget or 400000
    for _ = 1, 80 do
        local w = randomArea(N)
        local circ, len = {}, {}
        for i = 1, N * N do
            if w[i] == 1 then
                local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
                local nbs = {}
                for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
                    local p, q = r + d[1], c + d[2]
                    if p >= 1 and p <= N and q >= 1 and q <= N and w[(p - 1) * N + q] == 1 then nbs[#nbs + 1] = d end
                end
                if #nbs == 1 then
                    local d = nbs[1]
                    local n, p, q = 1, r + d[1], c + d[2]
                    while p >= 1 and p <= N and q >= 1 and q <= N and w[(p - 1) * N + q] == 1 do n = n + 1; p, q = p + d[1], q + d[2] end
                    len[i] = n
                    circ[i] = n
                end
            end
        end
        local P = { N = N, circ = circ }
        local n, s1, steps = E.solve(P, 2, budget)
        if steps <= budget and n == 1 then
            -- drop numbers while the answer stays unique
            local list = {}
            for i in pairs(circ) do list[#list + 1] = i end
            for a = #list, 2, -1 do local b = math.random(a) list[a], list[b] = list[b], list[a] end
            for _, i in ipairs(list) do
                local x = circ[i]
                circ[i] = 0
                local m, _, st2 = E.solve(P, 2, budget)
                if st2 > budget or m ~= 1 then circ[i] = x end
            end
            P.sol = s1
            return P
        end
    end
end
return E
