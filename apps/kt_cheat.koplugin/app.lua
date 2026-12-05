-- Cheat: The bluffing card game: play cards face down claiming the next rank, and call "Cheat!" on the liars. You vs 3
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("cheat")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local NAMES = { "You", "West", "North", "East" }
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local function plural(r, n) return n == 1 and RN[r] or (RN[r] .. (r == 6 and "es" or "s")) end
    -- hands[p][rank] = list of suits; pile = list of {r, s}; last = { p, cards, claim }
    local hands, pile, need, turn, phase, sel, last, reveal, msg, winner, G
    local timer = 0
    local closed = false
    local function count(p, r) return #hands[p][r] end
    local function size(p) local n = 0 for r = 1, 13 do n = n + #hands[p][r] end return n end
    local function deal()
        local d = {}
        for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
        K.shuffle(d)
        hands = {}
        for p = 1, 4 do hands[p] = {} for r = 1, 13 do hands[p][r] = {} end end
        for i, c in ipairs(d) do table.insert(hands[(i - 1) % 4 + 1][c.r], c.s) end
        pile, need, sel, last, reveal, msg, winner = {}, 1, {}, nil, nil, nil, nil
        for r = 1, 13 do sel[r] = 0 end
        turn = math.random(4)
        phase = "play"
    end
    local function take(p, r) return { r = r, s = table.remove(hands[p][r]) } end
    local function giveAll(p, cards) for _, c in ipairs(cards) do table.insert(hands[p][c.r], c.s) end end

    -- ---------------------------------------------------------------- computer players
    local function cpuPlay(p)
        local cards = {}
        local k = count(p, need)
        for _ = 1, math.min(4, k) do cards[#cards + 1] = take(p, need) end
        -- the ranks this player will be asked for next (every 4th rank) are worth keeping
        local keep = {}
        for i = 1, 3 do keep[(need - 1 + 4 * i) % 13 + 1] = true end
        local function junk()
            local best, bw
            for r = 1, 13 do
                if r ~= need and count(p, r) > 0 then
                    local w = (keep[r] and 10 or 0) + count(p, r) + math.random() * 2
                    if not bw or w < bw then best, bw = r, w end
                end
            end
            return best
        end
        local n = size(p)
        if k == 0 then
            local lies = (n > 6 and math.random() < 0.3) and 2 or 1
            for _ = 1, lies do local r = junk() if r then cards[#cards + 1] = take(p, r) end end
        elseif #cards < 4 and n > 5 and math.random() < 0.2 then
            local r = junk()
            if r then cards[#cards + 1] = take(p, r) end
        end
        return cards
    end
    local function cpuCalls(c, p, n)
        local have = count(c, need)
        if have + n > 4 then return true end
        if size(p) == 0 then return math.random() < 0.75 end
        local prob = 0.04 + 0.08 * (n - 1) + 0.12 * have + (size(p) <= 3 and 0.15 or 0)
        if #pile > 12 then prob = prob * 0.6 end -- a big pile is a big risk
        return math.random() < prob
    end

    -- ---------------------------------------------------------------- flow
    local advance
    local function status()
        G.set(string.format(((phase == "doubt" or phase == "wait" or phase == "reveal") and "Claimed: " or "Next rank: ") .. "%s  ·  pile %d  ·  W %d  N %d  E %d", RN[need], #pile, size(2), size(3), size(4)))
    end
    local function nextTurn()
        need = need % 13 + 1
        turn = turn % 4 + 1
        phase = "play"
        advance()
    end
    local function endGame(p)
        winner = p
        phase = "over"
        stats.games = stats.games + 1
        if p == 1 then stats.wins = stats.wins + 1 end
        st:saveSetting("stats", stats); st:flush()
        status(); G.redraw()
    end
    -- someone called cheat on the last play: show the cards, then the loser takes the pile
    local function challenge(caller)
        local lied = false
        for _, c in ipairs(last.cards) do if c.r ~= last.claim then lied = true end end
        local loser = lied and last.p or caller
        reveal = { cards = last.cards, lied = lied, caller = caller, loser = loser }
        msg = string.format("%s called cheat on %s — %s", caller == 1 and "You" or NAMES[caller], last.p == 1 and "you" or NAMES[last.p],
            lied and "it was a lie!" or "it was the truth!")
        phase = "reveal"
        status(); G.redraw()
        UIManager:scheduleIn(2.5, function()
            if closed then return end
            local n = #pile
            giveAll(loser, pile)
            pile, reveal = {}, nil
            msg = (loser == 1 and "You pick up" or (NAMES[loser] .. " picks up")) .. " the pile (" .. n .. " card" .. (n == 1 and "" or "s") .. ")"
            -- an emptied hand that survived the challenge wins
            for p = 1, 4 do if size(p) == 0 then return endGame(p) end end
            nextTurn()
        end)
    end
    local function othersDecide()
        for i = 1, 3 do
            local c = (last.p + i - 1) % 4 + 1
            if c ~= 1 and c ~= last.p and cpuCalls(c, last.p, #last.cards) then return challenge(c) end
        end
        if size(last.p) == 0 then return endGame(last.p) end
        nextTurn()
    end
    local function played(p, cards)
        for _, c in ipairs(cards) do pile[#pile + 1] = c end
        last = { p = p, cards = cards, claim = need }
        msg = string.format("%s: %d × %s", p == 1 and "You play" or (NAMES[p] .. " plays"), #cards, plural(need, #cards))
        if p == 1 then
            UIManager:scheduleIn(1.2, function() if not closed and phase == "wait" then othersDecide() end end)
            phase = "wait"
            status(); G.redraw()
        else
            -- your chance to call it; it goes on by itself after a few seconds
            phase = "doubt"
            timer = timer + 1
            local mine = timer
            status(); G.redraw()
            UIManager:scheduleIn(5, function() if not closed and phase == "doubt" and timer == mine then othersDecide() end end)
        end
    end
    advance = function()
        status(); G.redraw()
        if closed or phase ~= "play" or turn == 1 then return end
        UIManager:scheduleIn(1.2, function()
            if closed or phase ~= "play" or turn == 1 then return end
            played(turn, cpuPlay(turn))
        end)
    end

    -- ---------------------------------------------------------------- drawing
    local function tiles(w, h)
        local cols, gap = 7, 10
        local tw = math.floor((w - 20 - (cols - 1) * gap) / cols)
        local th = 150
        local out = {}
        for r = 1, 13 do
            local row, col = r <= 7 and 0 or 1, r <= 7 and r - 1 or r - 8
            local x0 = row == 0 and 10 or 10 + math.floor((tw + gap) / 2)
            out[r] = { x = x0 + col * (tw + gap), y = h - 2 * th - gap - 10 + row * (th + gap), w = tw, h = th }
        end
        return out
    end
    local function bigButtons(w, h)
        local t = tiles(w, h)
        local y = t[1].y - 120
        return { a = { x = 20, y = y, w = math.floor(w / 2) - 30, h = 100 }, b = { x = math.floor(w / 2) + 10, y = y, w = math.floor(w / 2) - 30, h = 100 } }
    end
    local function selCount() local n = 0 for r = 1, 13 do n = n + sel[r] end return n end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        -- opponents
        local seats = { { 2, 20 }, { 3, math.floor(w / 2) - 150 }, { 4, w - 320 } }
        for _, sp in ipairs(seats) do
            local p, sx = sp[1], sp[2]
            local on = turn == p and (phase == "play" or phase == "doubt")
            K.rbox(bb, x + sx, y + 14, 300, 110, on and K.C.lyellow or K.rgb(0x1E, 0x5A, 0x3C), false, nil, 18)
            K.drawText(bb, NAMES[p], 30, x + sx, y + 20, 300, 44, on and K.BLACK or K.WHITE, true)
            K.drawText(bb, size(p) .. " cards", 26, x + sx, y + 66, 300, 44, on and K.BLACK or K.C.lyellow, false)
        end
        -- the pile
        local cw, ch = 130, 182
        local px, py = math.floor(w / 2 - cw / 2), 170
        if #pile > 0 then
            for i = math.min(3, #pile), 1, -1 do K.card(bb, x + px + i * 6, y + py + i * 6, cw, ch, 1, 1, false) end
            K.drawText(bb, "pile " .. #pile, 26, x + px - 200, y + py + 70, 190, 40, K.WHITE, true)
        else
            K.rbox(bb, x + px, y + py, cw, ch, false, K.C.lgreen, 3, 14)
            K.drawText(bb, "empty", 24, x + px, y + py + 70, cw, 40, K.C.lgreen)
        end
        if reveal then
            local n = #reveal.cards
            local rx = math.floor(w / 2 - (n * 140 - 10) / 2)
            for i, c in ipairs(reveal.cards) do
                K.card(bb, x + rx + (i - 1) * 140, y + py + ch + 30, cw, ch, c.r, c.s, true, c.r ~= last.claim)
            end
            K.drawText(bb, reveal.lied and "LIE!" or "TRUTH", 44, x, y + py + 2 * ch + 50, w, 60, reveal.lied and K.C.red or K.C.lgreen, true)
        else
            K.drawText(bb, ((phase == "doubt" or phase == "wait") and "Claim: " or "Next: ") .. RN[need], 44, x + px + cw + 30, y + py + 50, 300, 70, K.C.lyellow, true)
        end
        if msg then K.drawText(bb, msg, 30, x, y + py + ch + (reveal and 290 or 40), w, 44, K.WHITE, true) end
        -- your hand: one tile per rank
        local T = tiles(w, h)
        local mine = phase == "play" and turn == 1
        for r = 1, 13 do
            local t, n = T[r], count(1, r)
            local s = sel[r]
            local fill = n == 0 and K.rgb(0x2E, 0x6E, 0x4E) or (s > 0 and K.C.yellow or K.WHITE)
            K.rbox(bb, x + t.x, y + t.y, t.w, t.h, fill, r == need and mine and K.C.orange or K.BLACK, r == need and mine and 6 or 2, 14)
            if n > 0 then
                K.drawText(bb, RN[r], 44, x + t.x, y + t.y + 6, t.w, 64, K.BLACK, true)
                -- one suit pip per card, red/black
                local pw = math.floor(t.w / 4)
                for i, su in ipairs(hands[1][r]) do
                    K.drawText(bb, ({ "♠", "♥", "♦", "♣" })[su], 26, x + t.x + (i - 1) * pw, y + t.y + 70, pw, 34, (su == 2 or su == 3) and K.C.red or K.BLACK)
                end
                if s > 0 then K.drawText(bb, "play " .. s, 22, x + t.x, y + t.y + t.h - 40, t.w, 34, K.C.blue, true) end
            else
                K.drawText(bb, RN[r], 36, x + t.x, y + t.y + 40, t.w, 60, K.rgb(0x5E, 0x9E, 0x7E), true)
            end
        end
        local B = bigButtons(w, h)
        local function btn(b, text, col)
            K.rbox(bb, x + b.x, y + b.y, b.w, b.h, col, K.BLACK, 3, 20)
            K.drawText(bb, text, 32, x + b.x, y + b.y, b.w, b.h, K.BLACK, true)
        end
        if phase == "doubt" then
            btn(B.a, "Cheat!", K.rgb(0xFF, 0x9A, 0x9A))
            btn(B.b, "Believe it", K.C.lgreen)
        elseif mine then
            local n = selCount()
            if n == 0 then
                K.drawText(bb, "Your turn: pick 1–4 cards to play as " .. plural(need, 2), 28, x, y + B.a.y + 30, w, 44, K.C.lyellow, true)
            else
                btn(B.a, string.format("Play %d × %s", n, plural(need, n)), K.C.lyellow)
                btn(B.b, "Clear", K.WHITE)
            end
        end
        if phase == "over" then
            local bw, bh = w - 160, 300
            local bx, by = x + 80, y + 300
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, winner == 1 and "You win!" or (NAMES[winner] .. " wins"), 48, bx, by + 40, bw, 70, winner == 1 and K.C.green or K.C.red, true)
            K.drawText(bb, winner == 1 and "Out of cards, no questions asked." or "They got rid of every card.", 28, bx, by + 130, bw, 44, K.DARK)
            K.drawText(bb, "Tap for a new game", 28, bx, by + bh - 80, bw, 50, K.C.blue, true)
        end
    end
    local function inside(b, tx, ty) return tx >= b.x and tx < b.x + b.w and ty >= b.y and ty < b.y + b.h end
    local function tap(tx, ty)
        if phase == "over" then deal(); advance(); return end
        local B = bigButtons(G.bw, G.bh)
        if phase == "doubt" then
            if inside(B.a, tx, ty) then timer = timer + 1; challenge(1)
            elseif inside(B.b, tx, ty) then timer = timer + 1; othersDecide() end
            return
        end
        if phase ~= "play" or turn ~= 1 then return end
        local n = selCount()
        if n > 0 and inside(B.a, tx, ty) then
            local cards = {}
            for r = 1, 13 do for _ = 1, sel[r] do cards[#cards + 1] = take(1, r) end sel[r] = 0 end
            played(1, cards)
            return
        end
        if n > 0 and inside(B.b, tx, ty) then for r = 1, 13 do sel[r] = 0 end G.redraw() return end
        for r, t in ipairs(tiles(G.bw, G.bh)) do
            if inside(t, tx, ty) and count(1, r) > 0 then
                -- each tap adds one more card of this rank; past what you hold (or 4 in all) it goes back to none
                if sel[r] < count(1, r) and n < 4 then sel[r] = sel[r] + 1 else sel[r] = 0 end
                G.redraw()
                return
            end
        end
    end
    deal()
    G = K.game{ title = "Cheat", color = K.rgb(0x5B, 0x2C, 0x83), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "New game", callback = function() if phase == "reveal" or phase == "wait" then return end deal(); advance() end },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end } } } }
    advance(); G.show()
end
