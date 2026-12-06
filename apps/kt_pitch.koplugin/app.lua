-- Pitch: bid for the right to name trumps, then go for High, Low, Jack and Game. Cutthroat, you against three
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("pitch")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local GOAL = 11
    local NAMES = { "You", "East", "North", "West" }
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local hands, dealer, turn, phase, bids, high, pitcher, trump, trick, played, tricks, scores, summary, msg, G
    local busy, closed = false, false
    local winner
    local function cname(c) return RN[c.r] .. K.SUITS[c.s] end
    scores = { 0, 0, 0, 0 }
    dealer = math.random(4)
    local function newHand()
        dealer = dealer % 4 + 1
        hands = R.deal()
        bids, high, pitcher, trump = {}, 0, nil, nil
        trick, played, tricks, summary, msg = {}, {}, {}, nil, nil
        phase = "bid"
        turn = dealer % 4 + 1
    end
    local function newGame()
        scores, winner = { 0, 0, 0, 0 }, nil
        newHand()
    end
    local function status()
        local s = string.format("You %d · East %d · North %d · West %d · to %d", scores[1], scores[2], scores[3], scores[4], GOAL)
        if phase == "bid" and turn == 1 then s = "Your bid · " .. s
        elseif phase == "play" and turn == 1 and #trick < 4 then s = (trump and "Your turn · " or "Pitch a card: its suit is trumps · ") .. s
        elseif phase == "over" then s = (winner == 1 and "You win the game! ★ " or (NAMES[winner] .. " wins the game · ")) .. s end
        G.set(s)
    end
    local step
    local function schedule(t) busy = true; UIManager:scheduleIn(t, step) end
    local function endHand()
        local sc = R.score(nil, tricks, trump)
        local got = { 0, 0, 0, 0 }
        for _, k in ipairs({ "high", "low", "jack", "game" }) do if sc[k] then got[sc[k]] = got[sc[k]] + 1 end end
        local made = got[pitcher] >= high
        for p = 1, 4 do
            if p == pitcher and not made then scores[p] = scores[p] - high else scores[p] = scores[p] + got[p] end
        end
        local function who(p) return p and NAMES[p] or "nobody" end
        summary = {
            string.format("High: %s (%s)", who(sc.high), sc.highCard and cname(sc.highCard) or "–"),
            string.format("Low: %s (%s)", who(sc.low), sc.lowCard and cname(sc.lowCard) or "–"),
            "Jack: " .. (sc.jack and who(sc.jack) or "not dealt"),
            "Game: " .. (sc.game and string.format("%s (%d)", who(sc.game), sc.gp[sc.game]) or "a tie, nobody"),
            string.format("%s bid %d: %s", NAMES[pitcher], high, made and ("made it, +" .. got[pitcher]) or ("set back, −" .. high)),
        }
        phase = "hand"
        -- the pitcher goes out first if they reach the goal
        if scores[pitcher] >= GOAL and made then winner = pitcher
        else
            local best
            for p = 1, 4 do if scores[p] >= GOAL and (not best or scores[p] > scores[best]) then best = p end end
            winner = best
        end
        if winner then
            phase = "over"
            stats.games = stats.games + 1
            if winner == 1 then stats.wins = stats.wins + 1 end
            st:saveSetting("stats", stats); st:flush()
        end
    end
    local function collect()
        local w = trick[R.winner(trick, trump)].who
        for _, t in ipairs(trick) do played[#played + 1] = t.card end
        tricks[#tricks + 1] = { cards = trick, winner = w }
        msg = NAMES[w] .. (w == 1 and " take" or " takes") .. " the trick"
        trick = {}
        turn = w
        if #hands[1] == 0 then endHand() end
    end
    local function playCard(p, c)
        for i, h in ipairs(hands[p]) do if h == c then table.remove(hands[p], i) break end end
        if not trump then trump = c.s; msg = NAMES[p] .. (p == 1 and " pitch " or " pitches ") .. cname(c) .. ": " .. K.SUITS[c.s] .. " are trumps" else msg = nil end
        trick[#trick + 1] = { card = c, who = p }
        turn = p % 4 + 1
    end
    local function placeBid(p, b)
        bids[p] = b
        if b > high then high, pitcher = b, p end
        msg = NAMES[p] .. (b == 0 and (p == 1 and " pass" or " passes") or ((p == 1 and " bid " or " bids ") .. b))
        if p == dealer then
            phase, turn = "play", pitcher
        else
            turn = p % 4 + 1
        end
    end
    step = function()
        busy = false
        if closed or phase == "hand" or phase == "over" then status(); return G.redraw(true) end
        if phase == "bid" then
            if turn == 1 then status(); return G.redraw() end
            placeBid(turn, R.bid(hands[turn], high, turn == dealer and high == 0))
            status(); G.redraw()
            return schedule(1.0)
        end
        if #trick == 4 then
            collect(); status(); G.redraw(phase ~= "play")
            if phase == "play" and turn ~= 1 then schedule(1.0) end
            return
        end
        if turn == 1 then status(); return G.redraw() end
        playCard(turn, R.choose(hands[turn], trick, trump, played, turn, pitcher))
        status(); G.redraw()
        schedule(#trick == 4 and 1.6 or 1.0)
    end
    local function kick() if not busy then schedule(0.8) end end

    -- layout
    local function geom(w, h)
        local cw = 150
        local ch = math.floor(cw * 1.4)
        return cw, ch, h - ch - 24
    end
    local function handPos(w, cw)
        local n = #hands[1]
        local stepx = n > 1 and math.min(cw + 10, math.floor((w - 30 - cw) / (n - 1))) or 0
        return math.floor((w - (cw + (n - 1) * stepx)) / 2), stepx
    end
    local function bidBoxes(w)
        local t = {}
        local bw, gap = 180, 24
        local x0 = math.floor((w - (4 * bw + 3 * gap)) / 2)
        for k = 0, 3 do t[#t + 1] = { x = x0 + k * (bw + gap), y = 560, w = bw, h = 110, b = k == 0 and 0 or k + 1 } end
        return t
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x5A, 0x4A))
        local cw, ch, handY = geom(w, h)
        -- trumps and the contract, top left
        if trump then
            K.drawTextL(bb, "Trumps", 24, x + 16, y + 14, K.C.lyellow, true)
            K.drawText(bb, K.SUITS[trump], 80, x + 16, y + 44, 110, 100, (trump == 2 or trump == 3) and K.C.red or K.WHITE, true)
        end
        if pitcher then K.drawTextL(bb, NAMES[pitcher] .. " bid " .. high, 22, x + 16, y + 150, K.rgb(0xC8, 0xE0, 0xD0)) end
        K.drawTextL(bb, NAMES[dealer] .. (dealer == 1 and " deal" or " deals"), 20, x + 16, y + 182, K.rgb(0xC8, 0xE0, 0xD0))
        local boxes = { nil, { x + w - 220, y + 300 }, { x + math.floor(w / 2) - 100, y + 14 }, { x + 20, y + 300 } }
        for p = 2, 4 do
            local bx, by = boxes[p][1], boxes[p][2]
            local active = turn == p and (phase == "bid" or (phase == "play" and #trick < 4))
            K.rbox(bb, bx, by, 200, 130, active and K.C.lyellow or K.rgb(0xE8, 0xF0, 0xE8), active and K.C.orange or K.BLACK, active and 5 or 2, 14)
            K.drawText(bb, NAMES[p] .. "  " .. scores[p], 28, bx, by + 8, 200, 40, K.BLACK, true)
            K.drawText(bb, #hands[p] .. " cards", 22, bx, by + 52, 200, 30, K.DARK)
            local b = bids[p]
            if b then K.drawText(bb, b == 0 and "passed" or ("bid " .. b), 22, bx, by + 88, 200, 30, p == pitcher and K.C.blue or K.DARK, p == pitcher) end
        end
        -- the trick
        local cx, cy = x + math.floor(w / 2), y + 470
        local POS = { { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }
        for _, t in ipairs(trick) do
            local d = POS[t.who]
            local px = cx - math.floor(cw / 2) + d[1] * math.floor(cw * 1.05)
            local py = cy - math.floor(ch / 2) + d[2] * math.floor(ch * 0.55)
            K.card(bb, px, py, cw, ch, t.card.r, t.card.s, true)
        end
        if msg then K.drawText(bb, msg, 26, x, y + handY - 60, w, 40, K.C.lyellow, true) end
        if phase == "bid" and turn == 1 then
            K.drawText(bb, high > 0 and ("High bid " .. high .. " — beat it or pass") or "Your bid", 30, x, y + 500, w, 44, K.WHITE, true)
            for _, b in ipairs(bidBoxes(w)) do
                local ok = (b.b == 0 and not (dealer == 1 and high == 0)) or (b.b > high)
                K.rbox(bb, x + b.x, y + b.y, b.w, b.h, ok and K.WHITE or K.rgb(0x6A, 0x8A, 0x7A), K.BLACK, 3, 18)
                K.drawText(bb, b.b == 0 and "Pass" or tostring(b.b), 40, x + b.x, y + b.y, b.w, b.h, ok and K.BLACK or K.rgb(0x40, 0x50, 0x48), true)
            end
        end
        -- your hand
        local legal = {}
        if phase == "play" and turn == 1 and #trick < 4 then for _, c in ipairs(R.legal(hands[1], trick, trump)) do legal[c] = true end end
        local hx, stepx = handPos(w, cw)
        for i, c in ipairs(hands[1]) do
            K.card(bb, x + hx + (i - 1) * stepx, y + handY - (legal[c] and 36 or 0), cw, ch, c.r, c.s, true)
        end
        if bids[1] then K.drawTextL(bb, bids[1] == 0 and "You passed" or ("You bid " .. bids[1]), 22, x + w - 200, y + 150, K.C.lyellow) end
        if phase == "hand" or phase == "over" then
            local bx, bw = x + 60, w - 120
            local by = y + 230
            local bh = 120 + #summary * 46 + 70
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            local title = phase == "over" and (winner == 1 and "You win the game! ★" or (NAMES[winner] .. " wins the game")) or "Hand over"
            K.drawText(bb, title, 36, bx, by + 20, bw, 56, (phase == "over" and winner == 1) and K.C.green or K.BLACK, true)
            for k, l in ipairs(summary) do K.drawText(bb, l, 26, bx + 20, by + 100 + (k - 1) * 46, bw - 40, 44, K.DARK) end
            K.drawText(bb, phase == "over" and "New game for another" or "Tap Next hand", 24, bx, by + bh - 60, bw, 40, K.C.blue)
        end
    end
    local function tap(tx, ty)
        if busy then return end
        if phase == "bid" and turn == 1 then
            for _, b in ipairs(bidBoxes(G.bw)) do
                if tx >= b.x and tx < b.x + b.w and ty >= b.y and ty < b.y + b.h then
                    if b.b == 0 and dealer == 1 and high == 0 then return G.set("Everyone passed: the dealer must bid 2") end
                    if b.b ~= 0 and b.b <= high then return G.set("Bid higher than " .. high .. ", or pass") end
                    placeBid(1, b.b)
                    status(); G.redraw()
                    return schedule(1.0)
                end
            end
            return
        end
        if phase ~= "play" or turn ~= 1 or #trick >= 4 then return end
        local cw, ch, handY = geom(G.bw, G.bh)
        if ty < handY - 50 then return end
        local hx, stepx = handPos(G.bw, cw)
        local legal = {}
        for _, c in ipairs(R.legal(hands[1], trick, trump)) do legal[c] = true end
        for i = #hands[1], 1, -1 do
            local c = hands[1][i]
            local cx = hx + (i - 1) * stepx
            local top = handY - (legal[c] and 36 or 0)
            if tx >= cx and tx < cx + cw and ty >= top and ty < top + ch + 40 then
                if not legal[c] then return G.set("Follow suit or play a trump") end
                playCard(1, c)
                status(); G.redraw()
                schedule(#trick == 4 and 1.6 or 1.0)
                return
            end
        end
    end
    newGame()
    G = K.game{ title = "Pitch", color = K.rgb(0x2A, 0x5A, 0x4A), paint = paint, tap = tap,
        on_close = function() closed = true; UIManager:unschedule(step); on_close() end, rows = {
        { { text = "Next hand", callback = function()
              if phase ~= "hand" then return end
              newHand(); status(); G.redraw(true); kick()
          end },
          { text = "New game", callback = function()
              UIManager:unschedule(step); busy = false
              newGame(); status(); G.redraw(true); kick()
          end },
          { text = "Stats", callback = function() K.info(string.format("Games %d · won %d", stats.games, stats.wins)) end } } } }
    status(); G.show(); kick()
end
