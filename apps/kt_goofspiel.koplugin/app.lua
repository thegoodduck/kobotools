-- Goofspiel: bid for the prize cards with your own hand of A–K; the computer bids at the same time
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("goofspiel")
    local stats = st:readSetting("stats", { games = 0, wins = 0, draws = 0 })
    local level = st:readSetting("level", 3)
    local LEVELS = { "Easy", "Medium", "Hard" }
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local mine, theirs, deck, round, sc, pot, left, last, sel, done, G
    local function cardsOf(h) local c = {} for r = 1, 13 do if h[r] then c[#c + 1] = r end end return c end
    -- the computer's bid for a prize worth v (prize + carried pot); left = sum of the prizes still to come, this one included
    local function cpuBid(v)
        local c = cardsOf(theirs)
        if #c == 1 then return c[1] end
        if level == 1 then
            if math.random() < 0.35 then return c[math.random(#c)] end
            for _, r in ipairs(c) do if r >= v then return r end end
            return c[#c]
        end
        if level == 2 then
            if v <= 3 then return c[1] end
            for _, r in ipairs(c) do if r >= v + 1 then return r end end
            return c[#c]
        end
        if v <= 2 then return c[1] end
        local sum = 0
        for _, r in ipairs(c) do sum = sum + r end
        local t = v * sum / left
        local roll = math.random()
        if roll < 0.15 then return c[1] end
        t = t + (roll < 0.6 and 1 or 0)
        for _, r in ipairs(c) do if r >= t then return r end end
        return c[#c]
    end
    local function newGame()
        mine, theirs = {}, {}
        for r = 1, 13 do mine[r], theirs[r] = true, true end
        deck = {}
        for r = 1, 13 do deck[r] = r end
        K.shuffle(deck)
        round, sc, pot, left, last, sel, done = 1, { 0, 0 }, 0, 91, nil, nil, false
    end
    local function status()
        if done then
            G.set(sc[1] > sc[2] and "You win the prizes!" or (sc[1] < sc[2] and "The computer wins" or "A tie"))
        else
            G.set(string.format("Prize %d of 13 · you %d · computer %d · %s", round, sc[1], sc[2], LEVELS[level]))
        end
    end
    local function bid(r)
        local p = deck[round]
        local v = p + pot
        local c = cpuBid(v)
        mine[r], theirs[c] = nil, nil
        left = left - p
        local res
        if r > c then sc[1] = sc[1] + v; pot = 0; res = 1
        elseif c > r then sc[2] = sc[2] + v; pot = 0; res = 2
        else pot = v; res = 0 end
        last = { prize = p, value = v, me = r, cpu = c, res = res }
        round = round + 1
        sel = nil
        if round > 13 then
            done = true
            stats.games = stats.games + 1
            if sc[1] > sc[2] then stats.wins = stats.wins + 1 elseif sc[1] == sc[2] then stats.draws = stats.draws + 1 end
            st:saveSetting("stats", stats); st:flush()
        end
        status(); G.redraw(done)
    end

    -- layout: your cards in two rows at the bottom
    local CW, CH = 130, 182
    local function handPos(w, h)
        local c = cardsOf(mine)
        local pos = {}
        local per = 7
        for i, r in ipairs(c) do
            local row = i <= per and 0 or 1
            local k = row == 0 and i - 1 or i - 1 - per
            local inrow = row == 0 and math.min(#c, per) or #c - per
            local step = CW + 10
            local x0 = math.floor((w - (step * (inrow - 1) + CW)) / 2)
            pos[#pos + 1] = { r = r, x = x0 + k * step, y = h - 2 * CH - 40 + row * (CH + 24) }
        end
        return pos
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        -- the computer's cards left (it is public which it has played)
        K.rbox(bb, x + 20, y + 10, w - 40, 100, K.rgb(0x1E, 0x5A, 0x3C), false, nil, 16)
        K.drawText(bb, "Computer has", 22, x + 20, y + 14, w - 40, 30, K.C.lyellow)
        local c = cardsOf(theirs)
        local t = {}
        for _, r in ipairs(c) do t[#t + 1] = RN[r] end
        K.drawText(bb, #t > 0 and table.concat(t, "  ") or "—", 30, x + 20, y + 52, w - 40, 44, K.WHITE, true)
        -- the prize
        local px = x + math.floor(w / 2) - 80
        if not done then
            K.drawText(bb, "Prize", 26, px - 40, y + 124, 240, 36, K.C.lyellow, true)
            K.card(bb, px, y + 162, 160, 224, deck[round], 3, true)
            K.drawText(bb, pot > 0 and ("+" .. pot .. " carried over = " .. (deck[round] + pot)) or ("worth " .. deck[round]), 26, x, y + 394, w, 38, pot > 0 and K.C.orange or K.WHITE, true)
        end
        -- last round
        if last then
            local lx = x + 30
            K.drawTextL(bb, "Last: prize " .. RN[last.prize] .. (last.value ~= last.prize and (" (" .. last.value .. ")") or ""), 22, lx, y + 130, K.C.lgreen)
            K.drawTextL(bb, "You", 22, lx, y + 166, K.WHITE)
            K.card(bb, lx, y + 196, 90, 126, last.me, 1, true)
            K.drawTextL(bb, "CPU", 22, lx + 104, y + 166, K.WHITE)
            K.card(bb, lx + 104, y + 196, 90, 126, last.cpu, 4, true)
            local txt = last.res == 1 and "You won it" or (last.res == 2 and "CPU won it" or "Tie: carried")
            K.drawTextL(bb, txt, 22, lx, y + 330, last.res == 1 and K.C.lyellow or K.WHITE, true)
        end
        K.drawText(bb, "You", 24, x + w - 210, y + 150, 180, 30, K.C.lgreen)
        K.drawText(bb, tostring(sc[1]), 48, x + w - 210, y + 180, 180, 60, K.WHITE, true)
        K.drawText(bb, "Computer", 24, x + w - 210, y + 250, 180, 30, K.C.lgreen)
        K.drawText(bb, tostring(sc[2]), 48, x + w - 210, y + 280, 180, 60, K.WHITE, true)
        if done then
            local bx, bw = x + 80, w - 160
            K.rbox(bb, bx, y + 170, bw, 230, K.WHITE, K.BLACK, 3, 24)
            local won = sc[1] > sc[2]
            K.drawText(bb, won and "You win! ★" or (sc[1] < sc[2] and "The computer wins" or "A tie"), 36, bx, y + 195, bw, 60, won and K.C.green or K.BLACK, true)
            K.drawText(bb, sc[1] .. " – " .. sc[2] .. " of 91", 28, bx, y + 270, bw, 44, K.DARK)
            K.drawText(bb, "Tap New game to play again", 24, bx, y + 330, bw, 40, K.C.blue)
            return
        end
        K.drawText(bb, sel and ("Tap " .. RN[sel] .. " again to bid it") or "Your bid: tap a card", 26, x, y + 446, w, 38, K.C.lyellow, true)
        for _, p in ipairs(handPos(w, h)) do
            local up = sel == p.r
            K.card(bb, x + p.x, y + p.y - (up and 24 or 0), CW, CH, p.r, 1, true, up or false)
        end
    end
    local function tap(tx, ty)
        if done then return end
        for _, p in ipairs(handPos(G.bw, G.bh)) do
            if tx >= p.x and tx < p.x + CW and ty >= p.y - 24 and ty < p.y + CH then
                if sel == p.r then return bid(p.r) end
                sel = p.r
                return G.redraw()
            end
        end
    end
    newGame()
    G = K.game{ title = "Goofspiel", color = K.rgb(0x2A, 0x6A, 0x5A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New game", callback = function() newGame(); status(); G.redraw(true) end },
          { text = "Level…", callback = function()
              K.choose("Computer level", { "Easy", "Medium", "Hard" }, function(i)
                  level = i; st:saveSetting("level", i); st:flush(); status()
              end)
          end },
          { text = "Stats", callback = function() K.info(string.format("Games %d · won %d · tied %d", stats.games, stats.wins, stats.draws)) end } } } }
    status(); G.show()
end
