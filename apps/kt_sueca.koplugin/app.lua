-- Sueca: the Portuguese partnership card game. You and North against West and East; trumps, 120 points a deal
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("sueca")
    local stats = st:readSetting("stats", { matches = 0, won = 0 })
    -- players: 1 you (south), 2 east, 3 north (your partner), 4 west; play goes 1 → 2 → 3 → 4
    local NAMES = { "You", "East", "North", "West" }
    local hands, trumpCard, trump, dealer, lead, turn, trick, played, pts, games, over, matchOver, msg, G
    local busy = false
    games = { 0, 0 }
    dealer = 4
    local function team(p) return (p - 1) % 2 + 1 end
    local function newDeal()
        dealer = dealer % 4 + 1
        hands, trumpCard = R.deal(dealer)
        trump = trumpCard.s
        lead = dealer % 4 + 1
        turn = lead
        trick, played, pts, over, msg = {}, {}, { 0, 0 }, false, nil
    end
    local function newMatch()
        games, matchOver = { 0, 0 }, false
        stats.matches = stats.matches + 1
        st:saveSetting("stats", stats); st:flush()
        newDeal()
    end
    local function status(m)
        if m then return G.set(m) end
        local s = string.format("Points: us %d · them %d · games %d–%d (first to 4)", pts[1], pts[2], games[1], games[2])
        if matchOver then s = matchOver
        elseif over then s = over
        elseif turn == 1 and #trick < 4 then s = (#trick == 0 and "Your lead · " or "Your turn · ") .. s end
        G.set(s)
    end
    local step
    local function endDeal()
        local a, b = pts[1], pts[2]
        local win = a > 60 and 1 or (b > 60 and 2 or nil)
        local gp = 0
        if win then
            local p = pts[win]
            gp = p == 120 and 4 or (p >= 91 and 2 or 1)
            games[win] = games[win] + gp
        end
        over = win and string.format("%s the deal %d–%d (+%d game%s)", win == 1 and "You win" or "They win", a, b, gp, gp == 1 and "" or "s") or "60–60: a draw, nobody scores"
        if games[1] >= 4 or games[2] >= 4 then
            if games[1] >= 4 then stats.won = stats.won + 1 end
            st:saveSetting("stats", stats); st:flush()
            matchOver = (games[1] >= 4 and "You and North win the match! ★ " or "West and East win the match · ") .. games[1] .. "–" .. games[2]
        end
    end
    local function collect()
        local w = trick[R.winner(trick, trump)].who
        local p = 0
        for _, t in ipairs(trick) do p = p + R.points(t.card); played[#played + 1] = t.card end
        pts[team(w)] = pts[team(w)] + p
        msg = NAMES[w] .. (w == 1 and " take" or " takes") .. " the trick" .. (p > 0 and (" · " .. p .. " points") or "")
        trick = {}
        lead, turn = w, w
        if #hands[1] == 0 then endDeal() end
    end
    local function playCard(p, c)
        for i, h in ipairs(hands[p]) do if h == c then table.remove(hands[p], i) break end end
        trick[#trick + 1] = { card = c, who = p }
        msg = nil
        turn = p % 4 + 1
    end
    local function schedule(t) busy = true; UIManager:scheduleIn(t, step) end
    step = function()
        busy = false
        if over then status(); return G.redraw(true) end
        if #trick == 4 then
            collect(); status(); G.redraw(over and true)
            if not over and turn ~= 1 then schedule(1.0) end
            return
        end
        if turn == 1 then status(); return G.redraw() end
        playCard(turn, R.choose(hands[turn], trick, trump, turn, played))
        status(); G.redraw()
        -- a full trick stays on the table a moment
        schedule(#trick == 4 and 1.6 or 1.0)
    end
    local function kick() if not busy and not over then schedule(1.0) end end

    -- layout
    local function geom(w, h)
        local cw = math.min(140, math.floor((w - 40) / 6.2))
        local ch = math.floor(cw * 1.4)
        return cw, ch, h - ch - 24
    end
    local function handPos(w, cw)
        local n = #hands[1]
        local step = n > 1 and math.min(cw + 6, math.floor((w - 30 - cw) / (n - 1))) or 0
        return math.floor((w - (cw + (n - 1) * step)) / 2), step
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x2A, 0x5A, 0x3A))
        local cw, ch, handY = geom(w, h)
        -- trump, top left
        K.drawTextL(bb, "Trump", 24, x + 16, y + 14, K.C.lyellow, true)
        K.card(bb, x + 16, y + 50, math.floor(cw * 0.8), math.floor(ch * 0.8), trumpCard.r, trumpCard.s, true)
        K.drawTextL(bb, NAMES[dealer] .. (dealer == 1 and " deal" or " deals"), 20, x + 16, y + 60 + math.floor(ch * 0.8), K.rgb(0xC8, 0xE0, 0xD0))
        local boxes = { nil, { x + w - 220, y + 330 }, { x + math.floor(w / 2) - 100, y + 14 }, { x + 20, y + 330 } }
        for p = 2, 4 do
            local bx, by = boxes[p][1], boxes[p][2]
            local active = turn == p and not over and #trick < 4
            K.rbox(bb, bx, by, 200, 110, active and K.C.lyellow or K.rgb(0xE8, 0xF0, 0xE8), active and K.C.orange or K.BLACK, active and 5 or 2, 14)
            K.drawText(bb, NAMES[p], 28, bx, by + 10, 200, 40, K.BLACK, true)
            K.drawText(bb, (p == 3 and "partner · " or "") .. #hands[p] .. " cards", 22, bx, by + 58, 200, 34, p == 3 and K.C.blue or K.DARK)
        end
        -- the trick: each card in front of its player
        local cx, cy = x + math.floor(w / 2), y + 470
        local POS = { { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }
        for _, t in ipairs(trick) do
            local d = POS[t.who]
            local px = cx - math.floor(cw / 2) + d[1] * math.floor(cw * 1.05)
            local py = cy - math.floor(ch / 2) + d[2] * math.floor(ch * 0.62)
            K.card(bb, px, py, cw, ch, t.card.r, t.card.s, true)
        end
        if msg then K.drawText(bb, msg, 26, x, y + 760, w, 40, K.C.lyellow, true) end
        -- your hand; when it's your turn the cards you may play stand up
        local legal = {}
        if turn == 1 and not over and #trick < 4 then for _, c in ipairs(R.legal(hands[1], trick)) do legal[c] = true end end
        local hx, step = handPos(w, cw)
        for i, c in ipairs(hands[1]) do
            K.card(bb, x + hx + (i - 1) * step, y + handY - (legal[c] and 36 or 0), cw, ch, c.r, c.s, true)
        end
        if over then
            local bx, bw, bh = x + 60, w - 120, 240
            local by = y + 360
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            local good = matchOver and games[1] >= 4 or (not matchOver and pts[1] > 60)
            K.drawText(bb, matchOver and (games[1] >= 4 and "You win the match! ★" or "They win the match") or (pts[1] > 60 and "You win the deal" or (pts[2] > 60 and "They win the deal" or "A draw")), 34, bx, by + 24, bw, 56, good and K.C.green or K.C.red, true)
            K.drawText(bb, string.format("Points %d–%d · games %d–%d", pts[1], pts[2], games[1], games[2]), 26, bx, by + 100, bw, 40, K.DARK)
            K.drawText(bb, matchOver and "New for another match" or "Tap Next deal", 24, bx, by + 160, bw, 40, K.C.blue)
        end
    end
    local function tap(tx, ty)
        if over or turn ~= 1 or #trick >= 4 or busy then return end
        local cw, ch, handY = geom(G.bw, G.bh)
        if ty < handY - 50 then return end
        local hx, step = handPos(G.bw, cw)
        local legal = {}
        for _, c in ipairs(R.legal(hands[1], trick)) do legal[c] = true end
        for i = #hands[1], 1, -1 do
            local c = hands[1][i]
            local cx = hx + (i - 1) * step
            local top = handY - (legal[c] and 36 or 0)
            if tx >= cx and tx < cx + cw and ty >= top and ty < top + ch + 40 then
                if not legal[c] then return status("You must follow suit") end
                playCard(1, c)
                status(); G.redraw()
                schedule(#trick == 4 and 1.6 or 1.0)
                return
            end
        end
    end
    newMatch()
    G = K.game{ title = "Sueca", color = K.rgb(0x2A, 0x5A, 0x3A), paint = paint, tap = tap, on_close = function() UIManager:unschedule(step); on_close() end, rows = {
        { { text = "Next deal", callback = function()
              if not over or matchOver then return end
              newDeal(); status(); G.redraw(true); kick()
          end },
          { text = "New match", callback = function()
              UIManager:unschedule(step); busy = false
              newMatch(); status(); G.redraw(true); kick()
          end },
          { text = "Stats", callback = function() K.info(string.format("Matches %d · won %d", stats.matches, stats.won)) end } } } }
    status(); G.show(); kick()
end
