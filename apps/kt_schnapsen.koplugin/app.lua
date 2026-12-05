-- Schnapsen: Sixty-six for two with 20 cards: marriages, trump jack swap, closing the talon; first to 66 wins the deal, 7 game points the match
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("schnapsen")
    local stats = st:readSetting("stats", { won = 0, lost = 0 })
    local GOAL = 7
    local SUITCH = { "♠", "♥", "♦", "♣" }
    local RANKS = { 1, 10, 13, 12, 11 } -- A 10 K Q J
    local RNAME = { [1] = "A", [10] = "10", [11] = "J", [12] = "Q", [13] = "K" }
    local VAL = { [1] = 11, [10] = 10, [13] = 4, [12] = 3, [11] = 2 }
    local function key(c) return c.s * 100 + c.r end
    local function cname(c) return RNAME[c.r] .. SUITCH[c.s] end
    -- players: 1 you, 2 computer
    local talon, trump, closed, hands, won, tricks, marr, leader, turn, trick, phase, msg, gen, gp, dealer, result, G
    local closedAt -- opponent's points and tricks when the talon was closed
    local closed_ui = false
    local function strict() return closed or #talon == 0 end
    local function cardPts(p) local n = 0 for _, c in ipairs(won[p]) do n = n + VAL[c.r] end return n end
    local function score(p) return cardPts(p) + (tricks[p] > 0 and marr[p] or 0) end
    -- does b (played second) beat a?
    local function beats(b, a)
        if b.s == a.s then return VAL[b.r] > VAL[a.r] end
        return b.s == trump.s
    end
    local function sortHand()
        table.sort(hands[1], function(a, b)
            local ta, tb = a.s == trump.s, b.s == trump.s
            if ta ~= tb then return tb end
            if a.s ~= b.s then return a.s < b.s end
            return VAL[a.r] > VAL[b.r]
        end)
    end
    -- cards p may play now (only restricted when following in strict play)
    local function legal(h, led)
        if not led or not strict() then return h end
        local same, higher, trumps = {}, {}, {}
        for _, c in ipairs(h) do
            if c.s == led.s then same[#same + 1] = c; if VAL[c.r] > VAL[led.r] then higher[#higher + 1] = c end
            elseif c.s == trump.s then trumps[#trumps + 1] = c end
        end
        if #higher > 0 then return higher end
        if #same > 0 then return same end
        if #trumps > 0 then return trumps end
        return h
    end
    local function isLegal(h, led, c) for _, x in ipairs(legal(h, led)) do if x == c then return true end end return false end
    local function hasPartner(h, c)
        if c.r ~= 12 and c.r ~= 13 then return false end
        local want = c.r == 12 and 13 or 12
        for _, x in ipairs(h) do if x.s == c.s and x.r == want then return true end end
        return false
    end

    local function newDeal()
        local deck = {}
        for s = 1, 4 do for _, r in ipairs(RANKS) do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        hands, won, tricks, marr, trick = { {}, {} }, { {}, {} }, { 0, 0 }, { 0, 0 }, {}
        for _ = 1, 5 do for p = 1, 2 do hands[p][#hands[p] + 1] = table.remove(deck) end end
        trump = table.remove(deck)
        talon = deck
        table.insert(talon, 1, trump) -- drawn last
        closed, closedAt, result = nil, nil, nil
        dealer = (dealer or math.random(2)) % 2 + 1
        leader = dealer % 2 + 1
        turn, phase, msg = leader, "play", nil
        gen = (gen or 0) + 1
        sortHand()
    end
    local function newMatch()
        gp = { 0, 0 }
        newDeal()
    end

    -- ---------------------------------------------------------------- deal result
    -- game points for winner w: 3 if the loser took no trick, 2 if under 33, else 1
    local function points(w, sc, tr)
        local l = 3 - w
        if tr[l] == 0 then return 3 end
        if sc[l] < 33 then return 2 end
        return 1
    end
    -- outcome when a trick ends: winner (or nil to play on) and game points
    local function outcome(sc, tr, lastWinner, cardsLeft)
        for p = 1, 2 do
            if sc[p] >= 66 and tr[p] > 0 then
                if closed and closed ~= p then
                    -- the player who closed failed: the other wins at least 2
                    return p, math.max(2, points(p, sc, tr))
                end
                return p, points(p, sc, tr)
            end
        end
        if cardsLeft == 0 then
            if closed then
                local w = 3 - closed
                local base = closedAt and closedAt.tricks == 0 and 3 or 2
                return w, base
            end
            return lastWinner, points(lastWinner, sc, tr)
        end
    end

    -- ---------------------------------------------------------------- computer
    -- exact search with both hands known and strict rules: value = game points for the computer (negative: for you)
    local function search(h1, h2, ld, led, mv, sc, tr)
        local hh = { h1, h2 }
        local opts = legal(hh[mv], led)
        local best, bi
        for _, c in ipairs(opts) do
            local nh = { {}, {} }
            for p = 1, 2 do for _, x in ipairs(hh[p]) do if not (p == mv and x == c) then nh[p][#nh[p] + 1] = x end end end
            local v
            if not led then
                v = search(nh[1], nh[2], mv, c, 3 - mv, sc, tr)
            else
                local w = beats(c, led) and mv or ld
                local ns, nt = { sc[1], sc[2] }, { tr[1], tr[2] }
                ns[w] = ns[w] + VAL[c.r] + VAL[led.r]
                if nt[w] == 0 then ns[w] = ns[w] + marr[w] end -- marriages count from the first trick
                nt[w] = nt[w] + 1
                local win, g = outcome(ns, nt, w, #nh[1] + #nh[2])
                if win then v = win == 2 and g or -g
                else v = search(nh[1], nh[2], w, nil, w, ns, nt) end
            end
            if not best or (mv == 2 and v > best) or (mv == 1 and v < best) then best, bi = v, c end
        end
        return best, bi
    end
    local function unseen()
        local seen = {}
        for _, c in ipairs(hands[2]) do seen[key(c)] = true end
        for p = 1, 2 do for _, c in ipairs(won[p]) do seen[key(c)] = true end end
        for _, t in ipairs(trick) do seen[key(t.c)] = true end
        local out = {}
        for s = 1, 4 do for _, r in ipairs(RANKS) do if not seen[s * 100 + r] then out[#out + 1] = { r = r, s = s } end end end
        return out
    end
    local function strictChoice()
        local led = #trick == 1 and trick[1].c or nil
        local sc, tr = { cardPts(1), cardPts(2) }, { tricks[1], tricks[2] }
        -- marriage points already announced count once a trick is won
        for p = 1, 2 do if tr[p] > 0 then sc[p] = sc[p] + marr[p] end end
        if #talon == 0 then
            local _, c = search(hands[1], hands[2], leader, led, 2, sc, tr)
            return c
        end
        -- closed with cards still in the talon: try several guesses of your hand
        local pool = unseen()
        local totals = {}
        for _ = 1, 12 do
            K.shuffle(pool)
            local guess = {}
            for i = 1, #hands[1] do guess[i] = pool[i] end
            for _, c in ipairs(legal(hands[2], led)) do
                local nh2 = {}
                for _, x in ipairs(hands[2]) do if x ~= c then nh2[#nh2 + 1] = x end end
                local v
                if not led then
                    v = search(guess, nh2, 2, c, 1, sc, tr)
                else
                    local w = beats(c, led) and 2 or 1
                    local ns, nt = { sc[1], sc[2] }, { tr[1], tr[2] }
                    ns[w] = ns[w] + VAL[c.r] + VAL[led.r]
                    if nt[w] == 0 then ns[w] = ns[w] + marr[w] end
                    nt[w] = nt[w] + 1
                    local win, g = outcome(ns, nt, w, #guess + #nh2)
                    if win then v = win == 2 and g or -g else v = search(guess, nh2, w, nil, w, ns, nt) end
                end
                totals[c] = (totals[c] or 0) + v
            end
        end
        local best, bc
        for c, v in pairs(totals) do if not best or v > best then best, bc = v, c end end
        return bc
    end
    local function cheap(c) return VAL[c.r] * 10 + (c.s == trump.s and 60 or 0) end
    local function idx(h, c) for i, x in ipairs(h) do if x == c then return i end end end
    -- returns card index and whether to announce a marriage with it
    local function cpuChoose()
        local h = hands[2]
        if strict() then
            local c = strictChoice()
            local m = not trick[1] and hasPartner(h, c)
            return idx(h, c), m
        end
        if #trick == 0 then
            -- announce a marriage when there is one (trump marriage first), leading its queen
            local mq
            for _, c in ipairs(h) do if c.r == 12 and hasPartner(h, c) and (not mq or c.s == trump.s) then mq = c end end
            if mq then return idx(h, mq), true end
            local bi
            for i, c in ipairs(h) do
                -- keep the kings and queens that might still marry
                local v = cheap(c) + ((c.r == 12 or c.r == 13) and 15 or 0)
                if not bi or v < cheap(h[bi]) + ((h[bi].r == 12 or h[bi].r == 13) and 15 or 0) then bi = i end
            end
            return bi, false
        end
        local a = trick[1].c
        local win, low
        for i, c in ipairs(h) do
            if beats(c, a) and (not win or cheap(c) < cheap(h[win])) then win = i end
            if not low or cheap(c) < cheap(h[low]) then low = i end
        end
        if win then
            local c = h[win]
            if c.s == a.s then return win, false end
            if VAL[a.r] >= 10 or score(2) + VAL[a.r] + VAL[c.r] >= 66 then return win, false end
        end
        return low, false
    end
    local function cpuExtras()
        -- before leading: swap the trump jack, close when well ahead
        if not closed and #talon > 2 then
            for i, c in ipairs(hands[2]) do
                if c.s == trump.s and c.r == 11 then
                    hands[2][i] = trump
                    talon[1] = c
                    trump = c
                    msg = "The computer swaps the trump jack for " .. cname(hands[2][i])
                    break
                end
            end
            local high = 0
            for _, c in ipairs(hands[2]) do if c.s == trump.s and VAL[c.r] >= 10 then high = high + 1 end end
            if score(2) >= 50 and high >= 2 and tricks[2] > 0 then
                closed = 2
                closedAt = { pts = score(1), tricks = tricks[1] }
                msg = "The computer closes the talon"
            end
        end
    end

    -- ---------------------------------------------------------------- flow
    local function status()
        G.set(string.format("Trump %s · talon %d%s · you %d · computer %d · games %d–%d (to %d)",
            SUITCH[trump.s], #talon, closed and " (closed)" or "", score(1), score(2), gp[1], gp[2], GOAL))
    end
    local advance
    local function endDeal(w, g, why)
        phase = "done"
        gp[w] = gp[w] + g
        result = { w = w, g = g, why = why, sc = { score(1), score(2) } }
        if gp[w] >= GOAL then
            result.match = w
            if w == 1 then stats.won = stats.won + 1 else stats.lost = stats.lost + 1 end
            st:saveSetting("stats", stats); st:flush()
        end
    end
    local function finish()
        local g0 = gen
        local a, b = trick[1], trick[2]
        local w = beats(b.c, a.c) and b.p or a.p
        won[w][#won[w] + 1] = a.c
        won[w][#won[w] + 1] = b.c
        tricks[w] = tricks[w] + 1
        trick = {}
        msg = (w == 1 and "You take the trick" or "The computer takes the trick") .. string.format(" (+%d)", VAL[a.c.r] + VAL[b.c.r])
        if not closed and #talon > 0 then
            hands[w][#hands[w] + 1] = table.remove(talon)
            hands[3 - w][#hands[3 - w] + 1] = table.remove(talon)
            sortHand()
        end
        leader, turn = w, w
        local win, g = outcome({ score(1), score(2) }, tricks, w, #hands[1] + #hands[2])
        if win then
            local why
            if score(win) >= 66 then why = (win == 1 and "You reach " or "The computer reaches ") .. score(win)
            elseif closed then why = (closed == 1 and "You" or "The computer") .. " closed the talon but didn't reach 66"
            else why = (win == 1 and "You" or "The computer") .. " took the last trick" end
            endDeal(win, g, why)
        end
        if g0 == gen then advance() end
    end
    local function playCard(p, i, marriage)
        local c = table.remove(hands[p], i)
        if marriage then
            local m = c.s == trump.s and 40 or 20
            marr[p] = marr[p] + m
            msg = (p == 1 and "You announce" or "The computer announces") .. string.format(" a marriage in %s (+%d)", SUITCH[c.s], m)
                .. (tricks[p] == 0 and ", counted after a trick" or "")
            if tricks[p] > 0 and score(p) >= 66 then
                trick[#trick + 1] = { p = p, c = c }
                endDeal(p, points(p, { score(1), score(2) }, tricks), (p == 1 and "You reach " or "The computer reaches ") .. score(p) .. " with a marriage")
                return advance()
            end
        elseif p == 2 then
            msg = (msg and #trick == 0 and msg:find("^The computer [sc]") and (msg .. " · ") or "") .. "Computer plays " .. cname(c)
        else msg = nil end
        trick[#trick + 1] = { p = p, c = c }
        if #trick == 2 then
            turn = 0
            status(); G.redraw()
            local g = gen
            UIManager:scheduleIn(2, function() if not closed_ui and g == gen then finish() end end)
        else
            turn = 3 - p
            advance()
        end
    end
    advance = function()
        status(); G.redraw()
        if closed_ui or phase ~= "play" or turn ~= 2 then return end
        local g = gen
        UIManager:scheduleIn(1, function()
            if closed_ui or g ~= gen or phase ~= "play" or turn ~= 2 then return end
            if #trick == 0 then cpuExtras() end
            local i, m = cpuChoose()
            playCard(2, i, m)
        end)
    end

    -- ---------------------------------------------------------------- drawing
    local HW, HH = 182, 256
    local function handLayout(w, h)
        local n = #hands[1]
        local gap = 14
        local pos = {}
        local x0 = math.floor((w - (n * HW + (n - 1) * gap)) / 2)
        for i = 1, n do pos[i] = { x = x0 + (i - 1) * (HW + gap), y = h - HH - 16 } end
        return pos
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local bw = 96
        local n2 = #hands[2]
        for i = 1, n2 do K.card(bb, x + math.floor((w - (n2 * 112 - 16)) / 2) + (i - 1) * 112, y + 14, bw, math.floor(bw * 1.4), 1, 1, false) end
        K.drawText(bb, string.format("Computer  ·  %d trick%s", tricks[2], tricks[2] == 1 and "" or "s"), 24, x, y + 160, w, 34, K.WHITE, true)
        -- talon and trump
        local cw, ch = 140, 196
        local dx, dy = x + 36, y + 240
        if #talon > 0 then
            if #talon > 1 then
                K.card(bb, dx, dy, cw, ch, 1, 1, false)
                K.drawText(bb, tostring(#talon - 1), 26, dx, dy + ch + 4, cw, 36, K.WHITE, true)
            end
            if closed then
                K.card(bb, dx + cw + 14, dy, cw, ch, 1, 1, false)
                K.drawText(bb, "closed", 26, dx + cw + 14, dy + ch + 4, cw, 36, K.C.lyellow, true)
            else
                K.card(bb, dx + cw + 14, dy, cw, ch, trump.r, trump.s, true)
                K.drawText(bb, "trump", 26, dx + cw + 14, dy + ch + 4, cw, 36, K.C.lyellow, true)
            end
        else
            K.rbox(bb, dx, dy, cw, ch, false, K.C.lgreen, 3, 14)
            K.drawText(bb, "Trump", 24, dx, dy + 30, cw, 36, K.C.lgreen, true)
            K.drawText(bb, SUITCH[trump.s], 70, dx, dy + 70, cw, 90, (trump.s == 2 or trump.s == 3) and K.C.red or K.WHITE, true)
        end
        local tx = x + math.floor(w / 2) + 30
        for k, t in ipairs(trick) do
            K.card(bb, tx + (k - 1) * 160, y + 236 + (t.p == 2 and 0 or 56), cw + 10, ch + 14, t.c.r, t.c.s, true)
        end
        -- your side
        local pos = handLayout(w, h)
        local text = msg or ""
        if phase == "play" and turn == 1 then
            text = (msg and (msg .. " — ") or "") .. (trick[1] and (strict() and "follow suit, beat it if you can" or "your turn") or "your lead")
        end
        K.drawText(bb, text, 26, x, y + h - HH - 104, w, 40, K.C.lyellow, true)
        K.drawText(bb, string.format("You  ·  %d trick%s%s", tricks[1], tricks[1] == 1 and "" or "s", marr[1] > 0 and string.format("  ·  marriages %d", marr[1]) or ""), 24, x, y + h - HH - 62, w, 34, K.WHITE, true)
        local led = trick[1] and trick[1].c
        for i, c in ipairs(hands[1]) do
            local ok = phase == "play" and turn == 1 and isLegal(hands[1], led, c)
            local lift = (phase == "play" and turn == 1 and ok and led and strict()) and 18 or 0
            K.card(bb, x + pos[i].x, y + pos[i].y - lift, HW, HH, c.r, c.s, true)
            if phase == "play" and turn == 1 and not ok then K.rbox(bb, x + pos[i].x, y + pos[i].y, HW, HH, false, K.DARK, 6, 12) end
            if not led and phase == "play" and turn == 1 and hasPartner(hands[1], c) then
                K.drawText(bb, "marriage", 20, x + pos[i].x, y + pos[i].y + HH - 36, HW, 30, K.C.red, true)
            end
        end
        if phase == "done" and result then
            local bx, bwid, bh = x + 60, w - 120, 440
            local by = y + math.floor((h - bh) / 2) - 40
            K.rbox(bb, bx, by, bwid, bh, K.WHITE, K.BLACK, 3, 24)
            local title = result.match and (result.match == 1 and "You win the match!" or "The computer wins the match")
                or (result.w == 1 and "You win the deal" or "The computer wins the deal")
            K.drawText(bb, title, 42, bx, by + 24, bwid, 60, result.w == 1 and K.C.green or K.BLACK, true)
            K.drawText(bb, result.why, 26, bx, by + 104, bwid, 40, K.DARK)
            K.drawText(bb, string.format("+%d game point%s", result.g, result.g == 1 and "" or "s"), 32, bx, by + 160, bwid, 48, K.BLACK, true)
            K.drawText(bb, string.format("Points: you %d · computer %d", result.sc[1], result.sc[2]), 26, bx, by + 222, bwid, 40, K.DARK)
            K.drawText(bb, string.format("Game points: you %d · computer %d (to %d)", gp[1], gp[2], GOAL), 26, bx, by + 268, bwid, 40, K.BLACK, true)
            K.drawText(bb, result.match and "Tap for a new match" or "Tap for the next deal", 28, bx, by + 350, bwid, 50, K.C.blue, true)
        end
    end
    local function tap(tx, ty)
        if phase == "done" then
            if result and result.match then newMatch() else newDeal() end
            advance()
            return
        end
        if turn ~= 1 then return end
        local pos = handLayout(G.bw, G.bh)
        local hit, hd
        for i, p in ipairs(pos) do
            local d = math.abs(tx - (p.x + HW / 2))
            if ty >= p.y - 40 and (not hd or d < hd) then hit, hd = i, d end
        end
        if not hit then return end
        local c = hands[1][hit]
        local led = trick[1] and trick[1].c
        if not isLegal(hands[1], led, c) then
            msg = "Now the rules are strict: follow suit and beat the card if you can, else trump"
            return G.redraw()
        end
        if not led and hasPartner(hands[1], c) then
            local m = c.s == trump.s and 40 or 20
            K.choose(cname(c) .. ": you hold its marriage partner", { string.format("Announce the marriage (+%d) and play it", m), "Just play it" }, function(k)
                if turn == 1 and phase == "play" and hands[1][hit] == c then playCard(1, hit, k == 1) end
            end)
            return
        end
        playCard(1, hit, false)
    end
    newMatch()
    G = K.game{ keep = { app = "schnapsen",
            get = function()
                if closed_ui or turn ~= 1 or phase ~= "play" or #trick > 0 then return false end
                return { talon = talon, trump = trump, closed = closed, closedAt = closedAt, hands = hands, won = won, tricks = tricks,
                    marr = marr, leader = leader, gp = gp, dealer = dealer }
            end,
            set = function(t)
                if type(t.hands) ~= "table" or #t.hands ~= 2 or type(t.talon) ~= "table" or type(t.trump) ~= "table" or type(t.won) ~= "table" then return false end
                talon, trump, closed, closedAt, hands, won = t.talon, t.trump, t.closed, t.closedAt, t.hands, t.won
                tricks, marr, leader, gp, dealer = t.tricks or { 0, 0 }, t.marr or { 0, 0 }, tonumber(t.leader) or 1, t.gp or { 0, 0 }, tonumber(t.dealer) or 1
                -- the face-up trump card is also the talon's first entry
                if #talon > 0 then trump = talon[1] end
                trick, turn, phase, msg, result = {}, 1, "play", "Game resumed", nil
            end },
        title = "Schnapsen", color = K.rgb(0x7A, 0x2E, 0x3B), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed_ui = true end, rows = {
        { { text = "New match", callback = function() newMatch(); advance() end },
          { text = "Swap J", callback = function()
            if phase ~= "play" or turn ~= 1 or #trick > 0 then return K.info("Swap the trump jack when it's your lead.") end
            if closed or #talon <= 2 then return K.info("Too late: the talon is closed or nearly used up.") end
            for i, c in ipairs(hands[1]) do
                if c.s == trump.s and c.r == 11 then
                    hands[1][i] = trump; talon[1] = c; trump = c
                    msg = "You take " .. cname(hands[1][i]) .. " for the trump jack"
                    sortHand(); status(); return G.redraw()
                end
            end
            K.info("You need the jack of trumps (" .. SUITCH[trump.s] .. ") to swap.")
          end },
          { text = "Close", callback = function()
            if phase ~= "play" or turn ~= 1 or #trick > 0 then return K.info("Close the talon when it's your lead.") end
            if closed or #talon <= 2 then return K.info("The talon is already closed or nearly used up.") end
            K.choose("Close the talon? No more drawing, strict rules, and you must reach 66 or lose at least 2 game points.", { "Close it", "Keep playing" }, function(k)
                if k == 1 and phase == "play" and turn == 1 and not closed then
                    closed = 1
                    closedAt = { pts = score(2), tricks = tricks[2] }
                    msg = "You close the talon"
                    status(); G.redraw()
                end
            end)
          end },
          { text = "Won cards", callback = function()
            local function pile(p)
                local t = {}
                for _, c in ipairs(won[p]) do t[#t + 1] = cname(c) end
                return (#t > 0 and table.concat(t, " ") or "none") .. string.format("  =  %d (+%d marriages)", cardPts(p), marr[p])
            end
            K.viewer("Won cards", "You: " .. pile(1) .. "\n\nComputer: " .. pile(2) .. string.format("\n\nMatches won %d, lost %d", stats.won, stats.lost))
          end } } } }
    advance(); G.show()
end
