-- Moon or Sun: one loop through square centres that visits every region exactly once. In each region the loop
-- passes through all the suns and none of the moons, or all the moons and none of the suns, and it alternates:
-- a sun region, then a moon region, then a sun region…
-- P = { N, reg = {[i] = region}, nreg, circ = {[i] = 1 sun | 2 moon} }
local E = {}
local DR = { -1, 0, 1, 0 }
local DC = { 0, 1, 0, -1 }
function E.solve(P, limit, budget)
    local N, reg, circ = P.N, P.reg, P.circ
    local NN = N * N
    local h, v, on = {}, {}, {}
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
    local left, cross = {}, {}
    for k = 1, P.nreg do left[k], cross[k] = 0, 0 end
    for i = 1, NN do left[reg[i]] = left[reg[i]] + 1 end
    local typ = {}
    local adj = {} -- region -> list of regions it touches along the loop
    for k = 1, P.nreg do adj[k] = {} end
    local ttrail = {}
    local function setType(k, t)
        if typ[k] then return typ[k] == t end
        for _, j in ipairs(adj[k]) do if typ[j] == t then return false end end
        typ[k] = t; ttrail[#ttrail + 1] = k
        return true
    end
    local function undoTypes(n) while #ttrail > n do typ[table.remove(ttrail)] = nil end end
    local function link(a, b)
        table.insert(adj[a], b); table.insert(adj[b], a)
        return not (typ[a] and typ[b] and typ[a] == typ[b])
    end
    local function unlink(a, b) table.remove(adj[a]); table.remove(adj[b]) end
    local function okRegion(k)
        if cross[k] > 2 then return false end
        if left[k] == 0 and cross[k] ~= 2 and P.nreg > 1 then return false end
        return true
    end
    local count, sol, sol2, steps = 0, nil, nil, 0
    local closed = false
    local function snapshot()
        local s = { on = {}, h = {}, v = {} }
        for i = 1, NN do s.on[i] = on[i] and 1 or 0; s.h[i] = h[i] or 0; s.v[i] = v[i] or 0 end
        return s
    end
    local function rec(i)
        steps = steps + 1
        if budget and steps > budget then return true end
        if i > NN then
            if not closed then return false end
            -- regions without circles still need an alternating sun/moon colouring along the loop
            local col = {}
            for k = 1, P.nreg do col[k] = typ[k] end
            local seeds = {}
            for k = 1, P.nreg do if typ[k] then seeds[#seeds + 1] = k end end
            for k = 1, P.nreg do if not typ[k] then seeds[#seeds + 1] = k end end
            for _, k0 in ipairs(seeds) do
                if not col[k0] then col[k0] = 1 end
                local stack = { k0 }
                while #stack > 0 do
                    local a = table.remove(stack)
                    for _, b in ipairs(adj[a]) do
                        if not col[b] then col[b] = 3 - col[a]; stack[#stack + 1] = b
                        elseif col[b] == col[a] then return false end
                    end
                end
            end
            count = count + 1
            if count == 1 then sol = snapshot() else sol2 = snapshot() end
            return count >= limit
        end
        local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
        local up = r > 1 and v[i - N] or 0
        local left0 = c > 1 and h[i - 1] or 0
        local k = reg[i]
        left[k] = left[k] - 1
        local tmark = #ttrail
        -- unused square
        if up == 0 and left0 == 0 and okRegion(k) and (not circ[i] or setType(k, 3 - circ[i])) then
            h[i], v[i] = 0, 0
            if rec(i + 1) then return true end
            h[i], v[i] = nil, nil
        end
        undoTypes(tmark)
        if not closed and (not circ[i] or setType(k, circ[i])) then
            on[i] = true
            for right = 0, (c < N) and 1 or 0 do
                for down = 0, (r < N) and 1 or 0 do
                    if up + left0 + right + down == 2 then
                        local mark = #trail
                        local ok, closes = true, false
                        if up == 1 and not union(i, i - N) then closes = true end
                        if left0 == 1 and not union(i, i - 1) then if closes then ok = false else closes = true end end
                        local links = {}
                        local function crossTo(j)
                            local g = reg[j]
                            if g ~= k then
                                cross[k] = cross[k] + 1; cross[g] = cross[g] + 1
                                links[#links + 1] = g
                                if not link(k, g) then ok = false end
                            end
                        end
                        if right == 1 then crossTo(i + 1) end
                        if down == 1 then crossTo(i + N) end
                        if ok and closes then
                            if right == 1 or down == 1 then ok = false end
                            if ok then
                                local root = find(i)
                                for j = 1, i do if on[j] and find(j) ~= root then ok = false break end end
                                for j = math.max(1, i - N + 1), i - 1 do if v[j] == 1 then ok = false break end end
                            end
                        end
                        if ok then
                            for _, g in ipairs(links) do if not okRegion(g) then ok = false end end
                            if not okRegion(k) then ok = false end
                        end
                        if ok then
                            h[i], v[i] = right, down
                            if closes then closed = true end
                            if rec(i + 1) then return true end
                            if closes then closed = false end
                            h[i], v[i] = nil, nil
                        end
                        for a = #links, 1, -1 do local g = links[a] cross[k] = cross[k] - 1; cross[g] = cross[g] - 1; unlink(k, g) end
                        undoTo(mark)
                    end
                end
            end
            on[i] = nil
        end
        undoTypes(tmark)
        left[k] = left[k] + 1
        return false
    end
    rec(1)
    return count, sol, steps, sol2
end

-- regions from a loop: an even number of runs along the loop, each seeds a region; unused squares join neighbours
local function regionsFor(N, h, v, on)
    local NN = N * N
    local order = {}
    local start
    for i = 1, NN do if on[i] then start = i break end end
    local prev, cur = nil, start
    repeat
        order[#order + 1] = cur
        local r, c = math.floor((cur - 1) / N) + 1, (cur - 1) % N + 1
        local nxt
        local cands = {}
        if c < N and h[cur] == 1 then cands[#cands + 1] = cur + 1 end
        if c > 1 and h[cur - 1] == 1 then cands[#cands + 1] = cur - 1 end
        if r < N and v[cur] == 1 then cands[#cands + 1] = cur + N end
        if r > 1 and v[cur - N] == 1 then cands[#cands + 1] = cur - N end
        for _, j in ipairs(cands) do if j ~= prev then nxt = j break end end
        prev, cur = cur, nxt
    until cur == start or not cur
    local L = #order
    local cuts = {}
    local k = 1
    while k <= L do local run = math.random(2, 5) cuts[#cuts + 1] = { k, math.min(L, k + run - 1) } k = k + run end
    if #cuts % 2 == 1 then
        -- merge the last run into the previous one
        if #cuts < 3 then return nil end
        cuts[#cuts - 1][2] = cuts[#cuts][2]; cuts[#cuts] = nil
    end
    local off = math.random(L) - 1
    local reg = {}
    for n, cut in ipairs(cuts) do for j = cut[1], cut[2] do reg[order[(j - 1 + off) % L + 1]] = n end end
    local seen = {}
    for i = 1, NN do
        if not on[i] and not seen[i] then
            local comp, stack = {}, { i }
            seen[i] = true
            local nbr = {}
            while #stack > 0 do
                local x = table.remove(stack)
                comp[#comp + 1] = x
                local r, c = math.floor((x - 1) / N) + 1, (x - 1) % N + 1
                for d = 1, 4 do
                    local p, q = r + DR[d], c + DC[d]
                    if p >= 1 and p <= N and q >= 1 and q <= N then
                        local j = (p - 1) * N + q
                        if on[j] then nbr[#nbr + 1] = reg[j]
                        elseif not seen[j] then seen[j] = true; stack[#stack + 1] = j end
                    end
                end
            end
            -- spread big patches over several neighbours by giving each square the region of a neighbour
            local g = nbr[math.random(#nbr)]
            for _, x in ipairs(comp) do reg[x] = g end
        end
    end
    return reg, #cuts
end

function E.generate(N, randomLoop, budget)
    budget = budget or 300000
    for _ = 1, 80 do
        local h, v, on = randomLoop(N)
        local reg, nreg = regionsFor(N, h, v, on)
        if reg then
            -- region types alternate along the loop: odd = sun, even = moon
            local typ = {}
            for k = 1, nreg do typ[k] = (k % 2 == 1) and 1 or 2 end
            local cellsOf = {}
            for i = 1, N * N do local k = reg[i] cellsOf[k] = cellsOf[k] or {}; table.insert(cellsOf[k], i) end
            -- the circle a square would carry: on the loop, its region's type; off it, the other
            local function circleFor(i) return on[i] and typ[reg[i]] or (3 - typ[reg[i]]) end
            local circ = {}
            for k = 1, nreg do
                local list = cellsOf[k]
                for a = #list, 2, -1 do local b = math.random(a) list[a], list[b] = list[b], list[a] end
                for a = 1, math.min(#list, math.random(1, 2)) do circ[list[a]] = circleFor(list[a]) end
            end
            local P = { N = N, reg = reg, nreg = nreg, circ = circ }
            local ok = false
            for _ = 1, 40 do
                local n, s1, steps, s2 = E.solve(P, 2, budget)
                if steps > budget or n == 0 then break end
                if n == 1 then ok = true break end
                local other = s2
                local same = true
                for i = 1, N * N do if (s2.on[i] == 1) ~= (on[i] == true) or s2.h[i] ~= (h[i] or 0) or s2.v[i] ~= (v[i] or 0) then same = false break end end
                if same then other = s1 end
                local diff = {}
                for i = 1, N * N do if not circ[i] and (other.on[i] == 1) ~= (on[i] == true) then diff[#diff + 1] = i end end
                if #diff == 0 then
                    for i = 1, N * N do if not circ[i] then diff[#diff + 1] = i end end
                    if #diff == 0 then break end
                end
                local i = diff[math.random(#diff)]
                circ[i] = circleFor(i)
            end
            if ok then
                -- take away circles while the answer stays unique; keep at least one in each region
                local list = {}
                for i in pairs(circ) do list[#list + 1] = i end
                for a = #list, 2, -1 do local b = math.random(a) list[a], list[b] = list[b], list[a] end
                local per = {}
                for i in pairs(circ) do per[reg[i]] = (per[reg[i]] or 0) + 1 end
                for _, i in ipairs(list) do
                    if per[reg[i]] > 1 then
                        local x = circ[i]
                        circ[i] = nil
                        local m, _, st2 = E.solve(P, 2, budget)
                        if st2 > budget or m ~= 1 then circ[i] = x else per[reg[i]] = per[reg[i]] - 1 end
                    end
                end
                local _, s = E.solve(P, 1, budget)
                P.on, P.h, P.v = s.on, s.h, s.v
                return P
            end
        end
    end
end
return E
