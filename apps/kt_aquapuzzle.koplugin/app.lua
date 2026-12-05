-- Aquarium: fill the tanks with water so every row and column holds the given number of water squares
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("aquapuzzle")
    local SIZES = { 6, 8, 10 }
    local LEVELS = { "Easy 6×6", "Medium 8×8", "Hard 10×10" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local N, P, T, lv, dry, done, undo, G
    -- lv[k] = water level of tank k (rows >= lv are full; bot+1 = empty); dry[r][c] = × mark

    local function setPuzzle(p)
        P = p
        N = #p.reg
        T = E.tanks(N, p.reg)
        dry, undo, done = {}, {}, false
        for r = 1, N do dry[r] = {} end
    end
    local function newPuzzle()
        local n = SIZES[level]
        local p
        for _ = 1, 20 do p = E.generate(n, 3) if p then break end end
        setPuzzle(p)
        lv = {}
        for k, t in pairs(T) do lv[k] = t.bot + 1 end
    end
    local function wet(r, c) local k = P.reg[r][c] return r >= lv[k] end
    local function counts()
        local rc, cc = {}, {}
        for i = 1, N do rc[i], cc[i] = 0, 0 end
        for r = 1, N do for c = 1, N do if wet(r, c) then rc[r] = rc[r] + 1; cc[c] = cc[c] + 1 end end end
        return rc, cc
    end
    local function checkSolved()
        local rc, cc = counts()
        for i = 1, N do if rc[i] ~= P.rowN[i] or cc[i] ~= P.colN[i] then return false end end
        return true
    end

    -- ---------------------------------------------------------------- drawing & input
    local function geom(w, h)
        local m = 64 -- room for the clues on the left and top
        local cell = math.floor(math.min(w - m - 20, h - m - 20) / N)
        local ox = math.floor((w - cell * N - m) / 2) + m
        local oy = math.floor((h - cell * N - m) / 2) + m
        return cell, ox, oy
    end
    local function status()
        if done then G.set("Solved! ★  New puzzle for another") return end
        local n = 0
        for r = 1, N do for c = 1, N do if wet(r, c) then n = n + 1 end end end
        local want = 0
        for i = 1, N do want = want + P.rowN[i] end
        G.set(string.format("%s · water %d/%d · solved %d", LEVELS[level], n, want, solved[level]))
    end
    local WATER, WATER_DONE = K.rgb(0x4A, 0x90, 0xD9), K.rgb(0x3C, 0xB3, 0x71)
    local GLASS = K.rgb(0xF4, 0xF8, 0xFC)
    local function paint(bb, x0, y0, w, h)
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x0, y0, w, h, K.WHITE)
        local rc, cc = counts()
        -- clues: green when met, red when over
        local function clue(v, have, x, y, ww, hh)
            local col = have == v and K.C.green or (have > v and K.C.red or K.BLACK)
            K.drawText(bb, tostring(v), math.floor(math.min(40, cell * 0.5)), x, y, ww, hh, col, true)
        end
        for i = 1, N do
            clue(P.colN[i], cc[i], x0 + ox + (i - 1) * cell, y0 + oy - 62, cell, 56)
            clue(P.rowN[i], rc[i], x0 + ox - 62, y0 + oy + (i - 1) * cell, 56, cell)
        end
        for r = 1, N do for c = 1, N do
            local cx, cy = x0 + ox + (c - 1) * cell, y0 + oy + (r - 1) * cell
            if wet(r, c) then
                K.fill(bb, cx, cy, cell, cell, done and WATER_DONE or WATER)
                -- a little wave on the surface square of a tank
                if r == lv[P.reg[r][c]] then K.fill(bb, cx + 6, cy + 8, cell - 12, 3, K.WHITE) end
            else
                K.fill(bb, cx, cy, cell, cell, GLASS)
                if dry[r][c] then
                    local q = math.floor(cell * 0.22)
                    local mx, my = cx + math.floor(cell / 2), cy + math.floor(cell / 2)
                    K.line(bb, mx - q, my - q, mx + q, my + q, 3, K.DARK)
                    K.line(bb, mx - q, my + q, mx + q, my - q, 3, K.DARK)
                end
            end
        end end
        local gl = K.rgb(0xB8, 0xC4, 0xD0)
        for i = 0, N do
            K.fill(bb, x0 + ox + i * cell, y0 + oy, 1, N * cell, gl)
            K.fill(bb, x0 + ox, y0 + oy + i * cell, N * cell, 1, gl)
        end
        local reg = P.reg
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
        st:saveSetting("game", not done and { p = { reg = P.reg, rowN = P.rowN, colN = P.colN, level = P.level }, lv = lv, dry = dry } or nil)
        st:flush()
    end
    local function cellAt(tx, ty)
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r >= 1 and r <= N and c >= 1 and c <= N then return r, c end
    end
    local function changed()
        if checkSolved() then done = true; solved[level] = solved[level] + 1 end
        save(); status(); G.redraw(done)
    end
    -- tap: water up to this row of the tank; tap the surface again to lower it by one row
    local function tapCell(r, c)
        if done or not r then return end
        local k = P.reg[r][c]
        table.insert(undo, { k = k, lv = lv[k] })
        if lv[k] == r then
            -- lower the surface to the next row of the tank that has squares
            local L = r + 1
            while L <= T[k].bot and not T[k].rows[L] do L = L + 1 end
            lv[k] = L
        else
            lv[k] = r
        end
        for rr = lv[k], N do for _, cc in ipairs(T[k].rows[rr] or {}) do dry[rr][cc] = nil end end
        changed()
    end
    local function holdCell(r, c)
        if done or not r then return end
        if wet(r, c) then return tapCell(r, c) end
        table.insert(undo, { r = r, c = c, dry = dry[r][c] })
        dry[r][c] = not dry[r][c] or nil
        save(); G.redraw()
    end
    local saved = st:readSetting("game")
    local okSaved = false
    if type(saved) == "table" and type(saved.p) == "table" and type(saved.p.reg) == "table" and type(saved.lv) == "table" then
        okSaved = pcall(function()
            setPuzzle(saved.p)
            lv = {}
            for k, t in pairs(T) do lv[k] = tonumber(saved.lv[k]) or (t.bot + 1) end
            if type(saved.dry) == "table" then for r = 1, N do dry[r] = saved.dry[r] or {} end end
        end)
    end
    if not okSaved then newPuzzle() end
    local function fresh()
        newPuzzle()
        save(); status(); G.redraw(true)
    end
    G = K.game{ title = "Aquarium Puzzle", color = K.rgb(0x2A, 0x6F, 0xB5), square = true, paint = paint, on_close = on_close,
        tap = function(tx, ty) tapCell(cellAt(tx, ty)) end,
        hold = function(tx, ty) holdCell(cellAt(tx, ty)) end,
        rows = {
        { { text = "New puzzle", callback = function() fresh() end },
          { text = "Size…", callback = function() K.choose("Puzzle size", LEVELS, function(i) level = i; fresh() end) end },
          { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            if u.k then lv[u.k] = u.lv else dry[u.r][u.c] = u.dry end
            save(); status(); G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            -- set the first tank whose level is wrong to its answer
            local ks = {}
            for k in pairs(T) do ks[#ks + 1] = k end
            table.sort(ks, function(a, b) return T[a].top < T[b].top or (T[a].top == T[b].top and a < b) end)
            for _, k in ipairs(ks) do
                local want = P.level[k]
                -- levels between rows of an oddly shaped tank fill the same squares
                local function norm(L) while L <= T[k].bot and not T[k].rows[L] do L = L + 1 end return L end
                if norm(lv[k]) ~= norm(want) then
                    table.insert(undo, { k = k, lv = lv[k] })
                    lv[k] = want
                    return changed()
                end
            end
          end },
          { text = "Clear", callback = function()
            if done then return end
            for k, t in pairs(T) do lv[k] = t.bot + 1 end
            for r = 1, N do dry[r] = {} end
            undo = {}
            save(); status(); G.redraw(true)
          end } } } }
    status(); G.show()
end
