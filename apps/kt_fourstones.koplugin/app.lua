-- Four Stones: drop four stones, then slide them a step at a time; four in a row or a 2×2 square wins
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    local bit = require("bit")
    local band, lshift = bit.band, bit.lshift
    K.seed()
    local st = K.settings("fourstones")
    local MODES = { "vs computer · Easy", "vs computer · Medium", "vs computer · Hard", "2 players" }
    local mode = st:readSetting("mode") or 2
    local tally = st:readSetting("tally") or { w = 0, l = 0, d = 0 }
    local MAXMOVES = 60 -- slides each, before the game is called a draw
    local S, turn, first, sel, history, over, winLine, busy, slides, lastMv
    local G
    local INK = K.rgb(0x18, 0x18, 0x20)
    local COLS = { K.rgb(0x20, 0x20, 0x28), K.WHITE }
    local NAMES = { "Black", "White" }

    local function vsCPU() return mode <= 3 end
    local function cpuTurn() return vsCPU() and turn == 2 end
    local function has(m, c) return band(m, lshift(1, c)) ~= 0 end
    local function status(msg)
        if msg then return G.set(msg) end
        if over then
            local t
            if over == 0 then t = "Draw: " .. MAXMOVES .. " slides each without a winner"
            elseif vsCPU() then t = (over == 1) and "You win! ★" or "The computer wins"
            else t = NAMES[over] .. " wins! ★" end
            if vsCPU() then t = t .. string.format("  (won %d · lost %d · drawn %d)", tally.w, tally.l, tally.d) end
            return G.set(t)
        end
        if busy then return G.set("The computer is thinking…") end
        local who = vsCPU() and "Your" or (NAMES[turn] .. "'s")
        local left = 4 - E.count(S[turn])
        if left > 0 then return G.set(string.format("%s turn: tap an empty square to drop a stone (%d left)", who, left)) end
        if sel then return G.set(who .. " turn: tap a free square next to the chosen stone") end
        G.set(string.format("%s turn: tap one of your stones, then where to slide it", who))
    end
    local function finish(w)
        over = w
        if vsCPU() then
            if w == 1 then tally.w = tally.w + 1 elseif w == 2 then tally.l = tally.l + 1 else tally.d = tally.d + 1 end
            st:saveSetting("tally", tally); st:flush()
        end
    end
    local cpuMove
    local function play(mv)
        history[#history + 1] = { S[1], S[2], turn, slides }
        S[turn] = E.apply(S[turn], mv)
        lastMv = mv
        sel = nil
        if mv[1] >= 0 then slides = slides + 1 end
        local w = E.won(S[turn])
        if w then winLine = w; finish(turn)
        elseif slides >= MAXMOVES * 2 then finish(0)
        else turn = 3 - turn end
        status(); G.redraw(over ~= nil)
        if not over and cpuTurn() then cpuMove() end
    end
    function cpuMove()
        busy = true
        status(); G.redraw()
        UIManager:scheduleIn(0.3, function()
            if not busy then return end
            busy = false
            if over or not cpuTurn() then return end
            local mv = E.choose(S[2], S[1], mode)
            if mv then play(mv) end
        end)
    end
    local function newGame()
        S, history, over, winLine, sel, busy, slides, lastMv = { 0, 0 }, {}, nil, nil, nil, false, 0, nil
        -- vs the computer, who starts takes turns from game to game
        first = (first == 1 and vsCPU()) and 2 or 1
        turn = first
        st:saveSetting("mode", mode); st:flush()
    end

    -- ---------------------------------------------------------------- painting
    local function geo(w, h)
        local L = {}
        L.cell = math.floor(math.min(w - 40, h - 40) / 5)
        L.gx = math.floor((w - L.cell * 5) / 2)
        L.gy = math.floor((h - L.cell * 5) / 2)
        return L
    end
    local function paint(bb, x, y, w, h)
        if not S then return end
        local L = geo(w, h)
        local c = L.cell
        local ox, oy = x + L.gx, y + L.gy
        K.fill(bb, x, y, w, h, K.rgb(0xE8, 0xE4, 0xDA))
        K.rrect(bb, ox - 14, oy - 14, c * 5 + 28, c * 5 + 28, K.C.wood, 24)
        local function ctr(q) return ox + (q % 5) * c + c / 2, oy + math.floor(q / 5) * c + c / 2 end
        -- the lattice the stones slide along
        local lc = K.rgb(0x6A, 0x48, 0x20)
        for k = 0, 4 do
            K.line(bb, ox + c / 2, oy + k * c + c / 2, ox + 4.5 * c, oy + k * c + c / 2, 3, lc)
            K.line(bb, ox + k * c + c / 2, oy + c / 2, ox + k * c + c / 2, oy + 4.5 * c, 3, lc)
        end
        for q = 0, 24 do local cx, cy = ctr(q); K.circle(bb, cx, cy, 8, lc) end
        -- where a chosen stone may go
        if sel then
            local occ = bit.bor(S[1], S[2])
            for _, n in ipairs(E.NEAR[sel]) do
                if not has(occ, n) then local cx, cy = ctr(n); K.circle(bb, cx, cy, c * 0.2, K.C.lgreen); K.circle(bb, cx, cy, c * 0.2, K.C.green, 4) end
            end
        end
        if lastMv and lastMv[1] >= 0 then
            local ax, ay = ctr(lastMv[1]); local bx, by = ctr(lastMv[2])
            K.circle(bb, ax, ay, c * 0.16, K.rgb(0xA0, 0x80, 0x50), 4)
            K.line(bb, ax, ay, bx, by, 6, K.rgb(0xA0, 0x80, 0x50))
        end
        for q = 0, 24 do
            local p = has(S[1], q) and 1 or (has(S[2], q) and 2 or nil)
            if p then
                local cx, cy = ctr(q)
                local r = c * 0.38
                if winLine and has(winLine, q) then K.circle(bb, cx, cy, r + 12, K.C.yellow) end
                K.circle(bb, cx + 4, cy + 5, r, K.rgb(0x80, 0x68, 0x40))
                K.circle(bb, cx, cy, r, COLS[p])
                K.circle(bb, cx, cy, r, INK, 3)
                if p == 1 then K.circle(bb, cx - r * 0.35, cy - r * 0.35, r * 0.15, K.rgb(0x70, 0x70, 0x78)) end
                if sel == q then K.circle(bb, cx, cy, r + 8, K.C.green, 6) end
                if lastMv and lastMv[2] == q and not winLine then K.circle(bb, cx, cy, r * 0.22, K.C.red) end
            end
        end
    end
    local function tap(tx, ty)
        if not S or over or busy or cpuTurn() then return end
        local L = geo(G.bw, G.bh)
        local cx, cy = math.floor((tx - L.gx) / L.cell), math.floor((ty - L.gy) / L.cell)
        if cx < 0 or cy < 0 or cx > 4 or cy > 4 then return end
        local q = cy * 5 + cx
        local me, occ = S[turn], bit.bor(S[1], S[2])
        if E.count(me) < 4 then
            if has(occ, q) then return status("That square is taken: drop on an empty one") end
            return play({ -1, q })
        end
        if has(me, q) then sel = (sel ~= q) and q or nil; status(); return G.redraw() end
        if sel and not has(occ, q) then
            for _, n in ipairs(E.NEAR[sel]) do if n == q then return play({ sel, q }) end end
            return status("A stone slides one step only (any of 8 ways)")
        end
        status(sel and "Tap a free square next to the chosen stone" or "Tap one of your stones first")
    end

    G = K.game{ title = "Four Stones", color = K.rgb(0x6A, 0x40, 0x18), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "fourstones",
            get = function()
                if not S or over then return nil end
                if busy then return false end
                return { mode = mode, s1 = S[1], s2 = S[2], turn = turn, first = first, slides = slides }
            end,
            set = function(t)
                if not MODES[t.mode or 0] or type(t.s1) ~= "number" or type(t.s2) ~= "number" then return false end
                mode = t.mode
                S, turn, first, slides = { t.s1, t.s2 }, (t.turn == 2) and 2 or 1, t.first or 1, t.slides or 0
                history, over, winLine, sel, busy, lastMv = {}, nil, nil, nil, false, nil
            end },
        rows = { {
            { text = "Undo", callback = function()
                if not S or busy or #history == 0 then return end
                -- vs the computer, take back to your own turn
                repeat
                    local h = table.remove(history)
                    S[1], S[2], turn, slides = h[1], h[2], h[3], h[4]
                until #history == 0 or not cpuTurn()
                over, winLine, sel, lastMv = nil, nil, nil, nil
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
    if not S then newGame() end
    status()
    G.show()
    if not over and cpuTurn() then cpuMove() end
end
