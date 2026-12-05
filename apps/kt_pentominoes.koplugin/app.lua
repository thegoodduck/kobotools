-- Pentominoes: fit all twelve pieces into the rectangle. Pick a piece, turn or flip it, tap where it goes
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    local st = K.settings("pentominoes")
    local solved = st:readSetting("solved") or {}
    local bi = st:readSetting("board") or 1
    local bd, b, placed, cur, orient, done, G, build
    -- placed[k] = { rot, flip, r, c } ; orient[k] = { rot, flip } ; cur = selected piece
    local function shapeOf(k) local o = orient[k] return E.shape(k, o[1], o[2]) end
    local function reset()
        bd = E.BOARDS[bi]
        b = E.blank(bd)
        placed, orient, cur, done = {}, {}, nil, false
        for k = 1, 12 do orient[k] = { 0, false } end
    end
    local function rebuild()
        b = E.blank(bd)
        for k, p in pairs(placed) do E.put(bd, b, E.shape(k, p[1], p[2]), p[3], p[4], k) end
    end
    local function count() local n = 0 for _ in pairs(placed) do n = n + 1 end return n end
    local function save()
        st:saveSetting("board", bi)
        st:saveSetting("solved", solved)
        local pl = {}
        for k, p in pairs(placed) do pl[#pl + 1] = { k, p[1], p[2] and 1 or 0, p[3], p[4] } end
        local orr = {}
        for k = 1, 12 do orr[k] = { orient[k][1], orient[k][2] and 1 or 0 } end
        st:saveSetting("game", not done and { board = bi, placed = pl, orient = orr } or nil)
        st:flush()
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set("Solved! ★  Every piece fits · New to clear the board") end
        G.set(string.format("%s · %d of 12 placed · solved %d", bd.name, count(), solved[bi] or 0))
    end

    -- ---------------------------------------------------------------- layout: board on top, the twelve pieces below
    local function geom(w, h)
        local cell = math.floor(math.min((w - 20) / bd.C, (h * 0.5) / bd.R))
        local bx = math.floor((w - cell * bd.C) / 2)
        local by = 10
        local py = by + cell * bd.R + 24
        local pw = math.floor((w - 20) / 6)
        local ph = math.floor((h - py - 10) / 2)
        return cell, bx, by, py, pw, ph
    end
    local GRID = K.rgb(0xC8, 0xC0, 0xB0)
    local function paint(bb, x, y, w, h)
        local cell, bx, by, py, pw, ph = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xFA, 0xF6, 0xEE))
        -- board
        for r = 1, bd.R do for c = 1, bd.C do
            local v = b[(r - 1) * bd.C + c]
            local cx, cy = x + bx + (c - 1) * cell, y + by + (r - 1) * cell
            if v == "#" then K.fill(bb, cx, cy, cell, cell, K.rgb(0x50, 0x48, 0x40))
            elseif v then
                K.fill(bb, cx, cy, cell, cell, K.SEQ[v])
            else
                K.fill(bb, cx, cy, cell, cell, K.WHITE)
                K.border(bb, cx, cy, cell, cell, 1, GRID)
            end
        end end
        -- piece outlines on the board: dark lines between different pieces
        for r = 1, bd.R do for c = 1, bd.C do
            local v = b[(r - 1) * bd.C + c]
            local cx, cy = x + bx + (c - 1) * cell, y + by + (r - 1) * cell
            if v and v ~= "#" then
                if c == bd.C or b[(r - 1) * bd.C + c + 1] ~= v then K.fill(bb, cx + cell - 2, cy, 3, cell, K.BLACK) end
                if c == 1 or b[(r - 1) * bd.C + c - 1] ~= v then K.fill(bb, cx - 1, cy, 3, cell, K.BLACK) end
                if r == bd.R or b[r * bd.C + c] ~= v then K.fill(bb, cx, cy + cell - 2, cell, 3, K.BLACK) end
                if r == 1 or b[(r - 2) * bd.C + c] ~= v then K.fill(bb, cx, cy - 1, cell, 3, K.BLACK) end
                if v == cur then K.fill(bb, cx + math.floor(cell / 2) - 4, cy + math.floor(cell / 2) - 4, 8, 8, K.WHITE) end
            end
        end end
        K.border(bb, x + bx - 3, y + by - 3, cell * bd.C + 6, cell * bd.R + 6, 3, K.BLACK)
        -- the pieces tray
        for k = 1, 12 do
            local col, row = (k - 1) % 6, math.floor((k - 1) / 6)
            local tx, ty = x + 10 + col * pw, y + py + row * ph
            local isCur = cur == k
            K.rbox(bb, tx + 4, ty + 4, pw - 8, ph - 8, isCur and K.C.lyellow or K.WHITE, isCur and K.C.orange or GRID, isCur and 4 or 2, 12)
            K.drawTextL(bb, E.NAMES[k], 22, tx + 14, ty + 10, K.GRAY)
            if placed[k] then
                K.drawText(bb, "on board", 20, tx, ty + ph - 40, pw, 28, K.GRAY)
            end
            local o = shapeOf(k)
            local sc = math.floor(math.min((pw - 30) / 5, (ph - 50) / 5))
            local ox = tx + math.floor((pw - o.w * sc) / 2)
            local oy = ty + 20 + math.floor((ph - 50 - o.h * sc) / 2)
            for _, p in ipairs(o) do
                local px, pyy = ox + p[2] * sc, oy + p[1] * sc
                K.fill(bb, px, pyy, sc, sc, placed[k] and K.rgb(0xD8, 0xD8, 0xD8) or K.SEQ[k])
                K.border(bb, px, pyy, sc, sc, 1, placed[k] and K.rgb(0xB0, 0xB0, 0xB0) or K.BLACK)
            end
        end
    end

    -- ---------------------------------------------------------------- actions
    local function checkDone()
        if count() == 12 then
            done = true
            solved[bi] = (solved[bi] or 0) + 1
            cur = nil
        end
    end
    local function after(full) save(); status(); G.redraw(full) end
    local function lift(k)
        placed[k] = nil
        rebuild()
    end
    local function placeAt(k, r, c)
        -- the piece covers the tapped square: try every square of it there, nearest to its middle first
        local o = shapeOf(k)
        local cand = {}
        for _, p in ipairs(o) do
            local ar, ac = r - p[1], c - p[2]
            local d = (p[1] - (o.h - 1) / 2) ^ 2 + (p[2] - (o.w - 1) / 2) ^ 2
            cand[#cand + 1] = { ar, ac, d }
        end
        table.sort(cand, function(a, b2) return a[3] < b2[3] end)
        for _, q in ipairs(cand) do
            if E.fits(bd, b, o, q[1], q[2]) then
                placed[k] = { orient[k][1], orient[k][2], q[1], q[2] }
                rebuild()
                return true
            end
        end
        return false
    end
    local function tap(tx, ty)
        if done then return end
        local cell, bx, by, py, pw, ph = geom(G.bw, G.bh)
        if ty >= py then
            local col, row = math.floor((tx - 10) / pw), math.floor((ty - py) / ph)
            if col < 0 or col > 5 or row < 0 or row > 1 then return end
            local k = row * 6 + col + 1
            if cur == k then cur = nil else cur = k end
            return after()
        end
        local c, r = math.floor((tx - bx) / cell) + 1, math.floor((ty - by) / cell) + 1
        if r < 1 or r > bd.R or c < 1 or c > bd.C then return end
        local v = b[(r - 1) * bd.C + c]
        if v == "#" then return end
        if v then
            -- tap a placed piece: pick it up (it stays selected, ready to go elsewhere)
            lift(v); cur = v
            return after()
        end
        if not cur then return status("Pick a piece from the tray first") end
        local k = cur
        if placed[k] then lift(k) end
        if placeAt(k, r, c) then
            -- move on to the next piece still in the tray
            cur = nil
            for d = 1, 12 do local j = (k + d - 1) % 12 + 1 if not placed[j] then cur = j break end end
            checkDone()
            return after(done)
        end
        status("It doesn't fit there: turn it, flip it or try another square")
        G.redraw()
    end
    local function turn(dr, flip)
        if not cur or done then return status("Pick a piece first") end
        local o = orient[cur]
        if flip then o[2] = not o[2] else o[1] = (o[1] + dr) % 4 end
        if placed[cur] then
            -- turning a piece on the board: put it back in the tray
            lift(cur)
        end
        after()
    end
    local function hint()
        if done then return end
        local InfoMessage = require("ui/widget/infomessage")
        local m = InfoMessage:new{ text = "Looking for a way…" }
        UIManager:show(m)
        UIManager:forceRePaint()
        local used = {}
        for k in pairs(placed) do used[k] = true end
        local sol, cut = E.solve(bd, b, used, 120000)
        UIManager:close(m)
        if not sol then
            return status(cut and "No way found in time: try again with a few more pieces placed" or "No solution with those pieces where they are: move one")
        end
        local p = sol[1]
        if not p then return end
        -- find the turn/flip that matches the solver's orientation
        for f = 0, 1 do for rot = 0, 3 do
            local o = E.shape(p[1], rot, f == 1)
            if o.key == p[2].key then
                orient[p[1]] = { rot, f == 1 }
                placed[p[1]] = { rot, f == 1, p[3], p[4] }
                rebuild()
                cur = p[1]
                checkDone()
                after(done)
                if done then return status() end
                return status("Hint: the " .. E.NAMES[p[1]] .. " goes here")
            end
        end end
    end

    -- restore
    reset()
    local saved = st:readSetting("game")
    if type(saved) == "table" and saved.board == bi and type(saved.placed) == "table" then
        pcall(function()
            for k, q in ipairs(saved.orient or {}) do orient[k] = { tonumber(q[1]) or 0, q[2] == 1 } end
            for _, q in ipairs(saved.placed) do placed[q[1]] = { q[2], q[3] == 1, q[4], q[5] } end
            rebuild()
        end)
    end
    build = function()
        G = K.game{ title = "Pentominoes", color = K.rgb(0x6A, 0x3A, 0x8A), paint = paint, tap = tap, on_close = on_close, rows = {
            { { text = "⟲ Turn", callback = function() turn(-1) end },
              { text = "⟳ Turn", callback = function() turn(1) end },
              { text = "⇋ Flip", callback = function() turn(0, true) end },
              { text = "Hint", callback = hint } },
            { { text = "New", callback = function() reset(); after(true) end },
              { text = "Board…", callback = function()
                local names = {}
                for i, x in ipairs(E.BOARDS) do names[i] = x.name .. ((solved[i] or 0) > 0 and ("  ✓" .. solved[i]) or "") end
                K.choose("Board", names, function(i)
                    bi = i; reset(); save()
                    local old = G
                    build()
                    UIManager:close(old.root)
                end)
              end } } } }
        status(); G.show()
    end
    build()
end
