-- Colour Lines: Move balls to make lines of five; classic 9x9 strategy game
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("lines")
    local N, NC = 9, 7
    local g, nextb, sel, score, best, over, G
    best = st:readSetting("best", 0)
    if type(best) ~= "number" or best < 0 then best = 0 end -- a damaged record reads as none
    local function empties() local e = {} for r = 1, N do for c = 1, N do if g[r][c] == 0 then e[#e + 1] = { r, c } end end end return e end
    local function clearLines(r0, c0)
        local v = g[r0][c0]
        if v == 0 then return 0 end
        local kill = {}
        for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 } }) do
            local line = { { r0, c0 } }
            for s = -1, 1, 2 do
                local r, c = r0 + d[1] * s, c0 + d[2] * s
                while r >= 1 and r <= N and c >= 1 and c <= N and g[r][c] == v do line[#line + 1] = { r, c }; r, c = r + d[1] * s, c + d[2] * s end
            end
            if #line >= 5 then for _, p in ipairs(line) do kill[p[1] * 10 + p[2]] = p end end
        end
        local n = 0
        for _, p in pairs(kill) do g[p[1]][p[2]] = 0; n = n + 1 end
        return n
    end
    local function newNext() nextb = { math.random(NC), math.random(NC), math.random(NC) } end
    local function drop()
        for _, col in ipairs(nextb) do
            local e = empties()
            if #e == 0 then break end
            local p = e[math.random(#e)]
            g[p[1]][p[2]] = col
            local n = clearLines(p[1], p[2])
            if n > 0 then score = score + n * 2 end
        end
        newNext()
        if #empties() == 0 then over = true end
    end
    local function setup()
        g = {} for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = 0 end end
        score, sel, over = 0, nil, false
        newNext(); drop(); newNext(); drop()
    end
    local function reach(r1, c1, r2, c2)
        local seen, q = { [r1 * 10 + c1] = true }, { { r1, c1 } }
        while #q > 0 do
            local p = table.remove(q, 1)
            if p[1] == r2 and p[2] == c2 then return true end
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                local r, c = p[1] + d[1], p[2] + d[2]
                if r >= 1 and r <= N and c >= 1 and c <= N and not seen[r * 10 + c] and g[r][c] == 0 then seen[r * 10 + c] = true; q[#q + 1] = { r, c } end
            end
        end
        return false
    end
    local function status()
        local s = over and ("Game over! Score " .. score .. "  (best " .. best .. ")") or ("Score " .. score .. "   Best " .. best)
        G.set(s)
    end
    local function paint(bb, x, y, w, h)
        local top = 90
        K.drawTextL(bb, "Next:", 30, x + 10, y + 25, K.BLACK, true)
        for i, c in ipairs(nextb) do K.disc(bb, x + 160 + i * 80, y + 45, 30, K.SEQ[c], K.BLACK, 3) end
        local gr = K.grid(w, h - top, N, N)
        for r = 1, N do for c = 1, N do
            local cx, cy = gr.xy(r, c)
            cx, cy = x + cx, y + top + cy
            K.box(bb, cx, cy, gr.cell, gr.cell, (sel and sel[1] == r and sel[2] == c) and K.C.lyellow or K.GRAY_E, K.GRAY, 2)
            if g[r][c] > 0 then K.disc(bb, cx + math.floor(gr.cell / 2), cy + math.floor(gr.cell / 2), math.floor(gr.cell * 0.4), K.SEQ[g[r][c]], K.BLACK, 3) end
        end end
    end
    -- undo the last moves (board, next balls, score); selecting a ball isn't a move
    local U = K.undo(function() return { g = g, nextb = nextb, score = score, over = over } end, 50,
        function(t) g, nextb, score, over, sel = t.g, t.nextb, t.score, t.over, nil end)
    local tap
    tap = U.wrap(function(tx, ty)
        if over then return end
        local gr = K.grid(G.bw, G.bh - 90, N, N)
        local r, c = gr.hit(tx, ty - 90)
        if not r then return end
        if g[r][c] > 0 then sel = { r, c }
        elseif sel then
            if reach(sel[1], sel[2], r, c) then
                g[r][c] = g[sel[1]][sel[2]]; g[sel[1]][sel[2]] = 0
                sel = nil
                local n = clearLines(r, c)
                if n > 0 then score = score + n * 2 else drop() end
                if score > best then best = score; st:saveSetting("best", best); st:flush() end
            else G.set("No path there!"); return G.redraw() end
        end
        status(); G.redraw()
    end)
    setup()
    G = K.game{ keep = { app = "lines",
        get = function() if over then return nil end return { g = g, nextb = nextb, score = score } end,
        set = function(t)
            -- a damaged saved game (bad balls or score) is dropped for a new one
            local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
            if type(t.g) ~= "table" or type(t.nextb) ~= "table" or (t.score ~= nil and not okn(t.score, 0, math.huge)) then return false end
            for r = 1, N do
                if type(t.g[r]) ~= "table" then return false end
                for c = 1, N do if not okn(t.g[r][c], 0, NC) then return false end end
            end
            for i = 1, 3 do if not okn(t.nextb[i], 1, NC) then return false end end
            g, nextb, score, sel, over = t.g, t.nextb, t.score or 0, nil, false end },
        title = "Colour Lines", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "↶ Undo", callback = function()
              if U.pop() then status() else G.set("Nothing to undo.") end
              G.redraw() end },
          { text = "New game", callback = function() setup(); U.reset(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Colour Lines", "Tap a ball, then an empty cell it can reach (path of empty cells). Lines of 5+ of one colour (also diagonal) disappear and score. After a move that doesn't clear, 3 new balls appear (shown as Next). The game ends when the board is full.") end } } } }
    status(); G.show()
end
