-- Norinori: Shade two cells in every region so that the shaded cells pair up into dominoes that never touch side by side
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("norinori")
    local SIZES = { 6, 7, 8 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local N, reg, nreg, mark, done, answer, G
    -- reg[r][c] = region number; mark[r][c] = 1 shaded, 2 dotted (sure it's empty), nil unknown

    local DIRS = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
    local function on(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end

    -- ---------------------------------------------------------------- solver
    -- counts shadings that fit the regions (up to limit), region by region: pick 2 cells in each,
    -- keeping every shaded cell with at most one shaded neighbour; a full shading also needs exactly one.
    local function countSolutions(R, limit, maxNodes, keep, truth)
        local cells = {}
        for k = 1, nreg do cells[k] = {} end
        for r = 1, N do for c = 1, N do table.insert(cells[R[r][c]], { r, c }) end end
        -- regions with fewer choices first
        local order = {}
        for k = 1, nreg do order[k] = k end
        table.sort(order, function(a, b) return #cells[a] < #cells[b] end)
        local sh = {}
        for r = 1, N do sh[r] = {} end
        local nodes, found, sol = 0, 0, nil
        local function nb(r, c) local n = 0 for _, d in ipairs(DIRS) do local rr, cc = r + d[1], c + d[2] if on(rr, cc) and sh[rr][cc] then n = n + 1 end end return n end
        local function okAround(r, c)
            if nb(r, c) > 1 then return false end
            for _, d in ipairs(DIRS) do
                local rr, cc = r + d[1], c + d[2]
                if on(rr, cc) and sh[rr][cc] and nb(rr, cc) > 1 then return false end
            end
            return true
        end
        -- every region decided so far: each shaded cell's partner may still come from an undecided region
        local decided = {}
        local function lonelyDead(r, c)
            -- a shaded cell without a partner that can no longer get one
            if nb(r, c) >= 1 then return false end
            for _, d in ipairs(DIRS) do
                local rr, cc = r + d[1], c + d[2]
                if on(rr, cc) and not decided[R[rr][cc]] then return false end
            end
            return true
        end
        local function rec(i)
            nodes = nodes + 1
            if nodes > maxNodes then return true end
            if i > nreg then
                for r = 1, N do for c = 1, N do if sh[r][c] and nb(r, c) ~= 1 then return false end end end
                found = found + 1
                if keep and not sol then
                    local differs = not truth
                    if truth then for r = 1, N do for c = 1, N do if (truth[r][c] or false) ~= (sh[r][c] or false) then differs = true end end end end
                    if differs then sol = {} for r = 1, N do sol[r] = {} for c = 1, N do sol[r][c] = sh[r][c] end end end
                end
                return found >= limit
            end
            local k = order[i]
            local cs = cells[k]
            for a = 1, #cs - 1 do
                local p = cs[a]
                sh[p[1]][p[2]] = true
                if okAround(p[1], p[2]) then
                    for b = a + 1, #cs do
                        local q = cs[b]
                        sh[q[1]][q[2]] = true
                        if okAround(q[1], q[2]) then
                            decided[k] = true
                            local fine = true
                            -- cells of decided regions next to the new ones must not be left alone for good
                            for _, x in ipairs({ p, q }) do
                                if lonelyDead(x[1], x[2]) then fine = false end
                                for _, d in ipairs(DIRS) do
                                    local rr, cc = x[1] + d[1], x[2] + d[2]
                                    if fine and on(rr, cc) and sh[rr][cc] and lonelyDead(rr, cc) then fine = false end
                                end
                            end
                            if fine and rec(i + 1) then decided[k] = nil; sh[q[1]][q[2]] = nil; sh[p[1]][p[2]] = nil; return true end
                            decided[k] = nil
                        end
                        sh[q[1]][q[2]] = nil
                    end
                end
                sh[p[1]][p[2]] = nil
            end
            return false
        end
        rec(1)
        if nodes > maxNodes then return nil end
        return found, sol
    end

    -- ---------------------------------------------------------------- generator
    -- Dominoes scattered so that none touch side by side; each grows a region around it over the empty cells.
    local function generate()
        local sh = {}
        for r = 1, N do sh[r] = {} end
        local function free(r, c)
            if not on(r, c) or sh[r][c] then return false end
            for _, d in ipairs(DIRS) do local rr, cc = r + d[1], c + d[2] if on(rr, cc) and sh[rr][cc] then return false end end
            return true
        end
        -- dense packing: keep placing the domino that rules out the fewest still-usable squares
        local doms = {}
        local function damage(a, b)
            local seen, n = {}, 0
            for _, p in ipairs({ a, b }) do
                for _, d in ipairs({ { 0, 0 }, { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
                    local rr, cc = p[1] + d[1], p[2] + d[2]
                    if free(rr, cc) and not seen[rr * 64 + cc] then seen[rr * 64 + cc] = true; n = n + 1 end
                end
            end
            return n
        end
        while true do
            local best, bd = {}, nil
            for r = 1, N do for c = 1, N do
                if free(r, c) then
                    for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do
                        local rr, cc = r + d[1], c + d[2]
                        if free(rr, cc) then
                            local dm = damage({ r, c }, { rr, cc }) + math.random() * 1.5
                            if not bd or dm < bd - 0.01 then best, bd = { { r, c }, { rr, cc } }, dm end
                        end
                    end
                end
            end end
            if not bd then break end
            sh[best[1][1]][best[1][2]] = true; sh[best[2][1]][best[2][2]] = true
            doms[#doms + 1] = best
        end
        -- regions: one per domino, grown at random over the rest
        local R = {}
        for r = 1, N do R[r] = {} end
        local frontier = {}
        for k, dm in ipairs(doms) do
            for _, p in ipairs(dm) do R[p[1]][p[2]] = k; frontier[#frontier + 1] = { p[1], p[2] } end
        end
        local left = N * N - 2 * #doms
        local guard = 0
        while left > 0 and guard < 100000 do
            guard = guard + 1
            local i = math.random(#frontier)
            local p = frontier[i]
            local d = DIRS[math.random(4)]
            local rr, cc = p[1] + d[1], p[2] + d[2]
            if on(rr, cc) and not R[rr][cc] and not sh[rr][cc] then
                R[rr][cc] = R[p[1]][p[2]]
                frontier[#frontier + 1] = { rr, cc }
                left = left - 1
            end
        end
        if left > 0 then return nil end
        return R, #doms, sh
    end
    -- is region k still in one piece?
    local function connected(R, k)
        local start, total = nil, 0
        for r = 1, N do for c = 1, N do if R[r][c] == k then total = total + 1; start = start or { r, c } end end end
        if not start then return false end
        local seen, stack, n = { [start[1] * 64 + start[2]] = true }, { start }, 1
        while #stack > 0 do
            local p = table.remove(stack)
            for _, d in ipairs(DIRS) do
                local rr, cc = p[1] + d[1], p[2] + d[2]
                if on(rr, cc) and R[rr][cc] == k and not seen[rr * 64 + cc] then seen[rr * 64 + cc] = true; n = n + 1; stack[#stack + 1] = { rr, cc } end
            end
        end
        return n == total
    end
    -- Start from random regions, then hill-climb: hand a square to a neighbouring region (keeping every
    -- region in one piece and the real shading valid) and keep the change when fewer shadings fit.
    local function makePuzzle()
        local clock = os.clock
        local t0 = clock()
        local budget = ({ 1.5, 3, 6 })[level]
        local CAP = 400
        local R, n, truth
        repeat R, n, truth = generate() until R or clock() - t0 > budget
        nreg = n
        local cur = countSolutions(R, CAP, 300000) or CAP
        local stuck = 0
        local best -- the least ambiguous regions seen so far, in case time runs out
        local function keepBest()
            if best and best.cur <= cur then return end
            local copy = {}
            for r = 1, N do copy[r] = {} for c = 1, N do copy[r][c] = R[r][c] end end
            best = { R = copy, n = n, truth = truth, cur = cur }
        end
        keepBest()
        while cur > 1 and clock() - t0 < budget do
            -- a square some other shading uses is the best one to move; any non-shaded square will do too
            local _, alt = countSolutions(R, 2, 100000, true, truth)
            local spots = {}
            for r = 1, N do for c = 1, N do
                if not truth[r][c] and (not alt or alt[r][c] or math.random() < 0.15) then spots[#spots + 1] = { r, c } end
            end end
            K.shuffle(spots)
            local improved = false
            for i = 1, math.min(#spots, 12) do
                local r, c = spots[i][1], spots[i][2]
                local from = R[r][c]
                local d = DIRS[math.random(4)]
                local rr, cc = r + d[1], c + d[2]
                if on(rr, cc) and R[rr][cc] ~= from then
                    R[r][c] = R[rr][cc]
                    if connected(R, from) then
                        local cnt = countSolutions(R, cur, 300000)
                        if cnt and cnt >= 1 and cnt < cur then cur = cnt; improved = true break end
                        if cnt and cnt == cur and math.random() < 0.3 then improved = true break end -- drift sideways now and then
                    end
                    R[r][c] = from
                end
                if clock() - t0 > budget then break end
            end
            if improved then stuck = 0; keepBest() else stuck = stuck + 1 end
            if stuck > 8 then
                local R2, n2, t2 = generate()
                if R2 then R, n, truth = R2, n2, t2; nreg = n; cur = countSolutions(R, CAP, 300000) or CAP; stuck = 0 end
            end
        end
        if cur > 1 and best and best.cur < cur then R, n, truth = best.R, best.n, best.truth end
        nreg = n
        return R, n, truth
    end
    local function newPuzzle()
        N = SIZES[level]
        reg, nreg, answer = makePuzzle()
        mark = {}
        for r = 1, N do mark[r] = {} end
        done = false
    end

    -- ---------------------------------------------------------------- checking
    local function shaded(r, c) return on(r, c) and mark[r][c] == 1 end
    local function nbs(r, c) local n = 0 for _, d in ipairs(DIRS) do if shaded(r + d[1], c + d[2]) then n = n + 1 end end return n end
    local function regionCount()
        local n = {}
        for k = 1, nreg do n[k] = 0 end
        for r = 1, N do for c = 1, N do if shaded(r, c) then n[reg[r][c]] = n[reg[r][c]] + 1 end end end
        return n
    end
    local function checkSolved()
        local n = regionCount()
        for k = 1, nreg do if n[k] ~= 2 then return false end end
        for r = 1, N do for c = 1, N do if shaded(r, c) and nbs(r, c) ~= 1 then return false end end end
        return true
    end

    -- ---------------------------------------------------------------- drawing & input
    local function geom(w, h)
        local cell = math.floor(math.min(w - 20, h - 20) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function status()
        if done then G.set("Solved! ★  New puzzle for another") return end
        G.set(string.format("%s · %d regions · solved %d", LEVELS[level], nreg, solved[level]))
    end
    local TINTS
    local function paint(bb, x0, y0, w, h)
        local cell, ox, oy = geom(w, h)
        TINTS = TINTS or { K.rgb(0xFF, 0xF4, 0xD6), K.rgb(0xE3, 0xF2, 0xFF), K.rgb(0xE6, 0xF7, 0xE6), K.rgb(0xF6, 0xE6, 0xF7) }
        K.fill(bb, x0, y0, w, h, K.WHITE)
        local n = regionCount()
        -- 4 alternating tints so neighbouring regions read apart (greedy colouring)
        local col = {}
        for k = 1, nreg do
            local used = {}
            for r = 1, N do for c = 1, N do
                if reg[r][c] == k then
                    for _, d in ipairs(DIRS) do
                        local rr, cc = r + d[1], c + d[2]
                        if on(rr, cc) and reg[rr][cc] ~= k and col[reg[rr][cc]] then used[col[reg[rr][cc]]] = true end
                    end
                end
            end end
            for t = 1, 4 do if not used[t] then col[k] = t break end end
            col[k] = col[k] or 1
        end
        for r = 1, N do for c = 1, N do
            local cx, cy = x0 + ox + (c - 1) * cell, y0 + oy + (r - 1) * cell
            local m = mark[r][c]
            local over = n[reg[r][c]] > 2
            K.fill(bb, cx, cy, cell, cell, m == 1 and (done and K.C.green or (over and K.C.red or K.rgb(0x30, 0x30, 0x38))) or TINTS[col[reg[r][c]]])
            if m == 1 and not done and nbs(r, c) > 1 then K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.18), K.C.red) end
            if m == 2 then K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.max(5, math.floor(cell * 0.08)), K.DARK) end
        end end
        -- thin grid, thick region borders
        local gl = K.rgb(0xB0, 0xB0, 0xB0)
        for i = 0, N do
            K.fill(bb, x0 + ox + i * cell, y0 + oy, 1, N * cell, gl)
            K.fill(bb, x0 + ox, y0 + oy + i * cell, N * cell, 1, gl)
        end
        for r = 1, N do for c = 1, N do
            local cx, cy = x0 + ox + (c - 1) * cell, y0 + oy + (r - 1) * cell
            if c == N or reg[r][c + 1] ~= reg[r][c] then K.fill(bb, cx + cell - 2, cy - 2, 5, cell + 4, K.BLACK) end
            if r == N or reg[r + 1][c] ~= reg[r][c] then K.fill(bb, cx - 2, cy + cell - 2, cell + 4, 5, K.BLACK) end
            if c == 1 then K.fill(bb, cx - 2, cy - 2, 5, cell + 4, K.BLACK) end
            if r == 1 then K.fill(bb, cx - 2, cy - 2, cell + 4, 5, K.BLACK) end
        end end
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        st:saveSetting("game", not done and { N = N, reg = reg, nreg = nreg, mark = mark } or nil)
        st:flush()
    end
    local function cellAt(tx, ty)
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if on(r, c) then return r, c end
    end
    local function set(r, c, val)
        if done or not r then return end
        mark[r][c] = mark[r][c] ~= val and val or nil
        if checkSolved() then done = true; solved[level] = solved[level] + 1 end
        save(); status(); G.redraw()
    end
    local saved = st:readSetting("game")
    if type(saved) == "table" and tonumber(saved.N) and type(saved.reg) == "table" and tonumber(saved.nreg) then
        N, reg, nreg, mark, done = saved.N, saved.reg, saved.nreg, saved.mark or {}, false
        for r = 1, N do mark[r] = mark[r] or {} end
    else
        newPuzzle()
    end
    local function fresh()
        local UIManager = require("ui/uimanager")
        local InfoMessage = require("ui/widget/infomessage")
        local m = InfoMessage:new{ text = "Making a puzzle…" }
        UIManager:show(m)
        UIManager:forceRePaint()
        newPuzzle()
        UIManager:close(m)
        save(); status(); G.redraw(true)
    end
    G = K.game{ title = "Norinori", color = K.rgb(0x3A, 0x6E, 0x8F), square = true, paint = paint, on_close = on_close,
        tap = function(tx, ty) local r, c = cellAt(tx, ty) set(r, c, 1) end,
        hold = function(tx, ty) local r, c = cellAt(tx, ty) set(r, c, 2) end,
        rows = {
        { { text = "New puzzle", callback = function() fresh() end },
          { text = "Size…", callback = function() K.choose("Puzzle size", LEVELS, function(i) level = i; fresh() end) end },
          { text = "Hint", callback = function()
            if done then return end
            if not answer then nreg = nreg; local _, s = countSolutions(reg, 1, 2000000, true) answer = s end
            if not answer then return K.info("No hint for this one, sorry.") end
            for pass = 1, 2 do
                for r = 1, N do for c = 1, N do
                    local want = answer[r][c] and true or false
                    local mine = mark[r][c] == 1
                    if pass == 1 and mine and not want then mark[r][c] = 2; save(); G.redraw(); return K.info("That square shouldn't be shaded.", 2) end
                    if pass == 2 and want and not mine then set(r, c, 1) return end
                end end
            end
          end },
          { text = "Clear", callback = function()
            if done then return end
            for r = 1, N do mark[r] = {} end
            save(); status(); G.redraw(true)
          end } } } }
    status(); G.show()
end
