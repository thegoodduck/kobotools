-- Kuromasu: Place black cells so each number sees exactly that many cells in its row and column. Levels
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("kuromasu")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level", 1)
    if not okn(level, 1, 1e6) then level = 1 end -- a damaged level starts over at 1
    local N, clue, s, G, won
    local D4 = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    local function inb(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    local function seen(black, r, c)
        local n = 1
        for _, d in ipairs(D4) do local rr, cc = r + d[1], c + d[2]; while inb(rr, cc) and not black[rr][cc] do n = n + 1; rr, cc = rr + d[1], cc + d[2] end end
        return n
    end
    local function whiteConnected(black)
        local start, total = nil, 0
        for r = 1, N do for c = 1, N do if not black[r][c] then total = total + 1; start = start or { r, c } end end end
        local vis, q, qi = { [start[1] * 20 + start[2]] = true }, { start }, 1
        while qi <= #q do
            local p = q[qi]; qi = qi + 1
            for _, d in ipairs(D4) do local rr, cc = p[1] + d[1], p[2] + d[2]; if inb(rr, cc) and not black[rr][cc] and not vis[rr * 20 + cc] then vis[rr * 20 + cc] = true; q[#q + 1] = { rr, cc } end end
        end
        return #q == total
    end
    local function setup()
        N = math.min(9, 5 + math.floor((level - 1) / 2))
        for _ = 1, 200 do
            local black = {}
            for r = 1, N do black[r] = {} end
            for _ = 1, math.floor(N * N * 0.22) do
                local r, c = math.random(N), math.random(N)
                local ok = true
                for _, d in ipairs(D4) do local rr, cc = r + d[1], c + d[2]; if inb(rr, cc) and black[rr][cc] then ok = false end end
                if ok then black[r][c] = true; if not whiteConnected(black) then black[r][c] = nil end end
            end
            clue = {}
            for r = 1, N do clue[r] = {} end
            local whites = {}
            for r = 1, N do for c = 1, N do if not black[r][c] then whites[#whites + 1] = { r, c } end end end
            K.shuffle(whites)
            local nc = math.max(4, math.floor(N * N * math.max(0.18, 0.32 - level * 0.015)))
            for i = 1, math.min(nc, #whites) do local p = whites[i]; clue[p[1]][p[2]] = seen(black, p[1], p[2]) end
            break
        end
        s = {}
        for r = 1, N do s[r] = {} for c = 1, N do s[r][c] = 0 end end
        won = false
    end
    local function check()
        local black = {}
        for r = 1, N do black[r] = {} for c = 1, N do black[r][c] = s[r][c] == 1 or nil end end
        for r = 1, N do for c = 1, N do
            if black[r][c] then for _, d in ipairs(D4) do local rr, cc = r + d[1], c + d[2]; if inb(rr, cc) and black[rr][cc] then return false end end end
            if clue[r][c] and seen(black, r, c) ~= clue[r][c] then return false end
        end end
        return whiteConnected(black)
    end
    local function status() G.set(won and ("Level " .. level .. " solved! ★ Next ▶") or ("Level " .. level .. " · " .. N .. "×" .. N .. " · tap: black → dot → clear")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        local black = {}
        for r = 1, N do black[r] = {} for c = 1, N do black[r][c] = s[r][c] == 1 or nil end end
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local v = s[r][c]
            K.box(bb, ax, ay, gr.cell, gr.cell, v == 1 and K.DARK or K.WHITE, K.GRAY, 1)
            if clue[r][c] then
                local n = seen(black, r, c)
                K.circle(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.4, n == clue[r][c] and K.C.lgreen or (n < clue[r][c] and K.C.lred or K.C.lyellow))
                K.drawText(bb, clue[r][c], math.floor(gr.cell * 0.5), ax, ay, gr.cell, gr.cell, K.BLACK, true)
            elseif v == 2 then K.circle(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.1, K.C.blue) end
        end end
        K.border(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, 3, K.BLACK)
    end
    local function tap(tx, ty)
        if won then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r or clue[r][c] then return end
        s[r][c] = (s[r][c] + 1) % 3
        if check() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    setup()
    local U = K.undo(function() return { s } end)
    G = K.game{ keep = { app = "kuromasu",
        get = function() if won then return nil end return { level = level, N = N, clue = clue, s = s } end,
        set = function(t)
            if t.level ~= level or t.N ~= N or type(t.s) ~= "table" or type(t.clue) ~= "table" or #t.s ~= t.N then return false end
            -- a damaged saved puzzle is checked whole (every cell 0-2, every clue a count the grid allows)
            -- so ktkit sets up a fresh one instead of the board failing to paint
            for r = 1, N do
                local row, cr = t.s[r], t.clue[r]
                if type(row) ~= "table" or (cr ~= nil and type(cr) ~= "table") then return false end
                for c = 1, N do
                    if not okn(row[c], 0, 2) then return false end
                    if cr and cr[c] ~= nil and not okn(cr[c], 1, 2 * N - 1) then return false end
                end
            end
            N, clue, s, won = t.N, t.clue, t.s, false; for r = 1, N do clue[r] = clue[r] or {} end
        end },
        title = "Kuromasu", color = K.C.purple, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if won then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do for c = 1, N do s[r][c] = 0 end end won = false; status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if won then G.set("Solved! Tap Next for a new puzzle"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Kuromasu", "Blacken some squares so that:\n\n• Each number equals how many white squares it can see in its row and column, counting itself, until a black square or the edge blocks the view.\n• Black squares never touch side by side.\n• All white squares stay connected.\n• Numbered squares stay white.\n\nNumber colours: green = exactly right, red = sees too few, yellow = too many.") end } } } }
    status(); G.show()
end
