-- Fillomino engine. Split the grid into regions; a region of n squares holds n in every square,
-- and two regions of the same size never share a side. Cells hold their region's size.
local E = {}
local function nbrs(N, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local t = {}
    if r > 0 then t[#t + 1] = i - N end
    if r < N - 1 then t[#t + 1] = i + N end
    if c > 0 then t[#t + 1] = i - 1 end
    if c < N - 1 then t[#t + 1] = i + 1 end
    return t
end
E.nbrs = nbrs
local NB = {}
local function nb(N) if not NB[N] then NB[N] = {} for i = 1, N * N do NB[N][i] = nbrs(N, i) end end return NB[N] end

-- the component of equal value through i: size, and whether it touches an empty square
local function comp(N, v, i, mark, stamp)
    local A = nb(N)
    local x = v[i]
    local stack, n, open = { i }, 0, false
    mark[i] = stamp
    while #stack > 0 do
        local j = table.remove(stack)
        n = n + 1
        for _, k in ipairs(A[j]) do
            if v[k] == 0 then open = true
            elseif v[k] == x and mark[k] ~= stamp then mark[k] = stamp; stack[#stack + 1] = k end
        end
    end
    return n, open
end
E.comp = comp

-- count solutions (up to limit); values 1..M.
-- Branches on growing the incomplete region with the fewest ways out ("this square joins it" / "it doesn't"),
-- and only when every region is complete, on the value of an empty square.
function E.solve(N, giv, limit, maxNodes, M, randomize)
    M = M or 9
    local A = nb(N)
    local NN = N * N
    local v, ex = {}, {}
    for i = 1, NN do v[i] = giv[i] or 0; ex[i] = 0 end
    local found, sol, nodes = 0, nil, 0
    local lab, csize, cval = {}, {}, {}
    local bit = require("bit")
    local band, bor, lshift = bit.band, bit.bor, bit.lshift
    local function label()
        for i = 1, NN do lab[i] = 0 end
        local nc = 0
        for i = 1, NN do
            if v[i] > 0 and lab[i] == 0 then
                nc = nc + 1
                local x = v[i]
                local stack, n = { i }, 0
                lab[i] = nc
                while #stack > 0 do
                    local j = stack[#stack]; stack[#stack] = nil
                    n = n + 1
                    for _, k in ipairs(A[j]) do
                        if v[k] == x and lab[k] == 0 then lab[k] = nc; stack[#stack + 1] = k end
                    end
                end
                csize[nc] = n; cval[nc] = x
            end
        end
        return nc
    end
    -- size if empty square f took value x (joining every x-region it touches)
    local function merged(f, x)
        local t, seen = 1, nil
        for _, k in ipairs(A[f]) do
            local l = lab[k]
            if l > 0 and cval[l] == x then
                if not seen then seen = {} end
                if not seen[l] then seen[l] = true; t = t + csize[l] end
            end
        end
        return t
    end
    local function allowed(f, x)
        return band(ex[f], lshift(1, x)) == 0 and merged(f, x) <= x
    end
    -- room for a region of value x starting at square i: squares reachable through allowed empties and x squares
    local function room(i, x)
        local seen = { [i] = true }
        local stack, n = { i }, 0
        while #stack > 0 do
            local j = stack[#stack]; stack[#stack] = nil
            n = n + 1
            if n >= x then return true end
            for _, k in ipairs(A[j]) do
                if not seen[k] and (v[k] == x or (v[k] == 0 and band(ex[k], lshift(1, x)) == 0)) then seen[k] = true; stack[#stack + 1] = k end
            end
        end
        return false
    end
    local rec
    local function try(i, x)
        v[i] = x
        local r = rec()
        v[i] = 0
        return r
    end
    rec = function()
        nodes = nodes + 1
        if nodes > maxNodes then return true end
        local nc = label()
        -- incomplete regions: pick the one with the fewest allowed squares to grow into
        local bestF, bestX, bestN = nil, nil, 99
        local done = {}
        for i = 1, NN do
            local l = lab[i]
            if l > 0 and not done[l] then
                done[l] = true
                local x, n = cval[l], csize[l]
                if n > x then return false end
                if n < x then
                    if not room(i, x) then return false end
                    local cnt, first = 0, nil
                    local fs = {}
                    -- frontier of region l
                    for j = 1, NN do
                        if lab[j] == l then
                            for _, k in ipairs(A[j]) do
                                if v[k] == 0 and not fs[k] then
                                    fs[k] = true
                                    if allowed(k, x) then cnt = cnt + 1; first = first or k end
                                end
                            end
                        end
                    end
                    if cnt == 0 then return false end
                    if cnt < bestN then bestF, bestX, bestN = first, x, cnt end
                end
            end
        end
        if bestF then
            if try(bestF, bestX) then return true end
            if bestN == 1 then return false end
            local old = ex[bestF]
            ex[bestF] = bor(old, lshift(1, bestX))
            local r = rec()
            ex[bestF] = old
            return r
        end
        -- every region complete: the empty square with the fewest possible values
        local bi, bc
        for i = 1, NN do
            if v[i] == 0 then
                local c = {}
                for x = 1, M do if allowed(i, x) and (x == 1 or room(i, x)) then c[#c + 1] = x end end
                if #c == 0 then return false end
                if not bi or #c < #bc then bi, bc = i, c if #c == 1 then break end end
            end
        end
        if not bi then
            found = found + 1
            if not sol then sol = {} for i = 1, NN do sol[i] = v[i] end end
            return found >= limit
        end
        if randomize then for a = #bc, 2, -1 do local b = math.random(a) bc[a], bc[b] = bc[b], bc[a] end end
        for _, x in ipairs(bc) do if try(bi, x) then return true end end
        return false
    end
    rec()
    return found, sol, nodes > maxNodes
end

-- a random partition into regions of size 1..maxS with no two equal sizes side by side:
-- grow random regions, then merge touching regions of equal size until none are left
function E.partition(N, maxS)
    local A = nb(N)
    for _ = 1, 300 do
        local reg = {}
        local order = {}
        for i = 1, N * N do order[i] = i end
        for a = #order, 2, -1 do local b = math.random(a) order[a], order[b] = order[b], order[a] end
        local id = 0
        for _, s in ipairs(order) do
            if not reg[s] then
                id = id + 1
                local want = math.random(1, maxS)
                local cells = { s }
                reg[s] = id
                while #cells < want do
                    local fr = {}
                    for _, j in ipairs(cells) do for _, k in ipairs(A[j]) do if not reg[k] then fr[#fr + 1] = k end end end
                    if #fr == 0 then break end
                    local k = fr[math.random(#fr)]
                    reg[k] = id; cells[#cells + 1] = k
                end
            end
        end
        local good = false
        for _ = 1, 200 do
            local size = {}
            for i = 1, N * N do size[reg[i]] = (size[reg[i]] or 0) + 1 end
            local clash
            for i = 1, N * N do
                for _, k in ipairs(A[i]) do
                    if reg[k] ~= reg[i] and size[reg[k]] == size[reg[i]] then clash = { reg[i], reg[k] } break end
                end
                if clash then break end
            end
            if not clash then good = true break end
            if size[clash[1]] * 2 > 9 then break end
            for i = 1, N * N do if reg[i] == clash[2] then reg[i] = clash[1] end end
        end
        if good then
            local size = {}
            for i = 1, N * N do size[reg[i]] = (size[reg[i]] or 0) + 1 end
            local v = {}
            for i = 1, N * N do v[i] = size[reg[i]] end
            return v, reg
        end
    end
end

-- a puzzle: givens removed from a full answer while it stays unique
function E.generate(N, budget, maxS)
    local t0 = os.clock()
    while os.clock() - t0 < budget do
        local sol, reg = E.partition(N, maxS or 6)
        local M = 0
        if sol then for i = 1, N * N do M = math.max(M, sol[i]) end end
        if sol then
            local giv = {}
            for i = 1, N * N do giv[i] = sol[i] end
            local order = {}
            for i = 1, N * N do order[i] = i end
            for a = #order, 2, -1 do local b = math.random(a) order[a], order[b] = order[b], order[a] end
            for _, i in ipairs(order) do
                local keep = giv[i]
                giv[i] = nil
                local f, _, cut = E.solve(N, giv, 2, 1500, M)
                if f ~= 1 or cut then giv[i] = keep end
                if os.clock() - t0 > budget * 3 then break end
            end
            return { N = N, giv = giv, sol = sol, reg = reg }
        end
    end
end
return E
