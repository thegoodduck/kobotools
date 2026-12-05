-- Doppelblock engine: N×N; every row and column has exactly two shaded squares and the numbers 1..N-2 once each.
-- A clue outside a row (left) or column (top) is the sum of the numbers between its two shaded squares.
-- Cells: 0 = shaded, 1..N-2 numbers.
local E = {}

-- all patterns of one line: list of arrays, with the sum between the shades
local patCache = {}
local function patterns(N)
    if patCache[N] then return patCache[N] end
    local out = {}
    local nums = {}
    for i = 1, N - 2 do nums[i] = i end
    local perms = {}
    local function perm(k)
        if k > #nums then local p = {} for i = 1, #nums do p[i] = nums[i] end perms[#perms + 1] = p return end
        for i = k, #nums do
            nums[k], nums[i] = nums[i], nums[k]
            perm(k + 1)
            nums[k], nums[i] = nums[i], nums[k]
        end
    end
    perm(1)
    for a = 1, N - 1 do for b = a + 1, N do
        for _, p in ipairs(perms) do
            local line, k, sum = {}, 0, 0
            for i = 1, N do
                if i == a or i == b then line[i] = 0
                else k = k + 1; line[i] = p[k]; if i > a and i < b then sum = sum + p[k] end end
            end
            line.sum = sum
            out[#out + 1] = line
        end
    end end
    patCache[N] = out
    return out
end
E.patterns = patterns

function E.lineSum(line)
    local a, b
    for i = 1, #line do if line[i] == 0 then if a then b = i break else a = i end end end
    if not b then return nil end
    local s = 0
    for i = a + 1, b - 1 do s = s + line[i] end
    return s
end

-- count solutions (up to limit). P = { N, rows[r] = clue or nil, cols[c] = clue or nil, giv = { [i] = value } }
function E.solve(P, limit, maxNodes)
    local N = P.N
    maxNodes = maxNodes or 2e6
    local all = patterns(N)
    local cand = {}
    for r = 1, N do
        local t = {}
        for _, l in ipairs(all) do
            if (not P.rows[r] or l.sum == P.rows[r]) then
                local ok = true
                if P.giv then
                    for c = 1, N do
                        local g = P.giv[(r - 1) * N + c]
                        if g and l[c] ~= g then ok = false break end
                    end
                end
                if ok then t[#t + 1] = l end
            end
        end
        cand[r] = t
    end
    -- column state
    local used = {}   -- used[c] = bitmask of numbers used (bit 0 = shade count handled separately)
    local shades, run, sums = {}, {}, {}
    for c = 1, N do used[c] = {}; shades[c] = 0; sums[c] = 0 end
    local found, sol, nodes = 0, nil, 0
    local grid = {}
    local function rec(r)
        nodes = nodes + 1
        if nodes > maxNodes then return true end
        if r > N then
            for c = 1, N do if P.cols[c] and sums[c] ~= P.cols[c] then return false end end
            found = found + 1
            if not sol then sol = {} for rr = 1, N do for c = 1, N do sol[(rr - 1) * N + c] = grid[rr][c] end end end
            return found >= limit
        end
        local left = N - r -- rows still to come after this one
        for _, l in ipairs(cand[r]) do
            local ok = true
            for c = 1, N do
                local v = l[c]
                if v == 0 then
                    if shades[c] >= 2 then ok = false break end
                    -- after the 2nd shade the sum is final
                    if shades[c] == 1 and P.cols[c] and sums[c] ~= P.cols[c] then ok = false break end
                else
                    if used[c][v] then ok = false break end
                    if shades[c] == 1 and P.cols[c] and sums[c] + v > P.cols[c] then ok = false break end
                end
                -- shades still needed must fit in the rows left
                local need = 2 - shades[c] - (v == 0 and 1 or 0)
                if need > left then ok = false break end
            end
            if ok then
                for c = 1, N do
                    local v = l[c]
                    if v == 0 then shades[c] = shades[c] + 1
                    else used[c][v] = true; if shades[c] == 1 then sums[c] = sums[c] + v end end
                end
                grid[r] = l
                if rec(r + 1) then return true end
                for c = 1, N do
                    local v = l[c]
                    if v == 0 then shades[c] = shades[c] - 1
                    else used[c][v] = nil; if shades[c] == 1 then sums[c] = sums[c] - v end end
                end
            end
        end
        return false
    end
    rec(1)
    return found, sol, nodes > maxNodes
end

-- a random filled grid
local function randomGrid(N)
    local all = patterns(N)
    local idx = {}
    for i = 1, #all do idx[i] = i end
    local used, shades = {}, {}
    for c = 1, N do used[c] = {}; shades[c] = 0 end
    local g = {}
    local tries = 0
    local function rec(r)
        tries = tries + 1
        if tries > 20000 then return false end
        if r > N then return true end
        -- shuffle a sample of candidates
        for k = 1, 60 do
            local l = all[math.random(#all)]
            local ok = true
            for c = 1, N do
                local v = l[c]
                if v == 0 then if shades[c] >= 2 then ok = false break end
                elseif used[c][v] then ok = false break end
                local need = 2 - shades[c] - (v == 0 and 1 or 0)
                if need > N - r then ok = false break end
            end
            if ok then
                for c = 1, N do local v = l[c] if v == 0 then shades[c] = shades[c] + 1 else used[c][v] = true end end
                g[r] = l
                if rec(r + 1) then return true end
                for c = 1, N do local v = l[c] if v == 0 then shades[c] = shades[c] - 1 else used[c][v] = nil end end
            end
        end
        return false
    end
    if rec(1) then return g end
end

-- make a puzzle: all clues, drop the ones not needed; givens added only if the clues alone allow 2 answers
function E.generate(N, budget, drop)
    local t0 = os.clock()
    while os.clock() - t0 < budget do
        local g = randomGrid(N)
        if g then
            local P = { N = N, rows = {}, cols = {}, giv = {} }
            for r = 1, N do P.rows[r] = g[r].sum end
            for c = 1, N do
                local line = {}
                for r = 1, N do line[r] = g[r][c] end
                P.cols[c] = E.lineSum(line)
            end
            local sol = {}
            for r = 1, N do for c = 1, N do sol[(r - 1) * N + c] = g[r][c] end end
            local f, _, cut = E.solve(P, 2, 300000)
            -- add givens until unique
            local order = {}
            for i = 1, N * N do order[i] = i end
            for a = #order, 2, -1 do local b = math.random(a) order[a], order[b] = order[b], order[a] end
            local k = 0
            while not cut and f > 1 and k < #order do
                k = k + 1
                P.giv[order[k]] = sol[order[k]]
                f, _, cut = E.solve(P, 2, 300000)
            end
            if f == 1 and not cut then
                -- drop givens that aren't needed first, then up to `drop` clues
                local gl = {}
                for i in pairs(P.giv) do gl[#gl + 1] = i end
                for a = #gl, 2, -1 do local b = math.random(a) gl[a], gl[b] = gl[b], gl[a] end
                for _, i in ipairs(gl) do
                    local keep = P.giv[i]
                    P.giv[i] = nil
                    local f2, _, c2 = E.solve(P, 2, 300000)
                    if f2 ~= 1 or c2 then P.giv[i] = keep end
                end
                local items = {}
                for r = 1, N do items[#items + 1] = { "rows", r } end
                for c = 1, N do items[#items + 1] = { "cols", c } end
                for a = #items, 2, -1 do local b = math.random(a) items[a], items[b] = items[b], items[a] end
                local dropped = 0
                for _, it in ipairs(items) do
                    if dropped >= (drop or 0) then break end
                    local t, i = P[it[1]], it[2]
                    local keep = t[i]
                    t[i] = nil
                    local f2, _, c2 = E.solve(P, 2, 300000)
                    if f2 ~= 1 or c2 then t[i] = keep else dropped = dropped + 1 end
                end
                P.sol = sol
                return P
            end
        end
    end
end
return E
