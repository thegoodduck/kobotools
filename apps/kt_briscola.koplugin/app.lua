-- Briscola: The Italian trick-taking card game for two: no need to follow suit, trumps win, aces and threes are worth the most
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("briscola")
    local stats = st:readSetting("stats", { won = 0, lost = 0, drawn = 0 })
    local SUITCH = { "♠", "♥", "♦", "♣" }
    local SUITNAME = { "spades", "hearts", "diamonds", "clubs" }
    local RANKS = { 1, 2, 3, 4, 5, 6, 7, 11, 12, 13 }
    local RNAME = { [1] = "A", [11] = "J", [12] = "Q", [13] = "K" }
    local PTS = { [1] = 11, [3] = 10, [13] = 4, [12] = 3, [11] = 2 }
    -- trick strength: A > 3 > K > Q > J > 7 > 6 > 5 > 4 > 2
    local STR = { [1] = 10, [3] = 9, [13] = 8, [12] = 7, [11] = 6, [7] = 5, [6] = 4, [5] = 3, [4] = 2, [2] = 1 }
    -- players: 1 you, 2 computer
    local deck, trump, hands, won, trick, leader, turn, phase, msg, gen, G
    local closed = false
    local function pts(c) return PTS[c.r] or 0 end
    local function cname(c) return (RNAME[c.r] or tostring(c.r)) .. SUITCH[c.s] end
    local function total(p) local n = 0 for _, c in ipairs(won[p]) do n = n + pts(c) end return n end
    -- does card b (played second) beat card a (led)?
    local function beats(b, a, ts)
        if b.s == a.s then return STR[b.r] > STR[a.r] end
        return b.s == ts
    end
    local function sortHand()
        table.sort(hands[1], function(a, b)
            local ta, tb = a.s == trump.s, b.s == trump.s
            if ta ~= tb then return tb end
            if a.s ~= b.s then return a.s < b.s end
            return STR[a.r] < STR[b.r]
        end)
    end
    local function newHand()
        deck = {}
        for s = 1, 4 do for _, r in ipairs(RANKS) do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        hands, won, trick = { {}, {} }, { {}, {} }, {}
        for _ = 1, 3 do for p = 1, 2 do hands[p][#hands[p] + 1] = table.remove(deck) end end
        -- the next card is turned up as trump and goes under the deck: it is the last one drawn
        trump = table.remove(deck)
        table.insert(deck, 1, trump)
        leader = (leader or math.random(2)) % 2 + 1
        turn, phase, msg = leader, "play", nil
        gen = (gen or 0) + 1
        sortHand()
    end

    -- ---------------------------------------------------------------- computer
    -- once the deck is empty every card is known: search the rest of the hand exactly
    local function endgame(h1, h2, lead, ledCard, mover)
        -- returns best (points for computer - points for you) from here, and the card index to play
        local function rec(hh, ld, led, mv)
            if #hh[1] == 0 and #hh[2] == 0 then return 0 end
            local best, bi
            for i, c in ipairs(hh[mv]) do
                local nh = { {}, {} }
                for p = 1, 2 do for j, x in ipairs(hh[p]) do if not (p == mv and j == i) then nh[p][#nh[p] + 1] = x end end end
                local v
                if not led then
                    v = rec(nh, mv, c, 3 - mv)
                else
                    local winner = beats(c, led, trump.s) and mv or ld
                    local p = pts(c) + pts(led)
                    v = (winner == 2 and p or -p) + rec(nh, winner, nil, winner)
                end
                if not best or (mv == 2 and v > best) or (mv == 1 and v < best) then best, bi = v, i end
            end
            return best, bi
        end
        return rec({ h1, h2 }, lead, ledCard, mover)
    end
    local function cpuChoose()
        local h = hands[2]
        if #deck == 0 then
            local led = #trick == 1 and trick[1].c or nil
            local _, i = endgame(hands[1], h, leader, led, 2)
            return i
        end
        local ts = trump.s
        local function cheap(i) local c = h[i] return pts(c) * 10 + (c.s == ts and 40 or 0) + STR[c.r] end
        if #trick == 0 then
            -- lead the cheapest card, keeping trumps and big cards back
            local bi
            for i = 1, #h do if not bi or cheap(i) < cheap(bi) then bi = i end end
            return bi
        end
        local a = trick[1].c
        local value = pts(a)
        -- cheapest card that wins the trick, and cheapest card overall
        local win, low
        for i, c in ipairs(h) do
            if beats(c, a, ts) and (not win or cheap(i) < cheap(win)) then win = i end
            if not low or cheap(i) < cheap(low) then low = i end
        end
        if win then
            local c = h[win]
            local cost = (c.s == ts and 6 or 0) + pts(c)
            -- winning with a same-suit card is free points; a trump is worth spending on a big card
            if c.s ~= ts and c.s == a.s then return win end
            if value >= 10 or (value >= 3 and cost <= 6) or (value + pts(c) >= 10 and pts(c) < 10) then return win end
        end
        return low
    end

    -- ---------------------------------------------------------------- flow
    local function status()
        G.set(string.format("Trump %s %s  ·  deck %d  ·  you %d pts · computer %d pts", SUITCH[trump.s], SUITNAME[trump.s], #deck, total(1), total(2)))
    end
    local advance
    local function finish()
        local g = gen
        if phase == "done" then return end
        local lead, resp = trick[1], trick[2]
        local winner = beats(resp.c, lead.c, trump.s) and resp.p or lead.p
        local p = pts(lead.c) + pts(resp.c)
        won[winner][#won[winner] + 1] = lead.c
        won[winner][#won[winner] + 1] = resp.c
        msg = (winner == 1 and "You take the trick" or "The computer takes the trick") .. (p > 0 and string.format(" (+%d)", p) or "")
        trick = {}
        -- winner draws first; the turned-up trump is the very last card
        if #deck > 0 then
            hands[winner][#hands[winner] + 1] = table.remove(deck)
            hands[3 - winner][#hands[3 - winner] + 1] = table.remove(deck)
            sortHand()
        end
        leader, turn = winner, winner
        if #hands[1] == 0 and #hands[2] == 0 then
            phase = "done"
            local a, b = total(1), total(2)
            if a > b then stats.won = stats.won + 1 elseif b > a then stats.lost = stats.lost + 1 else stats.drawn = stats.drawn + 1 end
            st:saveSetting("stats", stats); st:flush()
        end
        if g == gen then advance() end
    end
    local function playCard(p, i)
        local c = table.remove(hands[p], i)
        trick[#trick + 1] = { p = p, c = c }
        if p == 2 then msg = "Computer plays " .. cname(c) elseif #trick == 1 then msg = nil end
        if #trick == 2 then
            turn = 0
            status(); G.redraw()
            local g = gen
            UIManager:scheduleIn(2, function() if not closed and g == gen then finish() end end)
        else
            turn = 3 - p
            advance()
        end
    end
    advance = function()
        status(); G.redraw()
        if closed or phase ~= "play" or turn ~= 2 then return end
        local g = gen
        UIManager:scheduleIn(1, function()
            if closed or g ~= gen or phase ~= "play" or turn ~= 2 then return end
            playCard(2, cpuChoose())
        end)
    end

    -- ---------------------------------------------------------------- drawing
    local HW, HH = 210, 294
    local function handLayout(w, h)
        local n = #hands[1]
        local pos = {}
        local x0 = math.floor((w - (n * HW + (n - 1) * 30)) / 2)
        for i = 1, n do pos[i] = { x = x0 + (i - 1) * (HW + 30), y = h - HH - 16 } end
        return pos
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        -- computer's hand (backs)
        local bw = 110
        for i = 1, #hands[2] do K.card(bb, x + math.floor(w / 2) - 185 + (i - 1) * 130, y + 14, bw, math.floor(bw * 1.4), 1, 1, false) end
        K.drawText(bb, string.format("Computer  ·  %d cards won", #won[2]), 24, x, y + 175, w, 34, K.WHITE, true)
        -- deck with the trump card turned up across it
        local cw, ch = 150, 210
        local dx, dy = x + 40, y + 260
        if #deck > 0 then
            -- the turned-up trump lies beside the deck (it is drawn last)
            if #deck > 1 then
                K.card(bb, dx, dy, cw, ch, 1, 1, false)
                K.drawText(bb, tostring(#deck - 1) .. " left", 26, dx, dy + ch + 6, cw, 40, K.WHITE, true)
            end
            K.card(bb, dx + cw + 18, dy, cw, ch, trump.r, trump.s, true)
            K.drawText(bb, "trump", 26, dx + cw + 18, dy + ch + 6, cw, 40, K.C.lyellow, true)
        else
            K.rbox(bb, dx, dy, cw, ch, false, K.C.lgreen, 3, 14)
            K.drawText(bb, "Trump", 24, dx, dy + 30, cw, 40, K.C.lgreen, true)
            K.drawText(bb, SUITCH[trump.s], 70, dx, dy + 80, cw, 90, (trump.s == 2 or trump.s == 3) and K.C.red or K.WHITE, true)
        end
        -- the trick in the middle
        local tx = x + math.floor(w / 2) + 10
        for k, t in ipairs(trick) do
            K.card(bb, tx + (k - 1) * 170, y + 250 + (t.p == 2 and 0 or 60), cw + 20, ch + 28, t.c.r, t.c.s, true)
        end
        -- your side
        local pos = handLayout(w, h)
        local text = msg or ""
        if phase == "play" and turn == 1 then text = (msg and (msg .. " — ") or "") .. "your turn" end
        K.drawText(bb, text, 28, x, y + h - HH - 120, w, 40, K.C.lyellow, true)
        K.drawText(bb, string.format("You  ·  %d cards won", #won[1]), 24, x, y + h - HH - 72, w, 34, K.WHITE, true)
        for i, c in ipairs(hands[1]) do
            K.card(bb, x + pos[i].x, y + pos[i].y, HW, HH, c.r, c.s, true)
            if c.s == trump.s then K.drawText(bb, "trump", 22, x + pos[i].x, y + pos[i].y + HH - 40, HW, 32, K.C.red, true) end
        end
        if phase == "done" then
            local a, b = total(1), total(2)
            local bx, bwid, bh = x + 70, w - 140, 400
            local by = y + math.floor((h - bh) / 2) - 40
            K.rbox(bb, bx, by, bwid, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, a > b and "You win!" or (b > a and "The computer wins" or "A draw: 60 each"), 44, bx, by + 30, bwid, 64, a > b and K.C.green or K.BLACK, true)
            K.drawText(bb, string.format("You %d  ·  Computer %d   (of 120)", a, b), 32, bx, by + 120, bwid, 50, K.BLACK, true)
            K.drawText(bb, string.format("Hands won %d · lost %d · drawn %d", stats.won, stats.lost, stats.drawn), 26, bx, by + 200, bwid, 40, K.DARK)
            K.drawText(bb, "Tap for a new hand", 28, bx, by + 300, bwid, 50, K.C.blue, true)
        end
    end
    local function tap(tx, ty)
        if phase == "done" then newHand(); advance() return end
        if turn ~= 1 then return end
        local pos = handLayout(G.bw, G.bh)
        local hit, hd
        for i, p in ipairs(pos) do
            local d = math.abs(tx - (p.x + HW / 2))
            if ty >= p.y - 40 and (not hd or d < hd) then hit, hd = i, d end
        end
        if hit then playCard(1, hit) end
    end
    newHand()
    G = K.game{ keep = { app = "briscola",
            get = function()
                if closed or turn ~= 1 or phase ~= "play" or #trick > 0 then return false end
                return { deck = deck, trump = trump, hands = hands, won = won, leader = leader }
            end,
            set = function(t)
                if type(t.hands) ~= "table" or #t.hands ~= 2 or type(t.deck) ~= "table" or type(t.trump) ~= "table" or type(t.won) ~= "table" then return false end
                deck, trump, hands, won, leader = t.deck, t.trump, t.hands, t.won, tonumber(t.leader) or 1
                trick, turn, phase, msg = {}, 1, "play", "Game resumed"
            end },
        title = "Briscola", color = K.rgb(0x2E, 0x7D, 0x4F), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "New hand", callback = function() newHand(); advance() end },
          { text = "Won cards", callback = function()
            local function pile(p)
                local t = {}
                for _, c in ipairs(won[p]) do if pts(c) > 0 then t[#t + 1] = cname(c) end end
                return (#t > 0 and table.concat(t, " ") or "no counting cards") .. string.format("  =  %d points", total(p))
            end
            K.viewer("Won cards", "You (" .. #won[1] .. " cards): " .. pile(1) .. "\n\nComputer (" .. #won[2] .. " cards): " .. pile(2))
          end },
          { text = "Stats", callback = function() K.info(string.format("Hands won %d, lost %d, drawn %d", stats.won, stats.lost, stats.drawn)) end } } } }
    advance(); G.show()
end
