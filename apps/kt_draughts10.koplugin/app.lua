-- International Draughts: 10×10, men capture backwards too, flying kings, the most captures is compulsory
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("draughts10")
    local MODES = { "vs computer · Easy", "vs computer · Medium", "vs computer · Hard", "2 players" }
    local mode = st:readSetting("mode") or 2
    local tally = st:readSetting("tally") or { w = 0, l = 0, d = 0 }
    local QUIET = 50 -- king moves in a row without a capture or a man moving: draw
    local b, turn, sel, history, over, busy, quiet, last, moves, mustCap
    local G
    local INK = K.rgb(0x18, 0x18, 0x20)
    local ENC = { [0] = ".", [1] = "w", [2] = "W", [-1] = "b", [-2] = "B" }
    local DEC = { ["."] = 0, w = 1, W = 2, b = -1, B = -2 }
    local function enc() local t = {} for i = 0, 99 do t[i + 1] = ENC[b[i]] end return table.concat(t) end
    local function dec(s) local t = {} for i = 0, 99 do t[i] = DEC[s:sub(i + 1, i + 1)] or 0 end return t end

    local function vsCPU() return mode <= 3 end
    local function cpuTurn() return vsCPU() and turn == -1 end
    local function refresh()
        moves, mustCap = E.moves(b, turn)
    end
    local function count(side)
        local m, k = 0, 0
        for i = 0, 99 do
            if b[i] == side then m = m + 1 elseif b[i] == 2 * side then k = k + 1 end
        end
        return m, k
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then
            local t
            if over == 0 then t = "Draw: " .. QUIET .. " king moves without a capture"
            elseif vsCPU() then t = (over == 1) and "You win! ★" or "The computer wins"
            else t = ((over == 1) and "White" or "Black") .. " wins! ★" end
            if vsCPU() then t = t .. string.format("  (won %d · lost %d · drawn %d)", tally.w, tally.l, tally.d) end
            return G.set(t)
        end
        if busy then return G.set("The computer is thinking…") end
        local wm, wk = count(1)
        local bm, bk = count(-1)
        local who = vsCPU() and "Your move" or (turn == 1 and "White to move" or "Black to move")
        local cap = mustCap and string.format(" · capture %d!", #moves[1].caps) or ""
        G.set(string.format("%s%s · White %d%s · Black %d%s", who, cap, wm + wk, wk > 0 and ("(" .. wk .. "♛)") or "", bm + bk, bk > 0 and ("(" .. bk .. "♛)") or ""))
    end
    local function finish(w)
        over = w
        if vsCPU() then
            if w == 1 then tally.w = tally.w + 1 elseif w == -1 then tally.l = tally.l + 1 else tally.d = tally.d + 1 end
            st:saveSetting("tally", tally); st:flush()
        end
    end
    local cpuMove
    local function play(m)
        history[#history + 1] = { enc(), turn, quiet, last }
        local king = math.abs(b[m.from]) == 2
        E.apply(b, m)
        if king and #m.caps == 0 then quiet = quiet + 1 else quiet = 0 end
        last = m
        sel = nil
        turn = -turn
        refresh()
        if #moves == 0 then finish(-turn)
        elseif quiet >= QUIET then finish(0) end
        status(); G.redraw(over ~= nil or #history % 10 == 0)
        if not over and cpuTurn() then cpuMove() end
    end
    function cpuMove()
        busy = true
        status(); G.redraw()
        UIManager:scheduleIn(0.3, function()
            if not busy then return end
            busy = false
            if over or not cpuTurn() then return end
            local m = E.choose(b, -1, mode)
            if m then play(m) end
        end)
    end
    local function newGame()
        b, turn, sel, history, over, busy, quiet, last = E.start(), 1, nil, {}, nil, false, 0, nil
        refresh()
        st:saveSetting("mode", mode); st:flush()
    end

    -- ---------------------------------------------------------------- painting
    local function geo(w, h)
        local L = {}
        L.cell = math.floor(math.min(w - 8, h - 8) / 10)
        L.gx = math.floor((w - L.cell * 10) / 2)
        L.gy = math.floor((h - L.cell * 10) / 2)
        return L
    end
    local function paint(bb, x, y, w, h)
        if not b then return end
        local L = geo(w, h)
        local c = L.cell
        local ox, oy = x + L.gx, y + L.gy
        K.fill(bb, x, y, w, h, K.rgb(0xE8, 0xE4, 0xDA))
        local LIGHT, DARK = K.rgb(0xF0, 0xDC, 0xB4), K.rgb(0x9A, 0x6A, 0x3A)
        local targets = {}
        if sel then for _, m in ipairs(moves) do if m.from == sel then targets[m.to] = true end end end
        local movable = {}
        if not over and not busy and not cpuTurn() then for _, m in ipairs(moves) do movable[m.from] = true end end
        for yy = 0, 9 do
            for xx = 0, 9 do
                local s = yy * 10 + xx
                local dark = (xx + yy) % 2 == 1
                K.fill(bb, ox + xx * c, oy + yy * c, c, c, dark and DARK or LIGHT)
                if last and dark then
                    if s == last.from or s == last.to then K.fill(bb, ox + xx * c + 4, oy + yy * c + 4, c - 8, c - 8, K.rgb(0xC8, 0x90, 0x50)) end
                end
            end
        end
        local function ctr(s) return ox + (s % 10) * c + c / 2, oy + math.floor(s / 10) * c + c / 2 end
        -- the last move's path and the squares it cleared
        if last then
            for i = 1, #last.path - 1 do
                local ax, ay = ctr(last.path[i]); local bx, by = ctr(last.path[i + 1])
                K.line(bb, ax, ay, bx, by, 5, K.C.orange)
            end
            for _, v in ipairs(last.caps) do
                local cx, cy = ctr(v)
                K.drawText(bb, "✕", math.floor(c * 0.5), cx - c / 2, cy - c / 2, c, c, K.C.lred, true)
            end
        end
        for s = 0, 99 do
            local p = b[s]
            if p ~= 0 then
                local cx, cy = ctr(s)
                local r = c * 0.4
                local fillc = (p > 0) and K.rgb(0xFA, 0xF6, 0xEE) or K.rgb(0x22, 0x20, 0x26)
                if sel == s then K.circle(bb, cx, cy, r + 7, K.C.green) end
                K.circle(bb, cx + 3, cy + 4, r, K.rgb(0x50, 0x34, 0x18))
                K.circle(bb, cx, cy, r, fillc)
                K.circle(bb, cx, cy, r, (p > 0) and INK or K.rgb(0x70, 0x70, 0x78), 3)
                K.circle(bb, cx, cy, r * 0.62, (p > 0) and K.rgb(0xB0, 0xA8, 0x98) or K.rgb(0x60, 0x60, 0x68), 2)
                if math.abs(p) == 2 then
                    K.drawText(bb, "♛", math.floor(c * 0.46), cx - c / 2, cy - c / 2, c, c, (p > 0) and K.C.red or K.C.yellow, true)
                end
                if movable[s] and mustCap and sel ~= s then K.circle(bb, cx, cy, r + 5, K.C.red, 4) end
            end
        end
        for s in pairs(targets) do
            local cx, cy = ctr(s)
            K.circle(bb, cx, cy, c * 0.18, K.C.lgreen)
            K.circle(bb, cx, cy, c * 0.18, K.C.green, 4)
        end
        K.border(bb, ox - 3, oy - 3, c * 10 + 6, c * 10 + 6, 4, INK)
    end
    local function tap(tx, ty)
        if not b or over or busy or cpuTurn() then return end
        local L = geo(G.bw, G.bh)
        local cx, cy = math.floor((tx - L.gx) / L.cell), math.floor((ty - L.gy) / L.cell)
        if cx < 0 or cy < 0 or cx > 9 or cy > 9 then return end
        local s = cy * 10 + cx
        if sel then
            for _, m in ipairs(moves) do if m.from == sel and m.to == s then return play(m) end end
        end
        if b[s] ~= 0 and (b[s] > 0) == (turn > 0) then
            local any = false
            for _, m in ipairs(moves) do if m.from == s then any = true break end end
            if any then sel = (sel ~= s) and s or nil; status(); return G.redraw() end
            if mustCap then return status(string.format("You must capture: the most pieces possible (%d), with a piece ringed in red", #moves[1].caps)) end
            return status("That piece can't move")
        end
        if sel then return status("Tap one of the green spots, or another piece") end
    end

    G = K.game{ title = "International Draughts", color = K.rgb(0x6A, 0x40, 0x18), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "draughts10",
            get = function()
                if not b or over then return nil end
                if busy then return false end
                return { mode = mode, board = enc(), turn = turn, quiet = quiet }
            end,
            set = function(t)
                if not MODES[t.mode or 0] or type(t.board) ~= "string" or #t.board ~= 100 then return false end
                mode = t.mode
                b, turn, quiet = dec(t.board), (t.turn == -1) and -1 or 1, t.quiet or 0
                sel, history, over, busy, last = nil, {}, nil, false, nil
                refresh()
                if #moves == 0 then return false end
            end },
        rows = { {
            { text = "Undo", callback = function()
                if not b or busy or #history == 0 then return end
                repeat
                    local h = table.remove(history)
                    b, turn, quiet, last = dec(h[1]), h[2], h[3], h[4]
                until #history == 0 or not cpuTurn()
                over, sel = nil, nil
                refresh()
                status(); G.redraw()
                if cpuTurn() then cpuMove() end
            end },
            { text = "New…", callback = function()
                local names = {}
                for i, m in ipairs(MODES) do names[i] = m .. (i == mode and "  ✓" or "") end
                K.choose("New game (you play White, moving first)", names, function(i)
                    mode = i; busy = false; newGame(); status(); G.redraw(true)
                end)
            end },
        } } }
    if not b then newGame() end
    status()
    G.show()
    if not over and cpuTurn() then cpuMove() end
end
