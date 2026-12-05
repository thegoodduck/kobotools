-- Thermometers: fill thermometers from the bulb up so every row and column has the given number of filled squares
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("thermometers")
    local SIZES = { 6, 8, 10 }
    local LEVELS = { "Easy 6×6", "Medium 8×8", "Hard 10×10" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local N, P, fill, dry, own, done, undo, G
    -- P.th[k] = list of squares, bulb first; fill[k] = filled squares; own[r][c] = { k, index }

    local function setPuzzle(p)
        P = p
        N = #p.rowN
        own, dry, undo, done = {}, {}, {}, false
        for r = 1, N do own[r], dry[r] = {}, {} end
        for k, t in ipairs(p.th) do for i, q in ipairs(t) do own[q[1]][q[2]] = { k, i } end end
    end
    local function newPuzzle()
        local p
        for _ = 1, 20 do p = E.generate(SIZES[level], 4) if p then break end end
        setPuzzle(p)
        fill = {}
        for k = 1, #P.th do fill[k] = 0 end
    end
    local function full(r, c) local o = own[r][c] return o and o[2] <= fill[o[1]] end
    local function counts()
        local rc, cc = {}, {}
        for i = 1, N do rc[i], cc[i] = 0, 0 end
        for r = 1, N do for c = 1, N do if full(r, c) then rc[r] = rc[r] + 1; cc[c] = cc[c] + 1 end end end
        return rc, cc
    end
    local function checkSolved()
        local rc, cc = counts()
        for i = 1, N do if rc[i] ~= P.rowN[i] or cc[i] ~= P.colN[i] then return false end end
        return true
    end

    -- ---------------------------------------------------------------- drawing & input
    local function geom(w, h)
        local m = 64
        local cell = math.floor(math.min(w - m - 20, h - m - 20) / N)
        return cell, math.floor((w - cell * N - m) / 2) + m, math.floor((h - cell * N - m) / 2) + m
    end
    local function status()
        if done then G.set("Solved! ★  New puzzle for another") return end
        local want = 0
        for i = 1, N do want = want + P.rowN[i] end
        local n = 0
        for r = 1, N do for c = 1, N do if full(r, c) then n = n + 1 end end end
        G.set(string.format("%s · filled %d/%d · solved %d", LEVELS[level], n, want, solved[level]))
    end
    local MERC, MERC_DONE = K.rgb(0xE0, 0x30, 0x30), K.rgb(0x3C, 0xA0, 0x5A)
    local TUBE, EDGE = K.rgb(0xFF, 0xFF, 0xFF), K.rgb(0x50, 0x50, 0x58)
    local function paint(bb, x0, y0, w, h)
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x0, y0, w, h, K.WHITE)
        local rc, cc = counts()
        local function clue(v, have, x, y, ww, hh)
            local col = have == v and K.C.green or (have > v and K.C.red or K.BLACK)
            K.drawText(bb, tostring(v), math.floor(math.min(40, cell * 0.5)), x, y, ww, hh, col, true)
        end
        for i = 1, N do
            clue(P.colN[i], cc[i], x0 + ox + (i - 1) * cell, y0 + oy - 62, cell, 56)
            clue(P.rowN[i], rc[i], x0 + ox - 62, y0 + oy + (i - 1) * cell, 56, cell)
        end
        K.fill(bb, x0 + ox, y0 + oy, N * cell, N * cell, K.rgb(0xF2, 0xF2, 0xF0))
        local gl = K.rgb(0xC8, 0xC8, 0xC8)
        for i = 0, N do
            K.fill(bb, x0 + ox + i * cell, y0 + oy, 1, N * cell, gl)
            K.fill(bb, x0 + ox, y0 + oy + i * cell, N * cell, 1, gl)
        end
        local half = math.floor(cell / 2)
        local tw = math.max(8, math.floor(cell * 0.34))
        local bulb = math.floor(cell * 0.36)
        local function centre(q) return x0 + ox + (q[2] - 1) * cell + half, y0 + oy + (q[1] - 1) * cell + half end
        -- a half tube from square q's centre towards neighbour n, width wd
        local function halfTube(q, n, wd, col)
            local cx, cy = centre(q)
            local dr, dc = n[1] - q[1], n[2] - q[2]
            local hw = math.floor(wd / 2)
            if dr ~= 0 then
                local y1 = dr > 0 and cy or cy - half
                K.fill(bb, cx - hw, y1, wd, half + 1, col)
            else
                local x1 = dc > 0 and cx or cx - half
                K.fill(bb, x1, cy - hw, half + 1, wd, col)
            end
        end
        for k, t in ipairs(P.th) do
            -- outline first, then the inside of every square in its own colour
            for pass = 1, 2 do
                for i, q in ipairs(t) do
                    local col = pass == 1 and EDGE or (i <= fill[k] and (done and MERC_DONE or MERC) or TUBE)
                    local wd = pass == 1 and tw + 8 or tw
                    if t[i - 1] then halfTube(q, t[i - 1], wd, col) end
                    if t[i + 1] then halfTube(q, t[i + 1], wd, col) end
                    local cx, cy = centre(q)
                    local rad = (i == 1 and bulb or math.floor(tw / 2)) + (pass == 1 and 4 or 0)
                    K.circle(bb, cx, cy, rad, col)
                end
                -- the far end is rounded off
            end
        end
        for r = 1, N do for c = 1, N do
            if dry[r][c] and not full(r, c) then
                local cx, cy = x0 + ox + (c - 1) * cell + half, y0 + oy + (r - 1) * cell + half
                local q = math.floor(cell * 0.16)
                K.line(bb, cx - q, cy - q, cx + q, cy + q, 3, K.BLACK)
                K.line(bb, cx - q, cy + q, cx + q, cy - q, 3, K.BLACK)
            end
        end end
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        st:saveSetting("game", not done and { p = { th = P.th, rowN = P.rowN, colN = P.colN, fill = P.fill }, fill = fill, dry = dry } or nil)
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
    -- tap: fill the thermometer up to this square; tap its last filled square again to take one away
    local function tapCell(r, c)
        if done or not r then return end
        local o = own[r][c]
        if not o then return end
        local k, i = o[1], o[2]
        table.insert(undo, { k = k, f = fill[k] })
        fill[k] = (fill[k] == i) and i - 1 or i
        for j = 1, fill[k] do local q = P.th[k][j] dry[q[1]][q[2]] = nil end
        changed()
    end
    local function holdCell(r, c)
        if done or not r then return end
        if full(r, c) then return tapCell(r, c) end
        table.insert(undo, { r = r, c = c, dry = dry[r][c] })
        dry[r][c] = not dry[r][c] or nil
        save(); G.redraw()
    end
    local saved = st:readSetting("game")
    local okSaved = false
    if type(saved) == "table" and type(saved.p) == "table" and type(saved.p.th) == "table" and type(saved.fill) == "table" then
        okSaved = pcall(function()
            setPuzzle(saved.p)
            fill = {}
            for k = 1, #P.th do fill[k] = tonumber(saved.fill[k]) or 0 end
            if type(saved.dry) == "table" then for r = 1, N do dry[r] = saved.dry[r] or {} end end
        end)
    end
    if not okSaved then newPuzzle() end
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
    G = K.game{ title = "Thermometers", color = K.rgb(0xC0, 0x39, 0x2B), square = true, paint = paint, on_close = on_close,
        tap = function(tx, ty) tapCell(cellAt(tx, ty)) end,
        hold = function(tx, ty) holdCell(cellAt(tx, ty)) end,
        rows = {
        { { text = "New puzzle", callback = function() fresh() end },
          { text = "Size…", callback = function() K.choose("Puzzle size", LEVELS, function(i) level = i; fresh() end) end },
          { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            if u.k then fill[u.k] = u.f else dry[u.r][u.c] = u.dry end
            save(); status(); G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            for k = 1, #P.th do
                if fill[k] ~= P.fill[k] then
                    table.insert(undo, { k = k, f = fill[k] })
                    fill[k] = P.fill[k]
                    return changed()
                end
            end
          end },
          { text = "Clear", callback = function()
            if done then return end
            for k = 1, #P.th do fill[k] = 0 end
            for r = 1, N do dry[r] = {} end
            undo = {}
            save(); status(); G.redraw(true)
          end } } } }
    status(); G.show()
end
