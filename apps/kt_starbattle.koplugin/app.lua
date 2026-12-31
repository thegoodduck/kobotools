-- Star Battle: Place one star in every row, column and colour region; stars never touch. Levels 5x5 to 10x10
-- ENGINE START
-- one star per row, column and region, no two touching: count the answers for regions reg (up to limit),
-- going row by row; also returns the first answer (pos[r] = column of the star in row r) that differs from avoid
local function sbCount(N, reg, limit, avoid)
    local col, rg, pos, count, first = {}, {}, {}, 0, nil
    local function rec(r)
        if r > N then
            count = count + 1
            if not first then
                local same = avoid ~= nil
                for i = 1, N do if avoid and avoid[i] ~= pos[i] then same = false end end
                if not same then first = {} for i = 1, N do first[i] = pos[i] end end
            end
            return
        end
        for c = 1, N do
            local k = reg[r][c]
            if not col[c] and not rg[k] and (r == 1 or math.abs(pos[r - 1] - c) > 1) then
                col[c], rg[k], pos[r] = true, true, c
                -- every region still without a star needs a free square further down
                local ok = true
                if r < N then
                    local can = {}
                    for rr = r + 1, N do for cc = 1, N do
                        if not col[cc] and (rr > r + 1 or math.abs(cc - c) > 1) then can[reg[rr][cc]] = true end
                    end end
                    for kk = 1, N do if not rg[kk] and not can[kk] then ok = false break end end
                end
                if ok then rec(r + 1) end
                col[c], rg[k] = nil, nil
                if count >= limit then return end
            end
        end
    end
    rec(1)
    return count, first
end
-- regions grown at random from the stars of a random answer
local function sbRegions(N)
    local pos
    for _ = 1, 500 do
        pos = {}
        local ok = true
        local used = {}
        for r = 1, N do
            local opts = {}
            for c = 1, N do if not used[c] and (r == 1 or math.abs(pos[r - 1] - c) > 1) then opts[#opts + 1] = c end end
            if #opts == 0 then ok = false break end
            pos[r] = opts[math.random(#opts)]; used[pos[r]] = true
        end
        if ok then break end
    end
    local reg = {}
    for r = 1, N do reg[r] = {} end
    local frontier = {}
    for r = 1, N do reg[r][pos[r]] = r; frontier[#frontier + 1] = { r, pos[r] } end
    local left = N * N - N
    while left > 0 do
        local i = math.random(#frontier)
        local f = frontier[i]
        local d = ({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } })[math.random(4)]
        local rr, cc = f[1] + d[1], f[2] + d[2]
        if rr >= 1 and rr <= N and cc >= 1 and cc <= N and not reg[rr][cc] then
            reg[rr][cc] = reg[f[1]][f[2]]; frontier[#frontier + 1] = { rr, cc }; left = left - 1
        end
    end
    return reg, pos
end
-- is region k (without cell (r0, c0)) still one piece?
local function sbConnected(N, reg, k, r0, c0)
    local start, total = nil, 0
    for r = 1, N do for c = 1, N do if reg[r][c] == k and not (r == r0 and c == c0) then total = total + 1; start = start or { r, c } end end end
    if not start then return false end
    local seen, stack, n = { [start[1] * 100 + start[2]] = true }, { start }, 0
    while #stack > 0 do
        local p = table.remove(stack); n = n + 1
        for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
            local rr, cc = p[1] + d[1], p[2] + d[2]
            if rr >= 1 and rr <= N and cc >= 1 and cc <= N and reg[rr][cc] == k and not (rr == r0 and cc == c0) and not seen[rr * 100 + cc] then
                seen[rr * 100 + cc] = true; stack[#stack + 1] = { rr, cc }
            end
        end
    end
    return n == total
end
-- regions with exactly one answer: grow them at random, then while a second answer exists move one of its
-- stars' squares into a neighbouring region (never one of the real answer's stars), keeping changes that do
-- not add answers. Gives up after `budget` seconds of CPU time and returns the best regions found.
local function sbMake(N, budget)
    local clock = os.clock
    local t0 = clock()
    local CAP = 2 -- just "one answer or more": cheapest, and the walk still finds one quickly
    local bestReg, bestPos, bestN
    while true do
        local reg, pos = sbRegions(N)
        local n, other = sbCount(N, reg, CAP, pos)
        local stale = 0
        while n > 1 and other and stale < 60 * N and clock() - t0 < budget do
            local rows = {}
            for r = 1, N do if other[r] ~= pos[r] then rows[#rows + 1] = r end end
            local r = rows[math.random(#rows)]
            local c = other[r]
            local k = reg[r][c]
            local opts = {}
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                local rr, cc = r + d[1], c + d[2]
                if rr >= 1 and rr <= N and cc >= 1 and cc <= N and reg[rr][cc] ~= k then opts[#opts + 1] = reg[rr][cc] end
            end
            if #opts > 0 and sbConnected(N, reg, k, r, c) then
                reg[r][c] = opts[math.random(#opts)]
                local n2, o2 = sbCount(N, reg, CAP, pos)
                if n2 <= n then
                    if n2 < n then stale = 0 else stale = stale + 1 end
                    n, other = n2, o2
                else reg[r][c] = k; stale = stale + 1 end
            else stale = stale + 1 end
        end
        if not bestN or n < bestN then bestReg, bestPos, bestN = reg, pos, n end
        if n == 1 or clock() - t0 >= budget then break end
    end
    return bestReg, bestPos, bestN == 1
end
-- the player's stars (star[r][c] == 1): one per row, column and region, none touching
local function sbSolved(N, reg, star)
    local rc, cc, rg = {}, {}, {}
    local n = 0
    for r = 1, N do for c = 1, N do if star[r][c] == 1 then
        n = n + 1
        rc[r] = (rc[r] or 0) + 1; cc[c] = (cc[c] or 0) + 1; rg[reg[r][c]] = (rg[reg[r][c]] or 0) + 1
        for dr = -1, 1 do for dc = -1, 1 do if (dr ~= 0 or dc ~= 0) and star[r + dr] and star[r + dr][c + dc] == 1 then return false end end end
    end end end
    if n ~= N then return false end
    for i = 1, N do if rc[i] ~= 1 or cc[i] ~= 1 or rg[i] ~= 1 then return false end end
    return true
end
-- ENGINE END
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("starbattle")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level", 1)
    if not okn(level, 1, 1e6) then level = 1 end
    local N, reg, star, G
    local function setup()
        N = math.min(10, 4 + level)
        -- regions with exactly one answer, so it can be reasoned out without guessing (well under a second
        -- on a PC even at 10×10; the cap only matters if the search is unlucky)
        reg = sbMake(N, 4)
        star = {}
        for r = 1, N do star[r] = {} end
    end
    local function solved() return sbSolved(N, reg, star) end
    local function status() G.set(solved() and ("Level " .. level .. " solved! → Next") or ("Level " .. level .. "  " .. N .. "×" .. N .. "  tap: star / dot / empty")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            K.fill(bb, x + ax, y + ay, gr.cell, gr.cell, K.LSEQ[(reg[r][c] - 1) % #K.LSEQ + 1])
            K.border(bb, x + ax, y + ay, gr.cell, gr.cell, 1, K.GRAY)
        end end
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            ax, ay = x + ax, y + ay
            if c < N and reg[r][c] ~= reg[r][c + 1] then K.fill(bb, ax + gr.cell - 3, ay, 6, gr.cell, K.BLACK) end
            if r < N and reg[r][c] ~= reg[r + 1][c] then K.fill(bb, ax, ay + gr.cell - 3, gr.cell, 6, K.BLACK) end
            if star[r][c] == 1 then K.drawText(bb, "★", math.floor(gr.cell * 0.7), ax, ay, gr.cell, gr.cell, K.C.red, true)
            elseif star[r][c] == 2 then K.circle(bb, ax + gr.cell / 2, ay + gr.cell / 2, 6, K.DARK) end
        end end
        K.border(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, 6, K.BLACK)
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        star[r][c] = ((star[r][c] or 0) + 1) % 3
        if star[r][c] == 0 then star[r][c] = nil end
        if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(solved())
    end
    setup()
    local U = K.undo(function() return { star } end)
    G = K.game{ keep = { app = "starbattle",
        get = function() if solved() then return nil end return { level = level, N = N, reg = reg, star = star } end,
        set = function(t)
            -- a damaged saved game is dropped for the new one: check everything before using any of it
            if t.level ~= level or t.N ~= N or type(t.reg) ~= "table" or type(t.star) ~= "table" then return false end
            for r = 1, N do
                if type(t.reg[r]) ~= "table" or (t.star[r] ~= nil and type(t.star[r]) ~= "table") then return false end
                for c = 1, N do if not okn(t.reg[r][c], 1, N) then return false end end
                for c, v in pairs(t.star[r] or {}) do if not okn(c, 1, N) or not okn(v, 1, 2) then return false end end
            end
            N, reg, star = t.N, t.reg, t.star
            for r = 1, N do star[r] = star[r] or {} end
        end },
        title = "Star Battle", color = K.C.red, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do star[r] = {} end status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Star Battle", "Place exactly one star in every row, every column and every coloured region (bold outlines). Stars may not touch each other, not even diagonally. Tap: star → dot → empty.") end } } } }
    status(); G.show()
end
