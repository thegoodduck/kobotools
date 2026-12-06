-- Four Colours: a map of regions grown on a grid; colour it with four colours so that no two neighbours match.
-- Some regions are given; the solver makes sure there is exactly one way to finish.
local E = {}

-- the side neighbours of cell i (1-based, row by row)
function E.neighbours(W, H)
    return function(i)
        local x, y = (i - 1) % W, math.floor((i - 1) / W)
        local t = {}
        if x > 0 then t[#t + 1] = i - 1 end
        if x < W - 1 then t[#t + 1] = i + 1 end
        if y > 0 then t[#t + 1] = i - W end
        if y < H - 1 then t[#t + 1] = i + W end
        return t
    end
end

-- grow n regions on a W×H grid; returns cell → region, region count
function E.regions(W, H, n)
    local reg = {}
    local cells = W * H
    local frontier = {}
    local seeds = {}
    -- seeds spread out: each new seed as far as possible from the others, among a few random picks
    for k = 1, n do
        local best, bd
        for _ = 1, 12 do
            local i = math.random(cells)
            if not reg[i] then
                local x, y = (i - 1) % W, math.floor((i - 1) / W)
                local d = 1e9
                for _, s in ipairs(seeds) do
                    local sx, sy = (s - 1) % W, math.floor((s - 1) / W)
                    d = math.min(d, (sx - x) ^ 2 + (sy - y) ^ 2)
                end
                if not bd or d > bd then best, bd = i, d end
            end
        end
        reg[best] = k
        seeds[#seeds + 1] = best
    end
    local nb = E.neighbours(W, H)
    for _, s in ipairs(seeds) do for _, j in ipairs(nb(s)) do if not reg[j] then frontier[#frontier + 1] = j end end end
    local left = cells - n
    while left > 0 and #frontier > 0 do
        local k = math.random(#frontier)
        local i = frontier[k]
        frontier[k] = frontier[#frontier]; frontier[#frontier] = nil
        if not reg[i] then
            -- join a neighbouring region (the one sharing most sides: smoother borders)
            local cnt, best, bc = {}, nil, -1
            for _, j in ipairs(nb(i)) do
                local r = reg[j]
                if r then cnt[r] = (cnt[r] or 0) + 1; if cnt[r] > bc or (cnt[r] == bc and math.random() < 0.5) then best, bc = r, cnt[r] end end
            end
            reg[i] = best
            left = left - 1
            for _, j in ipairs(nb(i)) do if not reg[j] then frontier[#frontier + 1] = j end end
        end
    end
    return reg, n
end

function E.adjacency(reg, W, H, n)
    local adj = {}
    for r = 1, n do adj[r] = {} end
    for i = 1, W * H do
        local x = (i - 1) % W
        local a = reg[i]
        if x < W - 1 then local b = reg[i + 1]; if a ~= b then adj[a][b] = true; adj[b][a] = true end end
        if i + W <= W * H then local b = reg[i + W]; if a ~= b then adj[a][b] = true; adj[b][a] = true end end
    end
    local list = {}
    for r = 1, n do
        list[r] = {}
        for s in pairs(adj[r]) do list[r][#list[r] + 1] = s end
        table.sort(list[r])
    end
    return list
end

-- count colourings (up to limit) extending fixed (region → 1..4); returns count, first, second
function E.solve(adj, n, fixed, limit, rand)
    limit = limit or 2
    local col = {}
    for r, c in pairs(fixed or {}) do col[r] = c end
    -- a fixed colouring must be proper
    for r, c in pairs(col) do for _, s in ipairs(adj[r]) do if col[s] == c then return 0 end end end
    local count, first, second = 0, nil, nil
    local function rec()
        if count >= limit then return end
        -- the uncoloured region with the fewest colours left (ties: most neighbours)
        local best, bestOpts, bestDeg
        for r = 1, n do
            if not col[r] then
                local used = {}
                for _, s in ipairs(adj[r]) do if col[s] then used[col[s]] = true end end
                local opts = {}
                for c = 1, 4 do if not used[c] then opts[#opts + 1] = c end end
                if #opts == 0 then return end
                if not best or #opts < #bestOpts or (#opts == #bestOpts and #adj[r] > bestDeg) then
                    best, bestOpts, bestDeg = r, opts, #adj[r]
                end
            end
        end
        if not best then
            count = count + 1
            local s = {}
            for r = 1, n do s[r] = col[r] end
            if count == 1 then first = s else second = s end
            return
        end
        if rand then for i = #bestOpts, 2, -1 do local j = math.random(i); bestOpts[i], bestOpts[j] = bestOpts[j], bestOpts[i] end end
        for _, c in ipairs(bestOpts) do
            col[best] = c
            rec()
            col[best] = nil
            if count >= limit then return end
        end
    end
    rec()
    return count, first, second
end

-- a puzzle: cell → region, adjacency, the answer (region → colour) and the given regions
function E.generate(W, H, n)
    for _ = 1, 20 do
        local reg = E.regions(W, H, n)
        local adj = E.adjacency(reg, W, H, n)
        local _, sol = E.solve(adj, n, {}, 1, true)
        if sol then
            -- give regions away until the answer is unique, then take back what isn't needed
            local given = {}
            local guard = 0
            while true do
                guard = guard + 1
                if guard > n then break end
                local fx = {}
                for r in pairs(given) do fx[r] = sol[r] end
                local cnt, a, b = E.solve(adj, n, fx, 2)
                if cnt == 1 then break end
                local diff = {}
                for r = 1, n do if not given[r] and (a[r] ~= b[r] or a[r] ~= sol[r]) then diff[#diff + 1] = r end end
                if #diff == 0 then for r = 1, n do if not given[r] then diff[#diff + 1] = r end end end
                given[diff[math.random(#diff)]] = true
            end
            local order = {}
            for r in pairs(given) do order[#order + 1] = r end
            for i = #order, 2, -1 do local j = math.random(i); order[i], order[j] = order[j], order[i] end
            for _, r in ipairs(order) do
                given[r] = nil
                local fx = {}
                for q in pairs(given) do fx[q] = sol[q] end
                if E.solve(adj, n, fx, 2) ~= 1 then given[r] = true end
            end
            local fx = {}
            for q in pairs(given) do fx[q] = sol[q] end
            if E.solve(adj, n, fx, 2) == 1 then return reg, adj, sol, given end
        end
    end
end

-- for each region, the cell deepest inside it (for its symbol)
function E.centres(reg, W, H, n)
    local nb = E.neighbours(W, H)
    local dist = {}
    local q, head = {}, 1
    for i = 1, W * H do
        local x, y = (i - 1) % W, math.floor((i - 1) / W)
        local edge = x == 0 or y == 0 or x == W - 1 or y == H - 1
        if not edge then for _, j in ipairs(nb(i)) do if reg[j] ~= reg[i] then edge = true end end end
        if edge then dist[i] = 0; q[#q + 1] = i end
    end
    while head <= #q do
        local i = q[head]; head = head + 1
        for _, j in ipairs(nb(i)) do
            if not dist[j] and reg[j] == reg[i] then dist[j] = dist[i] + 1; q[#q + 1] = j end
        end
    end
    local best = {}
    for i = 1, W * H do
        local r = reg[i]
        if not best[r] or dist[i] > dist[best[r]] then best[r] = i end
    end
    return best
end
return E
