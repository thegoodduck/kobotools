-- Yajilin: shade some squares (never two side by side); every other square that isn't a clue is visited by one loop.
-- A clue { d = 1..4 (up, right, down, left), n } counts the shaded squares from it to the edge in that direction.
local E = {}
local DR = { -1, 0, 1, 0 }
local DC = { 0, 1, 0, -1 }
E.DR, E.DC = DR, DC
function E.ray(N, i, d)
    local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
    local t = {}
    r, c = r + DR[d], c + DC[d]
    while r >= 1 and r <= N and c >= 1 and c <= N do t[#t + 1] = (r - 1) * N + c; r, c = r + DR[d], c + DC[d] end
    return t
end
-- count solutions (to limit). P = { N, clue = { [i] = {d, n} } }. returns count, sol (shade, h, v), steps, sol2
function E.solve(P, limit, budget)
    local N, clue = P.N, P.clue
    local NN = N * N
    local shade, h, v = {}, {}, {}
    local parent = {}
    for i = 1, NN do parent[i] = i end
    local trail = {}
    local function find(x) while parent[x] ~= x do x = parent[x] end return x end
    local function union(a, b)
        a, b = find(a), find(b)
        if a == b then return false end
        parent[a] = b; trail[#trail + 1] = a
        return true
    end
    local function undoTo(n) while #trail > n do local a = table.remove(trail) parent[a] = a end end
    -- clue rays
    local watch = {}
    local cnt, rem = {}, {}
    for i, q in pairs(clue) do
        local ray = E.ray(N, i, q.d)
        cnt[i], rem[i] = 0, #ray
        for _, j in ipairs(ray) do watch[j] = watch[j] or {}; table.insert(watch[j], i) end
    end
    local function feasible(k)
        local q = clue[k]
        return cnt[k] <= q.n and cnt[k] + math.ceil(rem[k] / 2) >= q.n
    end
    local function decide(i, sh)
        local ok = true
        for _, k in ipairs(watch[i] or {}) do
            rem[k] = rem[k] - 1
            if sh then cnt[k] = cnt[k] + 1 end
            if not feasible(k) then ok = false end
        end
        return ok
    end
    local function undecide(i, sh)
        for _, k in ipairs(watch[i] or {}) do
            rem[k] = rem[k] + 1
            if sh then cnt[k] = cnt[k] - 1 end
        end
    end
    local count, sol, sol2, steps = 0, nil, nil, 0
    local closed = false
    local function snapshot()
        local s = { shade = {}, h = {}, v = {} }
        for i = 1, NN do s.shade[i] = shade[i] and 1 or 0; s.h[i] = h[i] or 0; s.v[i] = v[i] or 0 end
        return s
    end
    local function rec(i)
        steps = steps + 1
        if budget and steps > budget then return true end
        if i > NN then
            if not closed then return false end
            count = count + 1
            if count == 1 then sol = snapshot() else sol2 = snapshot() end
            return count >= limit
        end
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local up = r > 1 and v[i - N] or 0
        local left = c > 1 and h[i - 1] or 0
        if clue[i] then
            if up == 1 or left == 1 then return false end
            h[i], v[i] = 0, 0
            -- a clue square is never shaded: it counts as unshaded in other clues' rays
            if decide(i, false) then if rec(i + 1) then return true end end
            undecide(i, false)
            h[i], v[i] = nil, nil
            return false
        end
        -- shaded?
        if up == 0 and left == 0 and not (c > 1 and shade[i - 1]) and not (r > 1 and shade[i - N]) then
            shade[i] = true; h[i], v[i] = 0, 0
            if decide(i, true) then if rec(i + 1) then return true end end
            undecide(i, true)
            shade[i], h[i], v[i] = nil, nil, nil
        end
        if closed then return false end
        -- on the loop
        if decide(i, false) then
            for right = 0, (c < N and not clue[i + 1]) and 1 or 0 do
                for down = 0, (r < N and not clue[i + N]) and 1 or 0 do
                    if up + left + right + down == 2 then
                        local mark = #trail
                        local ok, closes = true, false
                        if up == 1 and not union(i, i - N) then closes = true end
                        if left == 1 and not union(i, i - 1) then if closes then ok = false else closes = true end end
                        if ok and closes then
                            -- the loop closes here: it must hold every loop square so far, and nothing may hang below
                            if right == 1 or down == 1 then ok = false end
                            if ok then
                                local root = find(i)
                                for j = 1, i do if not shade[j] and not clue[j] and find(j) ~= root then ok = false break end end
                                for j = math.max(1, i - N + 1), i - 1 do if v[j] == 1 then ok = false break end end
                            end
                        end
                        if ok then
                            h[i], v[i] = right, down
                            if closes then closed = true end
                            if rec(i + 1) then return true end
                            if closes then closed = false end
                            h[i], v[i] = nil, nil
                        end
                        undoTo(mark)
                    end
                end
            end
        end
        undecide(i, false)
        return false
    end
    rec(1)
    return count, sol, steps, sol2
end

-- a random loop: the boundary of a random simply connected patch of the squares between cell centres
local function randomLoop(N)
    local M = N - 1
    local function key(a, b) return a * 64 + b end
    local reg = {}
    local function loopOf(region)
        -- edges between centres: horizontal (r,c)-(r,c+1) and vertical; count square sides
        local eh, ev = {}, {}
        for k in pairs(region) do
            local a, b = math.floor(k / 64), k % 64 -- square with top-left centre (a, b)
            local function tog(t, x) t[x] = not t[x] or nil end
            tog(eh, key(a, b)); tog(eh, key(a + 1, b)); tog(ev, key(a, b)); tog(ev, key(a, b + 1))
        end
        local deg = {}
        local n = 0
        for k in pairs(eh) do local a, b = math.floor(k / 64), k % 64 deg[key(a, b)] = (deg[key(a, b)] or 0) + 1; deg[key(a, b + 1)] = (deg[key(a, b + 1)] or 0) + 1; n = n + 1 end
        for k in pairs(ev) do local a, b = math.floor(k / 64), k % 64 deg[key(a, b)] = (deg[key(a, b)] or 0) + 1; deg[key(a + 1, b)] = (deg[key(a + 1, b)] or 0) + 1; n = n + 1 end
        local nodes = 0
        for _, d in pairs(deg) do if d ~= 2 then return nil end nodes = nodes + 1 end
        -- one cycle: as many nodes as edges and connected (walk it)
        if nodes ~= n then return nil end
        local start = next(deg)
        local seen, cnt = { [start] = true }, 1
        local stack = { start }
        while #stack > 0 do
            local x = table.remove(stack)
            local a, b = math.floor(x / 64), x % 64
            local nb = {}
            if eh[key(a, b)] then nb[#nb + 1] = key(a, b + 1) end
            if b > 1 and eh[key(a, b - 1)] then nb[#nb + 1] = key(a, b - 1) end
            if ev[key(a, b)] then nb[#nb + 1] = key(a + 1, b) end
            if a > 1 and ev[key(a - 1, b)] then nb[#nb + 1] = key(a - 1, b) end
            for _, y in ipairs(nb) do if not seen[y] then seen[y] = true; cnt = cnt + 1; stack[#stack + 1] = y end end
        end
        if cnt ~= nodes then return nil end
        return eh, ev, deg, n
    end
    local a, b = math.random(M), math.random(M)
    reg[key(a, b)] = true
    local target = math.floor(M * M * (0.35 + math.random() * 0.3))
    local size = 1
    local fails = 0
    while size < target and fails < 400 do
        -- candidates next to the patch; prefer the ones that lengthen the loop
        local cands = {}
        for k in pairs(reg) do
            local x, y = math.floor(k / 64), k % 64
            for d = 1, 4 do
                local p, q = x + DR[d], y + DC[d]
                if p >= 1 and p <= M and q >= 1 and q <= M and not reg[key(p, q)] then cands[#cands + 1] = key(p, q) end
            end
        end
        if #cands == 0 then break end
        local best, bl
        for _ = 1, 6 do
            local k = cands[math.random(#cands)]
            reg[k] = true
            local eh, _, _, n = loopOf(reg)
            reg[k] = nil
            if eh and (not bl or n > bl) then best, bl = k, n end
        end
        if best then reg[best] = true; size = size + 1 else fails = fails + 1 end
    end
    local eh, ev = loopOf(reg)
    -- to cell indexes
    local h, v, on = {}, {}, {}
    for k in pairs(eh) do local x, y = math.floor(k / 64), k % 64 local i = (x - 1) * N + y h[i] = 1; on[i] = true; on[i + 1] = true end
    for k in pairs(ev) do local x, y = math.floor(k / 64), k % 64 local i = (x - 1) * N + y v[i] = 1; on[i] = true; on[i + N] = true end
    return h, v, on
end
E.randomLoop = randomLoop

function E.generate(N, budget)
    budget = budget or 300000
    for _ = 1, 60 do
        local h, v, on = randomLoop(N)
        local NN = N * N
        local nOn = 0
        for _ in pairs(on) do nOn = nOn + 1 end
        if nOn >= NN * 0.45 then
            -- shade what we can of the rest, the others become clues
            local rest = {}
            for i = 1, NN do if not on[i] then rest[#rest + 1] = i end end
            for k = #rest, 2, -1 do local j = math.random(k) rest[k], rest[j] = rest[j], rest[k] end
            local shade = {}
            for _, i in ipairs(rest) do
                local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
                local ok = true
                for d = 1, 4 do
                    local p, q = r + DR[d], c + DC[d]
                    if p >= 1 and p <= N and q >= 1 and q <= N and shade[(p - 1) * N + q] then ok = false end
                end
                if ok then shade[i] = true end
            end
            local clue = {}
            local function setClue(i)
                local dirs = {}
                for d = 1, 4 do if #E.ray(N, i, d) > 0 then dirs[#dirs + 1] = d end end
                clue[i] = { d = dirs[math.random(#dirs)] }
            end
            for _, i in ipairs(rest) do if not shade[i] then setClue(i) end end
            -- every puzzle needs some clues; turn a few shaded squares into clues if there are none
            local nc = 0
            for _ in pairs(clue) do nc = nc + 1 end
            local function recount()
                for i, q in pairs(clue) do
                    local n = 0
                    for _, j in ipairs(E.ray(N, i, q.d)) do if shade[j] then n = n + 1 end end
                    q.n = n
                end
            end
            while nc < 2 do
                local list = {}
                for i in pairs(shade) do list[#list + 1] = i end
                if #list == 0 then break end
                local i = list[math.random(#list)]
                shade[i] = nil; setClue(i); nc = nc + 1
            end
            recount()
            local P = { N = N, clue = clue }
            for _ = 1, 40 do
                local n, s1, steps, s2 = E.solve(P, 2, budget)
                if steps > budget or n == 0 then break end
                if n == 1 then
                    P.shade, P.h, P.v = s1.shade, s1.h, s1.v
                    return P
                end
                -- pick the other answer and make a difference visible
                local other = s2
                local same = true
                for i = 1, NN do if (other.shade[i] == 1) ~= (shade[i] == true) or other.h[i] ~= (h[i] or 0) or other.v[i] ~= (v[i] or 0) then same = false break end end
                if same then other = s1 end
                local diff, dsh = {}, {}
                for i = 1, NN do
                    if (other.shade[i] == 1) ~= (shade[i] == true) or other.h[i] ~= (h[i] or 0) or other.v[i] ~= (v[i] or 0) then
                        diff[#diff + 1] = i
                        if shade[i] then dsh[#dsh + 1] = i end
                    end
                end
                if #dsh > 0 and math.random() < 0.5 then
                    local i = dsh[math.random(#dsh)]
                    shade[i] = nil; setClue(i)
                else
                    -- aim a clue at a square where the answers differ
                    local d0 = diff[math.random(#diff)]
                    local list = {}
                    for i, q in pairs(clue) do
                        for d = 1, 4 do for _, j in ipairs(E.ray(N, i, d)) do if j == d0 then list[#list + 1] = { i, d } end end end
                    end
                    if #list == 0 then
                        if #dsh == 0 then break end
                        local i = dsh[math.random(#dsh)]
                        shade[i] = nil; setClue(i)
                    else
                        local p = list[math.random(#list)]
                        clue[p[1]].d = p[2]
                    end
                end
                recount()
            end
        end
    end
end
return E
