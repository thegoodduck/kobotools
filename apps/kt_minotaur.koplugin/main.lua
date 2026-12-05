-- Minotaur Maze: Escape the maze: the Minotaur takes two steps toward you for each of yours. Levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.minotaur = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("minotaur")
    local level = st:readSetting("level", 1)
    local N, wallR, wallD, th, mi, ex, moves, state, par, G -- wallR[r][c]: wall on right of cell; wallD: below
    local DIRS = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
    local function open(r, c, d)
        local rr, cc = r + d[1], c + d[2]
        if rr < 1 or rr > N or cc < 1 or cc > N then return false end
        if d[2] == 1 then return not wallR[r][c] elseif d[2] == -1 then return not wallR[r][cc] elseif d[1] == 1 then return not wallD[r][c] else return not wallD[rr][c] end
    end
    local function miStep(mr, mc, tr, tc)
        -- the minotaur prefers horizontal moves toward Theseus, then vertical
        for _ = 1, 2 do
            if tc ~= mc and open(mr, mc, { 0, tc > mc and 1 or -1 }) then mc = mc + (tc > mc and 1 or -1)
            elseif tr ~= mr and open(mr, mc, { tr > mr and 1 or -1, 0 }) then mr = mr + (tr > mr and 1 or -1) end
        end
        return mr, mc
    end
    local function solve()
        local start = th[1] * 1e6 + th[2] * 1e4 + mi[1] * 100 + mi[2]
        local dist = { [start] = 0 }
        local q, h = { { th[1], th[2], mi[1], mi[2] } }, 1
        while h <= #q do
            local s = q[h]; h = h + 1
            local k = s[1] * 1e6 + s[2] * 1e4 + s[3] * 100 + s[4]
            for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { 0, 0 } }) do
                if (d[1] == 0 and d[2] == 0) or open(s[1], s[2], d) then
                    local tr, tc = s[1] + d[1], s[2] + d[2]
                    if tr == ex[1] and tc == ex[2] then return dist[k] + 1 end
                    local mr, mc = miStep(s[3], s[4], tr, tc)
                    if not (mr == tr and mc == tc) then
                        local nk = tr * 1e6 + tc * 1e4 + mr * 100 + mc
                        if not dist[nk] then dist[nk] = dist[k] + 1; q[#q + 1] = { tr, tc, mr, mc } end
                    end
                end
            end
        end
    end
    local function setup()
        N = math.min(9, 5 + math.floor(level / 3))
        for _ = 1, 400 do
            wallR, wallD = {}, {}
            for r = 1, N do wallR[r], wallD[r] = {}, {} for c = 1, N do wallR[r][c] = math.random() < 0.28; wallD[r][c] = math.random() < 0.28 end end
            th = { math.random(N), math.random(N) }
            mi = { math.random(N), math.random(N) }
            ex = ({ { 1, math.random(N) }, { N, math.random(N) }, { math.random(N), 1 }, { math.random(N), N } })[math.random(4)]
            if not (th[1] == mi[1] and th[2] == mi[2]) and not (th[1] == ex[1] and th[2] == ex[2]) and math.abs(th[1] - mi[1]) + math.abs(th[2] - mi[2]) > 2 then
                local p = solve()
                if p and p >= math.min(25, 4 + level * 2) then par = p; break end
                if p then par = p end
            end
        end
        moves, state = 0, "play"
    end
    local function status()
        if state == "won" then G.set(string.format("Escaped in %d moves (best %d)! → Next", moves, par or 0))
        elseif state == "lost" then G.set("The Minotaur caught you! Restart")
        else G.set(string.format("Level %d   moves %d   (solvable in %d)", level, moves, par or 0)) end
    end
    local startTh, startMi
    local function move(d)
        if state ~= "play" then return end
        if not (d[1] == 0 and d[2] == 0) and not open(th[1], th[2], d) then return end
        th = { th[1] + d[1], th[2] + d[2] }
        moves = moves + 1
        if th[1] == ex[1] and th[2] == ex[2] then state = "won"; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1
        else
            local mr, mc = miStep(mi[1], mi[2], th[1], th[2])
            mi = { mr, mc }
            if mr == th[1] and mc == th[2] then state = "lost" end
        end
        status(); G.redraw(state ~= "play")
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        K.fill(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, K.C.lbrown)
        local ax, ay = gr.xy(ex[1], ex[2])
        K.fill(bb, x + ax + 4, y + ay + 4, gr.cell - 8, gr.cell - 8, K.C.lgreen)
        K.drawText(bb, "EXIT", math.floor(gr.cell * 0.25), x + ax, y + ay, gr.cell, gr.cell, K.C.green, true)
        for r = 1, N do for c = 1, N do
            local bx, by = gr.xy(r, c)
            bx, by = x + bx, y + by
            if wallR[r][c] and c < N then K.fill(bb, bx + gr.cell - 4, by - 2, 8, gr.cell + 4, K.C.brown) end
            if wallD[r][c] and r < N then K.fill(bb, bx - 2, by + gr.cell - 4, gr.cell + 4, 8, K.C.brown) end
        end end
        K.border(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, 8, K.C.brown)
        local tx, ty = gr.xy(th[1], th[2])
        K.disc(bb, x + tx + gr.cell / 2, y + ty + gr.cell / 2, gr.cell * 0.35, K.C.blue, K.BLACK, 3)
        K.drawText(bb, "T", math.floor(gr.cell * 0.4), x + tx, y + ty, gr.cell, gr.cell, K.WHITE, true)
        local mx, my = gr.xy(mi[1], mi[2])
        K.disc(bb, x + mx + gr.cell / 2, y + my + gr.cell / 2, gr.cell * 0.38, K.C.red, K.BLACK, 3)
        K.drawText(bb, "M", math.floor(gr.cell * 0.4), x + mx, y + my, gr.cell, gr.cell, K.WHITE, true)
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local px, py = gr.xy(th[1], th[2])
        px, py = px + gr.cell / 2, py + gr.cell / 2
        local dx, dy = tx - px, ty - py
        if math.abs(dx) < gr.cell / 2 and math.abs(dy) < gr.cell / 2 then move({ 0, 0 }) return end
        if math.abs(dx) > math.abs(dy) then move({ 0, dx > 0 and 1 or -1 }) else move({ dy > 0 and 1 or -1, 0 }) end
    end
    G = {}
    setup()
    startTh, startMi = K.copy(th), K.copy(mi)
    local U = K.undo(function() return { th = th, mi = mi, moves = moves, state = state } end, 300, function(t) th, mi, moves, state = t.th, t.mi, t.moves, t.state end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup) -- new level: fresh history
    move = U.wrap(move)
    G = K.game{ keep = { app = "minotaur",
        get = function() if state == "won" then return nil end return { state = state, level = level, N = N, wallR = wallR, wallD = wallD, th = th, mi = mi, ex = ex, moves = moves, par = par, sth = startTh, smi = startMi } end,
        set = function(t) if t.level ~= level or type(t.wallR) ~= "table" or type(t.th) ~= "table" or type(t.mi) ~= "table" then return false end N, wallR, wallD, th, mi, ex, moves, par, state = t.N, t.wallR, t.wallD, t.th, t.mi, t.ex, t.moves or 0, t.par, t.state == "lost" and "lost" or "play"; startTh, startMi = t.sth or startTh, t.smi or startMi end },
        title = "Minotaur Maze", color = K.C.brown, square = true, paint = paint, tap = tap, on_close = on_close,
        on_swipe = function(d) if d == "north" then move(DIRS[1]) elseif d == "south" then move(DIRS[2]) elseif d == "west" then move(DIRS[3]) elseif d == "east" then move(DIRS[4]) end end,
        rows = { { { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "Wait", callback = function() move({ 0, 0 }) end },
            { text = "Restart", callback = function() th, mi = K.copy(startTh), K.copy(startMi); moves, state = 0, "play"; status(); G.redraw(true) end },
            { text = "Next ▶", callback = function() if state == "won" then level = level + 1 end setup(); startTh, startMi = K.copy(th), K.copy(mi); status(); G.redraw(true) end },
            { text = "Rules", callback = function() K.viewer("Minotaur Maze", "You are T (blue). Reach the EXIT. After each of your moves, the Minotaur (M, red) takes two steps toward you — trying a horizontal step first, then vertical — but walls stop it. Use walls to trap it. You may also wait a turn (tap yourself or Wait).") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_minotaur", is_doc_only = false }
