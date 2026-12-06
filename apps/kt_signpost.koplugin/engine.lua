-- Signpost engine. N×N squares; each square but the last has an arrow (one of 8 directions).
-- The path 1..N² visits every square once; each next square lies somewhere along the previous arrow.
local E = {}
E.DIRS = { { -1, 0 }, { -1, 1 }, { 0, 1 }, { 1, 1 }, { 1, 0 }, { 1, -1 }, { 0, -1 }, { -1, -1 } } -- N NE E SE S SW W NW

local function shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
end

-- squares along square i's arrow
function E.ray(N, i, d)
    local out = {}
    if not d or d == 0 then return out end
    local r, c = math.floor((i - 1) / N), (i - 1) % N
    local dr, dc = E.DIRS[d][1], E.DIRS[d][2]
    r, c = r + dr, c + dc
    while r >= 0 and r < N and c >= 0 and c < N do out[#out + 1] = r * N + c + 1; r, c = r + dr, c + dc end
    return out
end

local function dirTo(N, a, b)
    local ra, ca = math.floor((a - 1) / N), (a - 1) % N
    local rb, cb = math.floor((b - 1) / N), (b - 1) % N
    local dr, dc = rb - ra, cb - ca
    if dr ~= 0 and dc ~= 0 and math.abs(dr) ~= math.abs(dc) then return nil end
    local sr, sc = dr == 0 and 0 or (dr > 0 and 1 or -1), dc == 0 and 0 or (dc > 0 and 1 or -1)
    for k, d in ipairs(E.DIRS) do if d[1] == sr and d[2] == sc then return k end end
end
E.dirTo = dirTo

-- count paths matching arrows and givens (cell → number); returns count, first solution (number per cell)
function E.solve(N, arrow, given, limit, budget)
    limit = limit or 2
    local NN = N * N
    local at = {} -- number → cell for givens
    for i, n in pairs(given) do at[n] = i end
    local start = at[1]
    local num = {}
    local rays = {}
    for i = 1, NN do rays[i] = E.ray(N, i, arrow[i]) end
    -- predecessors candidates per cell
    local preds = {}
    for i = 1, NN do preds[i] = {} end
    for i = 1, NN do for _, j in ipairs(rays[i]) do local p = preds[j]; p[#p + 1] = i end end
    local count, first, steps = 0, nil, 0
    local function feasible(cur)
        -- every unvisited square needs a possible way in (from cur or another unvisited square)
        for j = 1, NN do
            if not num[j] then
                local ok = false
                for _, p in ipairs(preds[j]) do if p == cur or not num[p] then ok = true break end end
                if not ok then return false end
            end
        end
        return true
    end
    local function rec(cur, k)
        if count >= limit then return end
        steps = steps + 1
        if budget and steps > budget then count = limit return end
        if k == NN then
            count = count + 1
            if not first then first = {} for i = 1, NN do first[i] = num[i] end end
            return
        end
        local must = at[k + 1]
        for _, j in ipairs(rays[cur]) do
            if not num[j] and (not must or must == j) and (not given[j] or given[j] == k + 1) then
                num[j] = k + 1
                if feasible(j) then rec(j, k + 1) end
                num[j] = nil
                if count >= limit then break end
            end
        end
    end
    if start then
        num[start] = 1
        rec(start, 1)
    else
        for i = 1, NN do
            if not given[i] then
                num[i] = 1; rec(i, 1); num[i] = nil
                if count >= limit then break end
            end
        end
    end
    return count, first
end

-- a random path through every square
local function randomPath(N)
    local NN = N * N
    local used, path = {}, {}
    local function rec(cur, k)
        path[k] = cur
        if k == NN then return true end
        local cand = {}
        for d = 1, 8 do for _, j in ipairs(E.ray(N, cur, d)) do if not used[j] then cand[#cand + 1] = j end end end
        shuffle(cand)
        for _, j in ipairs(cand) do
            used[j] = true
            if rec(j, k + 1) then return true end
            used[j] = nil
        end
        return false
    end
    local s = math.random(NN)
    used[s] = true
    if rec(s, 1) then return path end
end

local BUDGET = 30000
-- returns arrow (per cell, 0 for the last), given (cell → number), sol (cell → number)
function E.generate(N, extra)
    for _ = 1, 30 do
        local path = randomPath(N)
        if path then
            local NN = N * N
            local arrow, sol = {}, {}
            for k = 1, NN do
                sol[path[k]] = k
                arrow[path[k]] = k < NN and dirTo(N, path[k], path[k + 1]) or 0
            end
            local given = { [path[1]] = 1, [path[NN]] = NN }
            for _ = 1, NN do
                local c, other = E.solve(N, arrow, given, 2, BUDGET)
                if c == 1 then
                    -- a few more numbers make the easy levels gentler
                    local cells = {}
                    for i = 1, NN do if not given[i] then cells[#cells + 1] = i end end
                    shuffle(cells)
                    for q = 1, math.min(extra or 0, #cells) do given[cells[q]] = sol[cells[q]] end
                    return arrow, given, sol
                end
                -- give the number of a square where another answer differs (or a random one if the search gave up)
                local diff = {}
                for i = 1, NN do if not given[i] and (not other or other[i] ~= sol[i]) then diff[#diff + 1] = i end end
                if #diff == 0 then break end
                local i = diff[math.random(#diff)]
                given[i] = sol[i]
            end
        end
    end
end

return E
