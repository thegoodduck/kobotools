-- Six-Card Golf: lowest score over nine holes. Swap cards into your 2×3 grid; pairs in a column score nothing
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("sixgolf")
    local stats = st:readSetting("stats", { won = 0, lost = 0, drawn = 0 })
    local HOLES = 9
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    -- grid[p][i] = { c = card, up = bool }, i = 1..6: top row 1-3, bottom row 4-6 (column k = i and i+3)
    local stock, discard, grid, drawn, from, phase, turn, ender, hole, totals, msg, gen, G
    local closed = false
    local turns = 0
    local function val(c) if c.r == 2 then return -2 elseif c.r == 13 then return 0 elseif c.r >= 11 then return 10 end return c.r end
    local function cname(c) return RN[c.r] .. K.SUITS[c.s] end
    local function score(p, all)
        -- all = count face-down cards too (end of hole)
        local t = 0
        for k = 1, 3 do
            local a, b = grid[p][k], grid[p][k + 3]
            local va = (a.up or all) and val(a.c) or nil
            local vb = (b.up or all) and val(b.c) or nil
            if va and vb and a.c.r == b.c.r then -- a pair cancels
            else t = t + (va or 0) + (vb or 0) end
        end
        return t
    end
    local function downCount(p) local n = 0 for i = 1, 6 do if not grid[p][i].up then n = n + 1 end end return n end
    local function draw()
        if #stock == 0 then
            -- reshuffle the discards (keeping the top one)
            local top = table.remove(discard)
            stock = discard
            K.shuffle(stock)
            discard = { top }
        end
        return table.remove(stock)
    end
    local function newHole()
        stock = {}
        for s = 1, 4 do for r = 1, 13 do stock[#stock + 1] = { r = r, s = s } end end
        K.shuffle(stock)
        grid = { {}, {} }
        for p = 1, 2 do for i = 1, 6 do grid[p][i] = { c = table.remove(stock), up = false } end end
        discard = { table.remove(stock) }
        drawn, from, ender, turns = nil, nil, nil, 0
        -- the computer turns two cards (one in each of two columns)
        local a = math.random(3)
        local b = (a % 3) + 1
        grid[2][a].up = true; grid[2][b + 3].up = true
        phase = "flip2" -- you turn two of yours first
        turn = 1
        msg = "Hole " .. hole .. ": turn over two of your cards"
        gen = (gen or 0) + 1
    end
    local function newGame()
        hole, totals = 1, { 0, 0 }
        newHole()
    end

    -- ---------------------------------------------------------------- computer
    local AVG = 5
    -- best place for card c in p's grid: returns index and the gain (higher = better), using what p can see
    local function bestSpot(p, c)
        local bi, bg
        for i = 1, 6 do
            local cur = grid[p][i]
            local other = grid[p][i <= 3 and i + 3 or i - 3]
            -- value of the column before and after
            local function colV(x, xUp, y, yUp)
                local vx = xUp and val(x) or AVG
                local vy = yUp and val(y) or AVG
                if xUp and yUp and x.r == y.r then return 0 end
                return vx + vy
            end
            local before = colV(cur.c, cur.up, other.c, other.up)
            local after = colV(c, true, other.c, other.up)
            local g = before - after
            if not bg or g > bg then bi, bg = i, g end
        end
        return bi, bg
    end
    local function cpuTurn()
        local top = discard[#discard]
        local i, g = bestSpot(2, top)
        -- the opponent's likely score: what shows plus an average card for each hidden one
        local est = score(1) + AVG * downCount(1)
        local function safeToEnd(idx, c)
            -- filling the last face-down card ends the hole: only when it leaves us ahead
            if downCount(2) ~= 1 or grid[2][idx].up then return true end
            local keep = grid[2][idx]
            grid[2][idx] = { c = c, up = true }
            local s = score(2)
            grid[2][idx] = keep
            return s < est
        end
        if g and g >= 3 and safeToEnd(i, top) then
            local old = grid[2][i]
            grid[2][i] = { c = table.remove(discard), up = true }
            discard[#discard + 1] = old.c
            msg = "Computer takes the " .. cname(grid[2][i].c) .. " from the discards"
            return
        end
        local c = draw()
        i, g = bestSpot(2, c)
        if g and g >= 1 and safeToEnd(i, c) then
            local old = grid[2][i]
            grid[2][i] = { c = c, up = true }
            discard[#discard + 1] = old.c
            msg = "Computer draws and keeps the " .. cname(c)
            return
        end
        discard[#discard + 1] = c
        msg = "Computer draws the " .. cname(c) .. " and throws it away"
        -- turn a face-down card, unless it's the last one and we're behind
        if downCount(2) > 1 or score(2) + AVG < est then
            for k = 1, 6 do if not grid[2][k].up then grid[2][k].up = true; msg = msg .. ", turns the " .. cname(grid[2][k].c) break end end
        end
    end

    -- ---------------------------------------------------------------- flow
    local function status()
        if phase == "over" then return G.set(string.format("Game over · you %d · computer %d", totals[1], totals[2])) end
        G.set(string.format("Hole %d of %d · total you %d · computer %d", hole, HOLES, totals[1], totals[2]))
    end
    local nextTurn
    local function endHole()
        for p = 1, 2 do for i = 1, 6 do grid[p][i].up = true end end
        local a, b = score(1, true), score(2, true)
        totals[1], totals[2] = totals[1] + a, totals[2] + b
        msg = string.format("Hole %d: you %d, computer %d", hole, a, b)
        if hole >= HOLES then
            phase = "over"
            if totals[1] < totals[2] then stats.won = stats.won + 1 elseif totals[1] > totals[2] then stats.lost = stats.lost + 1 else stats.drawn = stats.drawn + 1 end
            st:saveSetting("stats", stats); st:flush()
        else
            phase = "holeover"
        end
        status(); G.redraw(true)
    end
    nextTurn = function()
        -- after a player's turn: has the hole ended? (a hole is also cut off after 60 turns)
        turns = turns + 1
        if turns > 60 then return endHole() end
        if ender and turn == ender then return endHole() end
        if not ender and downCount(turn) == 0 then ender = turn end
        turn = 3 - turn
        if ender and turn == ender then return endHole() end
        if turn == 2 then
            phase = "cpu"
            status(); G.redraw()
            local g = gen
            UIManager:scheduleIn(1.2, function()
                if closed or g ~= gen then return end
                cpuTurn()
                nextTurn()
            end)
        else
            phase = "pick"
            if ender then msg = (msg and msg .. " · " or "") .. "The computer has turned all its cards: your last turn!" end
            status(); G.redraw()
        end
    end

    -- ---------------------------------------------------------------- drawing
    local function layout(w, h)
        local cw = math.min(150, math.floor((w - 140) / 4.6))
        local ch = math.floor(cw * 1.4)
        local L = { cw = cw, ch = ch, gx = 30, gap = 14 }
        L.top = 40
        L.bottom = h - 2 * ch - L.gap - 12
        L.px = L.gx + 3 * cw + 2 * L.gap + 70
        L.sy = L.top + ch + L.gap      -- the stock, beside the computer's lower row
        L.dy = L.bottom                -- the discards, beside your upper row
        L.band = L.top + 2 * ch + L.gap + 12
        return L
    end
    local function cellXY(L, p, i)
        local k = (i - 1) % 3
        local row = i <= 3 and 0 or 1
        return L.gx + k * (L.cw + L.gap), (p == 2 and L.top or L.bottom) + row * (L.ch + L.gap)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2C, 0x6E, 0x3C))
        local L = layout(w, h)
        K.drawTextL(bb, "Computer", 26, x + L.px, y + L.top + 10, K.WHITE)
        K.drawTextL(bb, string.format("shows %d", score(2, phase == "holeover" or phase == "over")), 24, x + L.px, y + L.top + 46, K.rgb(0xC8, 0xE6, 0xD0))
        for p = 1, 2 do
            for i = 1, 6 do
                local cx, cy = cellXY(L, p, i)
                local cell = grid[p][i]
                local sel = p == 1 and phase == "place" and false
                K.card(bb, x + cx, y + cy, L.cw, L.ch, cell.c.r, cell.c.s, cell.up, sel)
            end
            -- mark column pairs
            for k = 1, 3 do
                local a, b = grid[p][k], grid[p][k + 3]
                if a.up and b.up and a.c.r == b.c.r then
                    local cx, cy = cellXY(L, p, k)
                    K.rbox(bb, x + cx - 6, y + cy - 6, L.cw + 12, 2 * L.ch + 28, false, K.C.yellow, 4, 12)
                end
            end
        end
        -- stock and discard in the right-hand column
        local sx, sy, dy = x + L.px, y + L.sy, y + L.dy
        K.drawText(bb, "stock", 22, sx, sy - 30, L.cw, 28, K.WHITE, true)
        K.card(bb, sx, sy, L.cw, L.ch, 1, 1, false)
        local top = discard[#discard]
        if top then K.card(bb, sx, dy, L.cw, L.ch, top.r, top.s, true, phase == "place" and from == "discard")
        else K.rbox(bb, sx, dy, L.cw, L.ch, false, K.C.lgreen, 2, 10) end
        K.drawText(bb, "discards", 22, sx, dy + L.ch + 4, L.cw, 28, K.WHITE, true)
        if drawn then
            local hx = sx + L.cw + 24
            K.card(bb, hx, sy, L.cw, L.ch, drawn.r, drawn.s, true, true)
            K.drawText(bb, "drawn", 22, hx, sy - 30, L.cw, 28, K.C.lyellow, true)
        end
        -- your caption
        local prompt = ({ flip2 = "Tap two of your cards to turn them over",
            pick = "Your turn: tap the stock or the discard pile",
            place = from == "discard" and "Tap one of your cards to swap it for this one" or "Tap a card to swap, or the discard pile to throw this away",
            flip = "Tap a face-down card to turn it over" .. (downCount(1) == 1 and " (or the stock to skip)" or ""),
            cpu = "The computer is playing…",
            holeover = "Tap for the next hole", over = "Tap for a new game" })[phase] or ""
        K.drawText(bb, msg or "", 22, x + 10, y + L.band, w - 20, 30, K.C.lyellow)
        K.drawText(bb, prompt, 26, x + 10, y + L.band + 36, w - 20, 36, K.WHITE, true)
        K.drawText(bb, string.format("You show %d", score(1, phase == "holeover" or phase == "over")), 22, x + 10, y + L.band + 76, w - 20, 30, K.WHITE)
        if phase == "over" then
            local bx, bw, bh = x + 70, w - 140, 300
            local by = y + math.floor((h - bh) / 2)
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            local t = totals[1] < totals[2] and "You win! ★" or (totals[1] > totals[2] and "The computer wins" or "A tie")
            K.drawText(bb, t, 44, bx, by + 30, bw, 60, totals[1] < totals[2] and K.C.green or K.BLACK, true)
            K.drawText(bb, string.format("You %d · computer %d (lowest wins)", totals[1], totals[2]), 28, bx, by + 110, bw, 44, K.BLACK)
            K.drawText(bb, string.format("Games won %d · lost %d · tied %d", stats.won, stats.lost, stats.drawn), 24, bx, by + 170, bw, 40, K.DARK)
            K.drawText(bb, "Tap for a new game", 26, bx, by + 225, bw, 44, K.C.blue, true)
        end
    end
    local function hitMine(L, tx, ty)
        for i = 1, 6 do
            local cx, cy = cellXY(L, 1, i)
            if tx >= cx - 8 and tx < cx + L.cw + 8 and ty >= cy - 8 and ty < cy + L.ch + 8 then return i end
        end
    end
    local function tap(tx, ty)
        local L = layout(G.bw, G.bh)
        if phase == "over" then newGame(); status(); return G.redraw(true) end
        if phase == "holeover" then hole = hole + 1; newHole(); status(); return G.redraw(true) end
        if phase == "cpu" then return end
        local inX = tx >= L.px - 10 and tx < L.px + L.cw + 10
        local onStock = inX and ty >= L.sy - 30 and ty < L.sy + L.ch + 10
        local onDiscard = inX and ty >= L.dy - 10 and ty < L.dy + L.ch + 34
        local i = hitMine(L, tx, ty)
        if phase == "flip2" then
            if i and not grid[1][i].up then
                grid[1][i].up = true
                if 6 - downCount(1) >= 2 then
                    phase = "pick"; msg = "Lowest score wins: pairs in a column count 0"
                    -- the computer starts the even holes
                    if hole % 2 == 0 then turn = 1; return nextTurn() end
                end
            end
            status(); return G.redraw()
        end
        if phase == "pick" then
            if onStock then drawn = draw(); from = "stock"; phase = "place"; msg = "You draw the " .. cname(drawn)
            elseif onDiscard and #discard > 0 then drawn = table.remove(discard); from = "discard"; phase = "place"; msg = nil end
            status(); return G.redraw()
        end
        if phase == "place" then
            if i then
                local old = grid[1][i]
                grid[1][i] = { c = drawn, up = true }
                discard[#discard + 1] = old.c
                msg = "You swap in the " .. cname(drawn) .. (old.up and "" or (" (it was the " .. cname(old.c) .. ")"))
                drawn = nil
                return nextTurn()
            end
            if onDiscard and from == "stock" then
                discard[#discard + 1] = drawn
                drawn = nil
                if downCount(1) > 0 then phase = "flip"; status(); return G.redraw() end
                return nextTurn()
            end
            if onDiscard and from == "discard" then
                -- put it back
                discard[#discard + 1] = drawn; drawn = nil; phase = "pick"
            end
            status(); return G.redraw()
        end
        if phase == "flip" then
            if i and not grid[1][i].up then grid[1][i].up = true; return nextTurn() end
            if onStock and downCount(1) == 1 then return nextTurn() end
            return
        end
    end
    newGame()
    G = K.game{ keep = { app = "sixgolf",
            get = function()
                if closed or phase == "cpu" or phase == "place" or phase == "flip" then return false end
                if phase == "over" then return nil end
                return { stock = stock, discard = discard, grid = grid, hole = hole, totals = totals, ender = ender, phase = phase, turns = turns }
            end,
            set = function(t)
                if type(t.grid) ~= "table" or #t.grid ~= 2 or type(t.stock) ~= "table" or type(t.discard) ~= "table" or type(t.totals) ~= "table" then return false end
                stock, discard, grid, totals = t.stock, t.discard, t.grid, t.totals
                hole, ender, turns = tonumber(t.hole) or 1, t.ender, tonumber(t.turns) or 0
                phase = (t.phase == "flip2" or t.phase == "holeover") and t.phase or "pick"
                turn, drawn, from = 1, nil, nil
                msg = "Game resumed"
            end },
        title = "Six-Card Golf", color = K.rgb(0x2C, 0x6E, 0x3C), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "New game", callback = function() newGame(); status(); G.redraw(true) end },
          { text = "Stats", callback = function() K.info(string.format("Games won %d, lost %d, tied %d", stats.won, stats.lost, stats.drawn)) end } } } }
    status(); G.show()
end
