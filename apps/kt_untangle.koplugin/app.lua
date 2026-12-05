-- Untangle: move the points until no two lines cross
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("untangle")
    local LINES = { 5, 6, 7, 8 }
    local LEVELS = { "Easy · 10 points", "Medium · 15 points", "Hard · 21 points", "Expert · 28 points" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0, 0 }
    local P, edges, sel, done, moves, bad, ncross, undo, best
    local G
    local function newPuzzle()
        local _, ed = E.generate(LINES[level])
        edges = ed
        local n = 0
        for _, e in ipairs(ed) do n = math.max(n, e[1], e[2]) end
        repeat
            P = E.scatter(n)
            bad, ncross = E.crossings(P, edges)
        until ncross > 0
        sel, done, moves, undo = nil, false, 0, {}
        best = ncross
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game")
        else
            local pts = {}
            for i, p in ipairs(P) do pts[i] = { p[1], p[2] } end
            st:saveSetting("game", { level = level, P = pts, edges = edges, moves = moves })
        end
        st:flush()
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Untangled in %d moves! ★  New for another", moves)) end
        G.set(string.format("%s · %d crossing%s · %d moves%s", LEVELS[level], ncross, ncross == 1 and "" or "s", moves,
            sel and " · tap its new spot" or ""))
    end
    local function geom(w, h)
        local s = math.min(w, h) - 60
        return s, math.floor((w - s) / 2), math.floor((h - s) / 2)
    end
    local function paint(bb, x, y, w, h)
        local s, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xFA, 0xF8, 0xF2))
        local function at(i) return x + ox + P[i][1] * s, y + oy + P[i][2] * s end
        -- the moving point's lines are drawn thicker
        for k, e in ipairs(edges) do
            local x1, y1 = at(e[1])
            local x2, y2 = at(e[2])
            local hot = sel and (e[1] == sel or e[2] == sel)
            local col = done and K.C.green or (bad[k] and K.C.red or K.rgb(0x40, 0x40, 0x48))
            K.line(bb, x1, y1, x2, y2, hot and 7 or (bad[k] and 5 or 4), col)
        end
        local r = math.max(20, math.floor(s / 34))
        for i = 1, #P do
            local px, py = at(i)
            if i == sel then K.circle(bb, px, py, r + 12, K.C.orange) end
            K.circle(bb, px, py, r + 3, K.BLACK)
            K.circle(bb, px, py, r, done and K.C.lgreen or K.C.lyellow)
        end
    end
    local function nearest(tx, ty)
        local s, ox, oy = geom(G.bw, G.bh)
        local best_i, bd = nil, (math.max(44, s / 18)) ^ 2
        for i = 1, #P do
            local dx, dy = tx - (ox + P[i][1] * s), ty - (oy + P[i][2] * s)
            local q = dx * dx + dy * dy
            if q < bd then best_i, bd = i, q end
        end
        return best_i
    end
    local function tap(tx, ty)
        if done then return end
        local i = nearest(tx, ty)
        if i and (not sel or i == sel) then
            if sel == i then sel = nil else sel = i end
            status(); return G.redraw()
        end
        if not sel then
            if i then sel = i; status(); return G.redraw() end
            return
        end
        if i then sel = i; status(); return G.redraw() end
        -- move the picked point here
        local s, ox, oy = geom(G.bw, G.bh)
        local nx = math.max(0, math.min(1, (tx - ox) / s))
        local ny = math.max(0, math.min(1, (ty - oy) / s))
        undo[#undo + 1] = { sel, P[sel][1], P[sel][2] }
        P[sel] = { nx, ny }
        moves = moves + 1
        sel = nil
        bad, ncross = E.crossings(P, edges)
        if ncross == 0 then done = true; solved[level] = solved[level] + 1 end
        save(); status(); G.redraw(done)
    end
    local saved = st:readSetting("game")
    local resumed = false
    if type(saved) == "table" and saved.level == level and type(saved.P) == "table" and type(saved.edges) == "table" then
        P, edges, moves = saved.P, saved.edges, tonumber(saved.moves) or 0
        bad, ncross = E.crossings(P, edges)
        sel, done, undo = nil, false, {}
        resumed = true
    end
    if not resumed then newPuzzle() end
    local build
    local function fresh() newPuzzle(); save(); status(); G.redraw(true) end
    build = function()
        G = K.game{ title = "Untangle", color = K.rgb(0x3A, 0x4A, 0x6A), square = true, paint = paint, tap = tap, on_close = on_close, rows = {
            { { text = "Undo", callback = function()
                local u = table.remove(undo)
                if not u or done then return end
                P[u[1]] = { u[2], u[3] }
                moves = moves + 1
                bad, ncross = E.crossings(P, edges)
                sel = nil
                save(); status(); G.redraw()
              end },
              { text = "New", callback = fresh },
              { text = "Level…", callback = function()
                local names = {}
                for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and ("  ✓" .. solved[i]) or "") end
                K.choose("Level", names, function(i) level = i; fresh() end)
              end } } } }
        status(); G.show()
    end
    build()
end
