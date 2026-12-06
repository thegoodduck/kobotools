-- Yut Nori: the Korean New Year race game. Throw four sticks, race four pieces round the board, take shortcuts
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("yutnori")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local s, turn, phase, pend, chip, needThrow, msg, over, lastThrow, lastMove, G
    local busy = false
    local NAMES = { "You", "Computer" }
    local COL = { K.C.blue, K.C.red }
    local LIGHT = { K.C.lblue, K.C.lred }

    local function newGame()
        s = R.new()
        turn, phase, pend, chip, needThrow = 1, "throw", {}, 1, false
        msg, over, lastThrow, lastMove = "Tap Throw to throw the sticks", false, nil, nil
        stats.games = stats.games + 1
        st:saveSetting("stats", stats); st:flush()
    end
    local function status(m)
        if m then return G.set(m) end
        if over then return G.set(over) end
        local done = { 0, 0 }
        for p = 1, 2 do for k = 1, 4 do if s.pos[p][k] == "END" then done[p] = done[p] + 1 end end end
        G.set(string.format("%s · home: you %d/4, computer %d/4 · won %d of %d", turn == 1 and (phase == "throw" and "Your throw" or "Your move") or "Computer's turn", done[1], done[2], stats.wins, stats.games))
    end

    -- after a throw: Yut and Mo throw again
    local function doThrow()
        local n = R.throw()
        pend[#pend + 1] = n
        lastThrow = n
        local name = R.THROW[n] .. " (" .. n .. ")"
        if n >= 4 then msg = NAMES[turn] .. (turn == 1 and " throw " or " throws ") .. name .. "! Throw again"
        else
            phase, needThrow, chip = "move", false, 1
            msg = NAMES[turn] .. (turn == 1 and " threw " or " threw ") .. name .. (#pend > 1 and (" · moves to make: " .. #pend) or "")
        end
    end
    local function endTurnIfDone()
        if R.done(s, turn) then
            if turn == 1 then stats.wins = stats.wins + 1 end
            st:saveSetting("stats", stats); st:flush()
            over = turn == 1 and "All four home: you win! ★" or "The computer got all four home"
            return true
        end
        if #pend == 0 and not needThrow then
            turn, phase, chip = 3 - turn, "throw", 1
        elseif needThrow then phase = "throw" end
        return false
    end
    local function movePiece(k, ti)
        local n = table.remove(pend, ti)
        local from = s.pos[turn][k]
        local cap, to = R.move(s, turn, k, n)
        lastMove = { p = turn, to = to }
        msg = NAMES[turn] .. (turn == 1 and " move " or " moves ") .. R.THROW[n]:lower() .. (from == "HOME" and " onto the board" or "") .. (to == "END" and ", and a piece gets home ✓" or "")
        if cap > 0 then
            needThrow = true
            msg = msg .. " · caught " .. cap .. (cap == 1 and " piece" or " pieces") .. "! Throw again"
        end
        chip = math.min(chip, math.max(1, #pend))
        endTurnIfDone()
    end
    -- the computer: one action a second
    local step
    local function schedule() busy = true; UIManager:scheduleIn(1.2, step) end
    step = function()
        busy = false
        if over or turn ~= 2 then status(); return G.redraw(over and true) end
        if phase == "throw" then doThrow()
        else
            local ch = R.choose(s, 2, pend)
            movePiece(ch[1], ch[2])
        end
        status(); G.redraw(over and true)
        if not over and turn == 2 then schedule() end
    end
    local function kick() if not busy and not over and turn == 2 then schedule() end end

    -- layout
    local function geom(w, h)
        local L = math.min(w - 120, h - 520)
        local bx = math.floor((w - L) / 2)
        return L, bx, 165
    end
    local POS = {}
    local function nodeXY(node, L)
        local o = node:match("^O(%d+)$")
        if o then
            o = tonumber(o)
            local f = L / 5
            if o <= 5 then return L, L - o * f end
            if o <= 10 then return L - (o - 5) * f, 0 end
            if o <= 15 then return 0, (o - 10) * f end
            return (o - 15) * f, L
        end
        local DIAG = { A1 = { 1, 1 }, A2 = { 2, 1 }, C = { 3, 1 }, F1 = { 4, 1 }, F2 = { 5, 1 }, D1 = { 1, 2 }, D2 = { 2, 2 }, E1 = { 4, 2 }, E2 = { 5, 2 } }
        local d = DIAG[node]
        local t = d[1] / 6
        if d[2] == 1 then return L - t * L, t * L end
        return t * L, t * L
    end
    local function trayY(p, h) return p == 2 and 20 or h - 110 end
    local function trayHome(p, k, w) return 300 + (k - 1) * 80 end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xF2, 0xE8, 0xD0))
        local L, bx, by = geom(w, h)
        local ox, oy = x + bx, y + by
        -- the board lines
        K.border(bb, ox, oy, L, L, 4, K.rgb(0x6A, 0x4A, 0x2A))
        K.line(bb, ox, oy, ox + L, oy + L, 4, K.rgb(0x6A, 0x4A, 0x2A))
        K.line(bb, ox + L, oy, ox, oy + L, 4, K.rgb(0x6A, 0x4A, 0x2A))
        -- where the picked throw takes each of your pieces
        local targets = {}
        if turn == 1 and phase == "move" and pend[chip] then
            for k = 1, 4 do
                local node = s.pos[1][k]
                if node ~= "END" then targets[R.dest(node, pend[chip])] = true end
            end
        end
        for _, node in ipairs(R.NODES) do
            local nx, ny = nodeXY(node, L)
            local big = node == "O0" or node == "O5" or node == "O10" or node == "O15" or node == "C"
            local r = big and 38 or 26
            K.circle(bb, ox + math.floor(nx), oy + math.floor(ny), r, K.rgb(0x6A, 0x4A, 0x2A))
            K.circle(bb, ox + math.floor(nx), oy + math.floor(ny), r - 4, big and K.rgb(0xF8, 0xD8, 0x98) or K.WHITE)
            if targets[node] then K.circle(bb, ox + math.floor(nx), oy + math.floor(ny), r + 10, K.C.green, 5) end
        end
        K.drawText(bb, "start", 20, ox + L - 60, oy + L + 40, 120, 30, K.DARK)
        -- pieces on the board (stacks show a count)
        for p = 1, 2 do
            local seen = {}
            for k = 1, 4 do
                local node = s.pos[p][k]
                if node ~= "HOME" and node ~= "END" and not seen[node] then
                    seen[node] = true
                    local n = #R.stack(s, p, k)
                    local nx, ny = nodeXY(node, L)
                    local px, py = ox + math.floor(nx), oy + math.floor(ny)
                    if lastMove and lastMove.p == p and lastMove.to == node then K.circle(bb, px, py, 40, K.C.purple, 5) end
                    K.circle(bb, px, py, 30, K.BLACK)
                    K.circle(bb, px, py, 26, COL[p])
                    if n > 1 then K.drawText(bb, "×" .. n, 24, px - 30, py - 20, 60, 40, K.WHITE, true) end
                end
            end
        end
        -- trays: pieces waiting at home and pieces finished
        for p = 1, 2 do
            local ty = y + trayY(p, h)
            K.rbox(bb, x + 20, ty, w - 40, 90, turn == p and not over and LIGHT[p] or K.WHITE, turn == p and not over and COL[p] or K.GRAY, turn == p and 4 or 2, 16)
            K.drawTextL(bb, NAMES[p], 28, x + 40, ty + 28, COL[p], true)
            local home, done = 0, 0
            for k = 1, 4 do
                if s.pos[p][k] == "HOME" then
                    home = home + 1
                    local hx = x + trayHome(p, home, w)
                    K.circle(bb, hx, ty + 45, 28, K.BLACK)
                    K.circle(bb, hx, ty + 45, 24, COL[p])
                elseif s.pos[p][k] == "END" then done = done + 1 end
            end
            K.drawTextL(bb, string.rep("✓", done), 32, x + w - 220, ty + 22, K.C.green, true)
            if p == 1 and turn == 1 and phase == "move" and home > 0 and pend[chip] then
                K.drawTextL(bb, "← tap to enter", 22, x + 300 + home * 80, ty + 32, K.DARK)
            end
        end
        -- the throws waiting to be used: tap one to pick it
        local cy = y + by + L + 70
        if msg then K.drawText(bb, msg, 24, x + 10, cy, w - 20, 34, K.BLACK) end
        if #pend > 0 then
            for i, n in ipairs(pend) do
                local cx = x + 40 + (i - 1) * 190
                local on = turn == 1 and phase == "move" and i == chip
                K.rbox(bb, cx, cy + 44, 176, 64, on and K.C.lyellow or K.WHITE, on and K.C.orange or K.BLACK, on and 5 or 2, 14)
                K.drawText(bb, R.THROW[n] .. " · " .. n, 28, cx, cy + 44, 176, 64, K.BLACK, true)
            end
        end
        if over then
            local bw, bh = w - 160, 200
            local bxx, byy = x + 80, y + math.floor((h - bh) / 2)
            K.rbox(bb, bxx, byy, bw, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, turn == 1 and "You win! ★" or "The computer wins", 38, bxx, byy + 30, bw, 60, turn == 1 and K.C.green or K.C.red, true)
            K.drawText(bb, string.format("Won %d of %d · New for another game", stats.wins, stats.games), 24, bxx, byy + 120, bw, 40, K.DARK)
        end
    end
    local function tap(tx, ty)
        if over or turn ~= 1 or busy then return end
        local L, bx, by = geom(G.bw, G.bh)
        if phase ~= "move" then return status("Tap Throw first") end
        -- a throw chip?
        local cy = by + L + 70
        if ty >= cy + 44 and ty < cy + 108 then
            local i = math.floor((tx - 40) / 190) + 1
            if pend[i] then chip = i; status(); return G.redraw() end
            return
        end
        -- your home tray: bring a new piece in
        local tyy = trayY(1, G.bh)
        if ty >= tyy and ty < tyy + 90 then
            for k = 1, 4 do if s.pos[1][k] == "HOME" then movePiece(k, chip); status(); G.redraw(over and true); return kick() end end
            return
        end
        -- a piece on the board
        local best, bd
        for k = 1, 4 do
            local node = s.pos[1][k]
            if node ~= "HOME" and node ~= "END" then
                local nx, ny = nodeXY(node, L)
                local d = (tx - bx - nx) ^ 2 + (ty - by - ny) ^ 2
                if not bd or d < bd then best, bd = k, d end
            end
        end
        if best and bd < 60 * 60 then movePiece(best, chip); status(); G.redraw(over and true); return kick() end
    end
    newGame()
    G = K.game{ title = "Yut Nori", color = K.rgb(0x8A, 0x3A, 0x3A), paint = paint, tap = tap, on_close = function() UIManager:unschedule(step); on_close() end, rows = {
        { { text = "Throw", callback = function()
              if over or turn ~= 1 or busy then return end
              if phase ~= "throw" then return status("Move a piece first") end
              doThrow(); status(); G.redraw()
          end },
          { text = "New game", callback = function()
              UIManager:unschedule(step); busy = false
              newGame(); status(); G.redraw(true)
          end },
          { text = "Stats", callback = function() K.info(string.format("Games %d · won %d", stats.games, stats.wins)) end } } } }
    status(); G.show()
end
