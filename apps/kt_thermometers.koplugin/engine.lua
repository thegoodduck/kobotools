-- Thermometers engine. The grid is covered by thermometers (paths of 2..5 squares, bulb first). Mercury fills a
-- thermometer from its bulb without gaps; the numbers say how many filled squares each row and column has.
-- A thermometer's state is its fill f = 0..length.
local E = {}
local DIRS = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }

-- count fillings (up to limit) that match the totals. th = list of { {r,c}, ... } bulb first
function E.count(N, th, rowN, colN, limit, maxNodes)
    local order = {}
    for i = 1, #th do order[i] = i end
    -- thermometers in reading order of their top-left square, so rows finish early
    local function key(t) local m = 1e9 for _, p in ipairs(t) do local k = p[1] * 100 + p[2] if k < m then m = k end end return m end
    local function last(t) local m = 0 for _, p in ipairs(t) do if p[1] > m then m = p[1] end end return m end
    table.sort(order, function(a, b) local la, lb = last(th[a]), last(th[b]) if la ~= lb then return la < lb end return key(th[a]) < key(th[b]) end)
    local rc, cc, rleft, cleft = {}, {}, {}, {}
    for i = 1, N do rc[i], cc[i], rleft[i], cleft[i] = 0, 0, 0, 0 end
    for _, t in ipairs(th) do for _, p in ipairs(t) do rleft[p[1]] = rleft[p[1]] + 1; cleft[p[2]] = cleft[p[2]] + 1 end end
    local found, nodes, sol, sols = 0, 0, nil, {}
    local fill = {}
    local maxN = maxNodes or 1e6
    local function ok(t)
        for _, p in ipairs(t) do
            local r, c = p[1], p[2]
            if rc[r] > rowN[r] or rc[r] + rleft[r] < rowN[r] then return false end
            if cc[c] > colN[c] or cc[c] + cleft[c] < colN[c] then return false end
        end
        return true
    end
    local function rec(i)
        nodes = nodes + 1
        if nodes > maxN then return true end
        if i > #order then
            found = found + 1
            local cp = {} for k, v in pairs(fill) do cp[k] = v end
            sol = sol or cp
            if #sols < 2 then sols[#sols + 1] = cp end
            return found >= limit
        end
        local k = order[i]
        local t = th[k]
        for _, p in ipairs(t) do rleft[p[1]] = rleft[p[1]] - 1; cleft[p[2]] = cleft[p[2]] - 1 end
        local stop = false
        local added = 0
        for f = 0, #t do
            if f > 0 then
                local p = t[f]
                rc[p[1]] = rc[p[1]] + 1; cc[p[2]] = cc[p[2]] + 1
                added = f
            end
            if ok(t) then
                fill[k] = f
                if rec(i + 1) then stop = true break end
            end
        end
        for f = 1, added do local p = t[f] rc[p[1]] = rc[p[1]] - 1; cc[p[2]] = cc[p[2]] - 1 end
        for _, p in ipairs(t) do rleft[p[1]] = rleft[p[1]] + 1; cleft[p[2]] = cleft[p[2]] + 1 end
        return stop
    end
    rec(1)
    return found, sol, nodes > maxN, sols
end

-- cover the grid with thermometer paths of 2..maxLen squares
local function cover(N, maxLen, straight)
    local own = {}
    for r = 1, N do own[r] = {} end
    local th = {}
    local cells = {}
    for r = 1, N do for c = 1, N do cells[#cells + 1] = { r, c } end end
    for a = #cells, 2, -1 do local b = math.random(a) cells[a], cells[b] = cells[b], cells[a] end
    local function free(r, c) return r >= 1 and r <= N and c >= 1 and c <= N and not own[r][c] end
    for _, s in ipairs(cells) do
        if free(s[1], s[2]) then
            local want = math.random(2, maxLen)
            local path = { { s[1], s[2] } }
            own[s[1]][s[2]] = #th + 1
            local dir
            while #path < want do
                local h = path[#path]
                local opts = {}
                for di, d in ipairs(DIRS) do
                    if free(h[1] + d[1], h[2] + d[2]) and (not straight or not dir or di == dir) then
                        -- prefer going straight on (thermometers mostly straight, some bends)
                        local w = (dir == di) and 3 or 1
                        for _ = 1, w do opts[#opts + 1] = di end
                    end
                end
                if #opts == 0 then break end
                dir = opts[math.random(#opts)]
                local d = DIRS[dir]
                local q = { h[1] + d[1], h[2] + d[2] }
                own[q[1]][q[2]] = #th + 1
                path[#path + 1] = q
            end
            th[#th + 1] = path
        end
    end
    -- single squares: join a neighbouring thermometer at one of its ends, else stay as a 1-square bulb
    local out = {}
    for _, t in ipairs(th) do
        if #t == 1 then
            local r, c = t[1][1], t[1][2]
            local joined = false
            for _, d in ipairs(DIRS) do
                local rr, cc = r + d[1], c + d[2]
                if rr >= 1 and rr <= N and cc >= 1 and cc <= N then
                    local o = th[own[rr][cc]]
                    if o and #o >= 2 and #o < maxLen + 1 then
                        local e1, e2 = o[1], o[#o]
                        if e2[1] == rr and e2[2] == cc then table.insert(o, { r, c }); own[r][c] = own[rr][cc]; joined = true break end
                        if e1[1] == rr and e1[2] == cc then table.insert(o, 1, { r, c }); own[r][c] = own[rr][cc]; joined = true break end
                    end
                end
            end
            if not joined then out[#out + 1] = t end
        end
    end
    for _, t in ipairs(th) do if #t >= 2 then out[#out + 1] = t end end
    -- random bulb end
    for _, t in ipairs(out) do
        if math.random() < 0.5 then for i = 1, math.floor(#t / 2) do t[i], t[#t + 1 - i] = t[#t + 1 - i], t[i] end end
    end
    return out
end

function E.generate(N, budget)
    local t0 = os.clock()
    local tries = 0
    while true do
        tries = tries + 1
        local th = cover(N, N <= 6 and 4 or 5)
        local fill = {}
        for k, t in ipairs(th) do fill[k] = math.random(0, #t) end
        -- two answers: change a thermometer they disagree on and try again (a few times per layout)
        for _ = 1, 40 do
            local rowN, colN = {}, {}
            for i = 1, N do rowN[i], colN[i] = 0, 0 end
            for k, t in ipairs(th) do for f = 1, fill[k] do local p = t[f] rowN[p[1]] = rowN[p[1]] + 1; colN[p[2]] = colN[p[2]] + 1 end end
            local n, _, cut, sols = E.count(N, th, rowN, colN, 2, 300000)
            if n == 1 and not cut then return { th = th, rowN = rowN, colN = colN, fill = fill, tries = tries } end
            if cut or n < 2 then break end
            local diff = {}
            for k = 1, #th do if sols[1][k] ~= sols[2][k] then diff[#diff + 1] = k end end
            local k = diff[math.random(#diff)]
            local old = fill[k]
            repeat fill[k] = math.random(0, #th[k]) until fill[k] ~= old or #th[k] == 0
            if os.clock() - t0 > budget then break end
        end
        if os.clock() - t0 > budget then return nil, tries end
    end
end

return E
