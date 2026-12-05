-- Galaxies engine. Dots sit on cell centres, edge midpoints or corners, in doubled coordinates
-- (cell r,c has centre 2r+1, 2c+1 with r,c from 0). Every cell belongs to one dot; each region is
-- connected and symmetric under a half turn about its dot.
local E = {}
-- mirror of cell (r,c) about dot (y,x) in doubled coordinates
local function mirror(y, x, r, c) return y - r - 1, x - c - 1 end
E.mirror = mirror
-- cells touching a dot
function E.core(N, d)
    local y, x = d[1], d[2]
    local rs = (y % 2 == 1) and { (y - 1) / 2 } or { y / 2 - 1, y / 2 }
    local cs = (x % 2 == 1) and { (x - 1) / 2 } or { x / 2 - 1, x / 2 }
    local out = {}
    for _, r in ipairs(rs) do for _, c in ipairs(cs) do
        if r >= 0 and r < N and c >= 0 and c < N then out[#out + 1] = r * N + c + 1 end
    end end
    return out
end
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
local function mi(N, d, i)
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local mr, mc = mirror(d[1], d[2], r, c)
    if mr < 0 or mr >= N or mc < 0 or mc >= N then return nil end
    return mr * N + mc + 1
end
E.mi = mi

-- count solutions (up to limit). dots = { {y,x}, ... }. Returns found, owner array of the first one.
function E.solve(N, dots, limit, maxNodes)
    local NN, ND = N * N, #dots
    local M = {} -- M[d][i] = mirror cell or nil
    for d = 1, ND do M[d] = {} for i = 1, NN do M[d][i] = mi(N, dots[d], i) end end
    local A = {}
    for i = 1, NN do A[i] = nbrs(N, i) end
    -- cand[i][d] = true
    local cand = {}
    for i = 1, NN do cand[i] = {} for d = 1, ND do if M[d][i] then cand[i][d] = true end end end
    local found, sol, nodes = 0, nil, 0
    local function copy(cd) local n = {} for i = 1, NN do local t = {} for d in pairs(cd[i]) do t[d] = true end n[i] = t end return n end
    local function count(t) local n, last = 0, nil for d in pairs(t) do n = n + 1; last = d end return n, last end
    -- propagate to a fixpoint; false on contradiction
    local function prop(cd)
        local changed = true
        while changed do
            changed = false
            for i = 1, NN do
                for d in pairs(cd[i]) do
                    local m = M[d][i]
                    if not m or not cd[m][d] then cd[i][d] = nil; changed = true end
                end
                local n, last = count(cd[i])
                if n == 0 then return false end
                if n == 1 then
                    local m = M[last][i]
                    if next(cd[m], next(cd[m])) ~= nil or not cd[m][last] then
                        if not cd[m][last] then return false end
                        cd[m] = { [last] = true }; changed = true
                    end
                end
            end
            -- connectivity: a cell keeps dot d only if it can reach d's core through cells allowing d
            for d = 1, ND do
                local seen, stack = {}, {}
                for _, i in ipairs(E.core(N, dots[d])) do
                    if not cd[i][d] then return false end
                    seen[i] = true; stack[#stack + 1] = i
                end
                while #stack > 0 do
                    local j = stack[#stack]; stack[#stack] = nil
                    for _, k in ipairs(A[j]) do if not seen[k] and cd[k][d] then seen[k] = true; stack[#stack + 1] = k end end
                end
                for i = 1, NN do if cd[i][d] and not seen[i] then cd[i][d] = nil; changed = true end end
            end
        end
        return true
    end
    -- core cells are fixed from the start
    for d = 1, ND do for _, i in ipairs(E.core(N, dots[d])) do
        if not cand[i][d] then return 0 end
        cand[i] = { [d] = true }
    end end
    local function rec(cd)
        nodes = nodes + 1
        if nodes > maxNodes then return true end
        if not prop(cd) then return false end
        local bi, bn
        for i = 1, NN do
            local n = count(cd[i])
            if n > 1 and (not bn or n < bn) then bi, bn = i, n if n == 2 then break end end
        end
        if not bi then
            found = found + 1
            if not sol then sol = {} for i = 1, NN do sol[i] = next(cd[i]) end end
            return found >= limit
        end
        for d in pairs(cd[bi]) do
            local n = copy(cd)
            n[bi] = { [d] = true }
            if rec(n) then return true end
        end
        return false
    end
    rec(cand)
    return found, sol, nodes > maxNodes
end

-- random symmetric regions, then keep the layout if its dots give one answer
function E.generate(N, budget, maxR)
    local t0 = os.clock()
    local NN = N * N
    while os.clock() - t0 < budget do
        local own, dots = {}, {}
        local order = {}
        for i = 1, NN do order[i] = i end
        for a = NN, 2, -1 do local b = math.random(a) order[a], order[b] = order[b], order[a] end
        for _, s in ipairs(order) do
            if not own[s] then
                local r, c = math.floor((s - 1) / N), (s - 1) % N
                -- dot options touching s: its centre, its four edges, its four corners
                local opts = {}
                for dy = -1, 1 do for dx = -1, 1 do
                    local d = { 2 * r + 1 + dy, 2 * c + 1 + dx }
                    local ok = true
                    local core = E.core(N, d)
                    local need = ((d[1] % 2 == 1) and 1 or 2) * ((d[2] % 2 == 1) and 1 or 2)
                    if #core ~= need then ok = false end
                    for _, i in ipairs(core) do if own[i] then ok = false end end
                    if ok then for _ = 1, 4 / need + (need == 1 and 1 or 0) do opts[#opts + 1] = d end end
                end end
                local d = opts[math.random(#opts)]
                local id = #dots + 1
                dots[id] = d
                local cells = {}
                for _, i in ipairs(E.core(N, d)) do own[i] = id; cells[#cells + 1] = i end
                local want = math.random() < 0.1 and math.random(1, 4) or math.random(math.floor(maxR / 2), maxR)
                local tries = 0
                while #cells < want and tries < 200 do
                    tries = tries + 1
                    local fr = {}
                    for _, j in ipairs(cells) do for _, k in ipairs(nbrs(N, j)) do
                        if not own[k] then
                            local m = mi(N, d, k)
                            if m and not own[m] then fr[#fr + 1] = k end
                        end
                    end end
                    if #fr == 0 then break end
                    local k = fr[math.random(#fr)]
                    local m = mi(N, d, k)
                    own[k] = id; cells[#cells + 1] = k
                    if m ~= k then own[m] = id; cells[#cells + 1] = m end
                end
            end
        end
        -- too many one-square galaxies make a dull puzzle: try another layout
        local size = {}
        for i = 1, NN do size[own[i]] = (size[own[i]] or 0) + 1 end
        local ones = 0
        for _, n in pairs(size) do if n == 1 then ones = ones + 1 end end
        if ones > math.floor(N / 3) and os.clock() - t0 < budget * 0.8 then goto continue end
        do
        local f, sol, cut = E.solve(N, dots, 2, 4000)
        if f == 1 and not cut then return { N = N, dots = dots, sol = own } end
        end
        ::continue::
    end
end
return E
