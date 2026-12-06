-- Push Five: take an edge cube, push it back in from another end; five of your marks in a line wins
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("pushfive")
    local MODES = { "vs computer · Easy", "vs computer · Medium", "vs computer · Hard", "2 players" }
    local mode = st:readSetting("mode") or 2
    local tally = st:readSetting("tally") or { w = 0, l = 0, d = 0 }
    local MAXPLY = 150
    local b, turn, sel, history, over, busy, last, line, ply, first
    local G
    local INK = K.rgb(0x18, 0x18, 0x20)
    local MARK = { "✕", "◯" }
    local MCOL = { K.C.red, K.C.blue }
    local NAMES = { "Crosses", "Rings" }

    local function vsCPU() return mode <= 3 end
    local function cpuTurn() return vsCPU() and turn == 2 end
    local function status(m)
        if m then return G.set(m) end
        if over then
            local t
            if over == 0 then t = "Draw: " .. MAXPLY .. " moves without five in a line"
            elseif vsCPU() then t = (over == 1) and "You win! ★" or "The computer wins"
            else t = NAMES[over] .. " win! ★" end
            if vsCPU() then t = t .. string.format("  (won %d · lost %d · drawn %d)", tally.w, tally.l, tally.d) end
            return G.set(t)
        end
        if busy then return G.set("The computer is thinking…") end
        local who = vsCPU() and "Your move (✕)" or (NAMES[turn] .. " to move (" .. MARK[turn] .. ")")
        G.set(who .. (sel and ": tap a green end to push the cube in" or ": tap an edge cube that is blank or yours"))
    end
    local function finish(w)
        over = w
        if vsCPU() then
            if w == 1 then tally.w = tally.w + 1 elseif w == 2 then tally.l = tally.l + 1 else tally.d = tally.d + 1 end
            st:saveSetting("tally", tally); st:flush()
        end
    end
    local cpuMove
    local function play(m)
        history[#history + 1] = { b, turn, ply, last }
        b = E.apply(b, m, turn)
        last = m
        sel = nil
        ply = ply + 1
        local r = E.result(b, turn)
        if r then line = E.fives(b, r); finish(r)
        elseif ply >= MAXPLY then finish(0)
        else turn = 3 - turn end
        status(); G.redraw(over ~= nil or ply % 12 == 0)
        if not over and cpuTurn() then cpuMove() end
    end
    function cpuMove()
        busy = true
        status(); G.redraw()
        UIManager:scheduleIn(0.3, function()
            if not busy then return end
            busy = false
            if over or not cpuTurn() then return end
            local m = E.choose(b, 2, mode)
            if m then play(m) end
        end)
    end
    local function newGame()
        b = {}
        for i = 1, 25 do b[i] = 0 end
        history, over, busy, last, line, sel, ply = {}, nil, false, nil, nil, nil, 0
        first = (first == 1 and vsCPU()) and 2 or 1
        turn = first
        st:saveSetting("mode", mode); st:flush()
    end

    -- ---------------------------------------------------------------- painting
    local function geo(w, h)
        local L = {}
        L.cell = math.floor(math.min(w - 60, h - 60) / 5)
        L.gx = math.floor((w - L.cell * 5) / 2)
        L.gy = math.floor((h - L.cell * 5) / 2)
        return L
    end
    local function ends()
        local t = {}
        if sel then for _, m in ipairs(E.moves(b, turn)) do if m.from == sel then t[m.to] = m end end end
        return t
    end
    local function paint(bb, x, y, w, h)
        if not b then return end
        local L = geo(w, h)
        local c = L.cell
        local ox, oy = x + L.gx, y + L.gy
        K.fill(bb, x, y, w, h, K.rgb(0xE6, 0xDC, 0xC8))
        K.rrect(bb, ox - 20, oy - 20, c * 5 + 40, c * 5 + 40, K.C.wood, 26)
        local inLine = {}
        if line then for _, i in ipairs(line) do inLine[i] = true end end
        local targets = ends()
        local movable = {}
        if not over and not busy and not cpuTurn() then for _, m in ipairs(E.moves(b, turn)) do movable[m.from] = true end end
        for i = 1, 25 do
            local cx, cy = (i - 1) % 5, math.floor((i - 1) / 5)
            local px, py = ox + cx * c + 6, oy + cy * c + 6
            local cs = c - 12
            local face = inLine[i] and K.C.lyellow or K.rgb(0xFA, 0xF4, 0xE6)
            if last and i == last.to and not line then face = K.rgb(0xEE, 0xE0, 0xC0) end
            K.rrect(bb, px + 5, py + 6, cs, cs, K.rgb(0x8A, 0x64, 0x34), 16)
            K.rrect(bb, px, py, cs, cs, face, 16)
            K.border(bb, px, py, cs, cs, (sel == i) and 7 or 2, (sel == i) and K.C.orange or K.rgb(0x9A, 0x80, 0x60), 16)
            if b[i] > 0 then K.drawText(bb, MARK[b[i]], math.floor(cs * 0.62), px, py, cs, cs, MCOL[b[i]], true)
            elseif movable[i] and not sel then K.circle(bb, px + cs / 2, py + cs / 2, 6, K.rgb(0xB0, 0xA0, 0x80)) end
            if targets[i] then
                K.circle(bb, px + cs / 2, py + cs / 2, cs * 0.3, K.C.lgreen)
                K.circle(bb, px + cs / 2, py + cs / 2, cs * 0.3, K.C.green, 5)
                -- the push direction: from this end towards the gap
                local fx, fy = (sel - 1) % 5, math.floor((sel - 1) / 5)
                local arrow = (cy == fy) and ((cx < fx) and "→" or "←") or ((cy < fy) and "↓" or "↑")
                K.drawText(bb, arrow, math.floor(cs * 0.32), px, py, cs, cs, INK, true)
            end
        end
    end
    local function tap(tx, ty)
        if not b or over or busy or cpuTurn() then return end
        local L = geo(G.bw, G.bh)
        local cx, cy = math.floor((tx - L.gx) / L.cell), math.floor((ty - L.gy) / L.cell)
        if cx < 0 or cy < 0 or cx > 4 or cy > 4 then return end
        local i = cy * 5 + cx + 1
        local t = ends()
        if t[i] then return play(t[i]) end
        if i == sel then sel = nil; status(); return G.redraw() end
        for _, m in ipairs(E.moves(b, turn)) do
            if m.from == i then sel = i; status(); return G.redraw() end
        end
        if cx > 0 and cy > 0 and cx < 4 and cy < 4 then return status("Only cubes on the edge can be taken") end
        status("That cube carries your opponent's mark: take a blank one or one of yours")
    end

    G = K.game{ title = "Push Five", color = K.rgb(0x7A, 0x52, 0x20), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "pushfive",
            get = function()
                if not b or over then return nil end
                if busy then return false end
                return { mode = mode, b = b, turn = turn, ply = ply, first = first }
            end,
            set = function(t)
                if not MODES[t.mode or 0] or type(t.b) ~= "table" or #t.b ~= 25 then return false end
                mode, b, turn, ply, first = t.mode, t.b, (t.turn == 2) and 2 or 1, t.ply or 0, t.first or 1
                history, over, busy, last, line, sel = {}, nil, false, nil, nil, nil
            end },
        rows = { {
            { text = "Undo", callback = function()
                if not b or busy or #history == 0 then return end
                repeat
                    local h = table.remove(history)
                    b, turn, ply, last = h[1], h[2], h[3], h[4]
                until #history == 0 or not cpuTurn()
                over, line, sel = nil, nil, nil
                status(); G.redraw()
                if cpuTurn() then cpuMove() end
            end },
            { text = "New…", callback = function()
                local names = {}
                for i, m in ipairs(MODES) do names[i] = m .. (i == mode and "  ✓" or "") end
                K.choose("New game", names, function(i)
                    mode = i; busy = false; newGame(); status(); G.redraw(true)
                    if cpuTurn() then cpuMove() end
                end)
            end },
        } } }
    if not b then newGame() end
    status()
    G.show()
    if not over and cpuTurn() then cpuMove() end
end
