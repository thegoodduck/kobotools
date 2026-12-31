-- Spades: Partnership trick-taking card game: you and North against West and East, first team to 500
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("spades")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- damaged counts read as 0; readable ones are kept
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "games", "wins" } do if type(stats[k]) ~= "number" or stats[k] < 0 or stats[k] % 1 ~= 0 then stats[k] = 0 end end
    local GOAL, FLOOR = 500, -200
    -- players clockwise: 1 You (south), 2 West, 3 North (your partner), 4 East. Suits: 1 ♠ 2 ♥ 3 ♦ 4 ♣
    local NAMES = { "You", "West", "North", "East" }
    local hands, trick, turn, phase, bids, taken, scores, bags, dealer, broken, msg, last, G
    local closed = false
    local function team(p) return (p == 1 or p == 3) and 1 or 2 end
    local function partner(p) return (p + 1) % 4 + 1 end
    local function val(c) return c.r == 1 and 14 or c.r end
    local SORT = { [1] = 1, [2] = 2, [4] = 3, [3] = 4 } -- ♠ ♥ ♣ ♦: colours alternate in the hand
    local function sortHand(h)
        table.sort(h, function(a, b) if a.s ~= b.s then return SORT[a.s] < SORT[b.s] end return val(a) < val(b) end)
    end
    local function deal()
        local d = {}
        for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
        K.shuffle(d)
        hands = { {}, {}, {}, {} }
        for i, c in ipairs(d) do table.insert(hands[(i - 1) % 4 + 1], c) end
        sortHand(hands[1])
        trick, broken = {}, false
        bids, taken = {}, { 0, 0, 0, 0 }
        dealer = (dealer or 0) % 4 + 1
        turn = dealer % 4 + 1
        phase = "bid"
    end

    -- ---------------------------------------------------------------- rules
    local function legal(p, c)
        local h = hands[p]
        if #trick == 0 then
            if c.s == 1 and not broken then
                for _, x in ipairs(h) do if x.s ~= 1 then return false end end
            end
            return true
        end
        local suit = trick[1].c.s
        if c.s == suit then return true end
        for _, x in ipairs(h) do if x.s == suit then return false end end
        return true
    end
    local function beats(c, w, led)
        if c.s == w.s then return val(c) > val(w) end
        return c.s == 1 and w.s ~= 1 or false
    end
    local function winnerOf(tr)
        local win = tr[1]
        for i = 2, #tr do if beats(tr[i].c, win.c, tr[1].c.s) then win = tr[i] end end
        return win
    end
    -- tricks the team still needs for its contract (a nil bidder's tricks don't count towards it)
    local function need(t)
        local bid, got = 0, 0
        for p = 1, 4 do
            if team(p) == t and bids[p] and bids[p] > 0 then bid = bid + bids[p]; got = got + taken[p] end
        end
        return bid - got
    end

    -- ---------------------------------------------------------------- computer players
    local function estimate(h)
        local n = { 0, 0, 0, 0 }
        for _, c in ipairs(h) do n[c.s] = n[c.s] + 1 end
        local est = 0
        for _, c in ipairs(h) do
            local v = val(c)
            if c.s == 1 then
                if v >= 13 then est = est + 1
                elseif v == 12 and n[1] >= 3 then est = est + 0.8
                elseif v == 11 and n[1] >= 4 then est = est + 0.5 end
            else
                if v == 14 then est = est + (n[c.s] <= 5 and 1 or 0.7)
                elseif v == 13 and n[c.s] >= 2 and n[c.s] <= 5 then est = est + 0.8
                elseif v == 12 and n[c.s] >= 3 and n[c.s] <= 4 then est = est + 0.3 end
            end
        end
        if n[1] > 3 then est = est + (n[1] - 3) * 0.7 end
        if n[1] >= 2 then
            for s = 2, 4 do
                if n[s] == 0 then est = est + 0.6 elseif n[s] == 1 then est = est + 0.3 end
            end
        end
        return est
    end
    local function cpuBid(p)
        local h = hands[p]
        local est = estimate(h)
        local high = false
        for _, c in ipairs(h) do if val(c) >= 13 or (c.s == 1 and val(c) >= 10) then high = true end end
        if est < 0.9 and not high and bids[partner(p)] ~= 0 then return 0 end
        return math.max(1, math.min(13, math.floor(est + 0.35)))
    end
    local function cpuPick(p)
        local h = hands[p]
        local opts = {}
        for i, c in ipairs(h) do if legal(p, c) then opts[#opts + 1] = i end end
        local function lowest(list, nonspade_first)
            local best
            for _, i in ipairs(list) do
                local c = h[i]
                if not best then best = i
                else
                    local b = h[best]
                    local ka = (nonspade_first and c.s == 1) and 100 or 0
                    local kb = (nonspade_first and b.s == 1) and 100 or 0
                    if val(c) + ka < val(b) + kb then best = i end
                end
            end
            return best
        end
        local function highest(list)
            local best
            for _, i in ipairs(list) do if not best or val(h[i]) > val(h[best]) or (h[i].s == 1 and h[best].s ~= 1) then best = i end end
            return best
        end
        local nil_me = bids[p] == 0
        local nil_partner = bids[partner(p)] == 0
        local want = need(team(p)) > 0
        if #trick == 0 then
            if nil_me then return lowest(opts, true) end
            if want then
                -- a top card of a side suit, else the lowest of the longest side suit
                for _, i in ipairs(opts) do if h[i].s ~= 1 and val(h[i]) == 14 then return i end end
                local n = { 0, 0, 0, 0 }
                for _, i in ipairs(opts) do n[h[i].s] = n[h[i].s] + 1 end
                local ls
                for s = 2, 4 do if n[s] > 0 and (not ls or n[s] > n[ls]) then ls = s end end
                if ls then
                    local sub = {}
                    for _, i in ipairs(opts) do if h[i].s == ls then sub[#sub + 1] = i end end
                    return lowest(sub)
                end
                return highest(opts)
            end
            return lowest(opts, true)
        end
        local led = trick[1].c.s
        local win = winnerOf(trick)
        local wins, loses = {}, {}
        for _, i in ipairs(opts) do
            if beats(h[i], win.c, led) then wins[#wins + 1] = i else loses[#loses + 1] = i end
        end
        local last_seat = #trick == 3
        if nil_me then
            -- the highest card that still loses; if every card wins, the lowest
            if #loses > 0 then return highest(loses) end
            return lowest(wins)
        end
        if nil_partner and win.p == partner(p) and #wins > 0 then return lowest(wins) end -- cover partner's nil
        if win.p == partner(p) and (last_seat or val(win.c) >= 12 or win.c.s == 1 and led ~= 1) then
            return #loses > 0 and lowest(loses, true) or lowest(wins)
        end
        if want and #wins > 0 then
            if last_seat or h[wins[1]].s ~= led then return lowest(wins) end
            return highest(wins)
        end
        if #loses > 0 then return lowest(loses, true) end
        return lowest(wins)
    end

    -- ---------------------------------------------------------------- flow
    local advance
    local function status()
        G.set(string.format("Us %d (bags %d)  ·  Them %d (bags %d)  ·  to %d", scores[1], bags[1], scores[2], bags[2], GOAL))
    end
    local function scoreHand()
        last = { lines = {} }
        local over
        for t = 1, 2 do
            local delta, bagsnow = 0, 0
            local bid, got = 0, 0
            local who = t == 1 and "Us" or "Them"
            for p = 1, 4 do
                if team(p) == t then
                    if bids[p] == 0 then
                        if taken[p] == 0 then delta = delta + 100; last.lines[#last.lines + 1] = NAMES[p] .. " made nil: +100"
                        else delta = delta - 100; bagsnow = bagsnow + taken[p]; last.lines[#last.lines + 1] = NAMES[p] .. " lost nil: -100" end
                    else bid = bid + bids[p]; got = got + taken[p] end
                end
            end
            if bid > 0 then
                if got >= bid then
                    delta = delta + 10 * bid + (got - bid); bagsnow = bagsnow + (got - bid)
                    last.lines[#last.lines + 1] = string.format("%s bid %d, took %d: +%d", who, bid, got, 10 * bid + got - bid)
                else
                    delta = delta - 10 * bid
                    last.lines[#last.lines + 1] = string.format("%s bid %d, took only %d: -%d", who, bid, got, 10 * bid)
                end
            end
            bags[t] = bags[t] + bagsnow
            if bags[t] >= 10 then
                bags[t] = bags[t] - 10; delta = delta - 100
                last.lines[#last.lines + 1] = who .. ": 10 bags, -100"
            end
            scores[t] = scores[t] + delta
        end
        if scores[1] >= GOAL or scores[2] >= GOAL or scores[1] <= FLOOR or scores[2] <= FLOOR then
            if scores[1] ~= scores[2] then over = (scores[1] > scores[2]) and 1 or 2 end
        end
        if over then
            stats.games = stats.games + 1; if over == 1 then stats.wins = stats.wins + 1 end
            st:saveSetting("stats", stats); st:flush()
            last.title = over == 1 and "You and North win!" or "West and East win."
            last.over = true
        else
            last.title = "Hand over"
        end
        last.lines[#last.lines + 1] = string.format("Score: us %d, them %d", scores[1], scores[2])
        phase = "done"
    end
    local function play(p, i)
        local c = table.remove(hands[p], i)
        trick[#trick + 1] = { p = p, c = c }
        if c.s == 1 then broken = true end
        turn = p % 4 + 1
        if #trick == 4 then
            local win = winnerOf(trick)
            taken[win.p] = taken[win.p] + 1
            msg = (win.p == 1 and "You take" or (NAMES[win.p] .. " takes")) .. " the trick"
            status(); G.redraw()
            UIManager:scheduleIn(1.5, function()
                if closed then return end
                trick = {}
                turn = win.p
                msg = nil
                if #hands[1] == 0 then scoreHand() end
                advance()
            end)
            return
        end
        advance()
    end
    local function bidDone(p, b)
        bids[p] = b
        turn = p % 4 + 1
        if bids[turn] then -- everyone has bid: the player left of the dealer leads
            phase = "play"
            turn = dealer % 4 + 1
            msg = string.format("Bids: us %d, them %d", (bids[1] or 0) + (bids[3] or 0), (bids[2] or 0) + (bids[4] or 0))
        end
        advance()
    end
    advance = function()
        status(); G.redraw()
        if closed or turn == 1 or phase == "done" then return end
        if phase == "bid" then
            UIManager:scheduleIn(1, function()
                if closed or phase ~= "bid" or turn == 1 or bids[turn] then return end
                bidDone(turn, cpuBid(turn))
            end)
        elseif #trick < 4 then
            UIManager:scheduleIn(1, function()
                if closed or phase ~= "play" or turn == 1 or #trick >= 4 then return end
                play(turn, cpuPick(turn))
            end)
        end
    end

    -- ---------------------------------------------------------------- drawing
    -- hand: one row up to 7 cards, else two overlapping rows (as in Hearts)
    local function handLayout(w, h)
        local n = #hands[1]
        local per = n > 7 and math.ceil(n / 2) or math.max(n, 1)
        local cw = math.min(150, math.floor((w - 8) / per) - 4)
        local ch = math.floor(cw * 1.4)
        local rows = n > 7 and 2 or 1
        local rowoff = math.floor(ch * 0.55)
        local top = h - 10 - ch - (rows - 1) * rowoff
        local pos = {}
        for i = 1, n do
            local r = (i <= per) and 0 or 1
            local k = (r == 0) and (i - 1) or (i - 1 - per)
            local inrow = (r == 0) and math.min(per, n) or (n - per)
            local step = inrow > 1 and math.min(cw + 6, math.floor((w - cw) / (inrow - 1))) or cw
            local x0 = math.floor((w - (step * (inrow - 1) + cw)) / 2)
            pos[i] = { x = x0 + k * step, y = top + r * rowoff }
        end
        return cw, ch, pos, top
    end
    -- the bid pad: Nil, 1 .. 13 in two rows of seven
    local function bidPad(w, htop)
        local cols, tw, th, gap = 7, math.floor((w - 60 - 6 * 12) / 7), 96, 12
        local bx, bw = 20, w - 40
        local bh = 150 + 2 * th + gap + 64
        local by = math.max(60, math.floor((htop - 60 - bh) / 2))
        local tiles = {}
        for k = 0, 13 do
            local col, row = k % cols, math.floor(k / cols)
            tiles[#tiles + 1] = { b = k, x = bx + 10 + col * (tw + gap), y = by + 150 + row * (th + gap), w = tw, h = th }
        end
        return { x = bx, y = by, w = bw, h = bh, tiles = tiles }
    end
    local function seatLabel(p)
        local b = bids[p]
        if b == nil then return NAMES[p] end
        return string.format("%s  %s · %d", NAMES[p], b == 0 and "nil" or ("bid " .. b), taken[p])
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw = 150
        local ch = math.floor(cw * 1.4)
        local hcw, hch, hpos, htop = handLayout(w, h)
        local pos = { { w / 2 - cw / 2, h / 2 + 10 }, { w / 2 - cw * 1.7, h / 2 - ch / 2 - 60 }, { w / 2 - cw / 2, h / 2 - ch - 120 }, { w / 2 + cw * 0.7, h / 2 - ch / 2 - 60 } }
        for _, t in ipairs(trick) do
            local ty = pos[t.p][2] - 80
            if t.p == 1 then ty = math.min(ty, htop - 130 - ch) end
            K.card(bb, x + pos[t.p][1], y + ty, cw, ch, t.c.r, t.c.s, true)
        end
        local function label(p, lx, ly, lw)
            local on = turn == p and phase ~= "done"
            if on then K.rbox(bb, lx, ly, lw, 44, K.C.lyellow, false, nil, 22) end
            K.drawText(bb, seatLabel(p), 26, lx, ly, lw, 44, on and K.BLACK or K.WHITE, true)
        end
        label(3, x + math.floor(w / 2) - 180, y + 6, 360)
        label(2, x + 6, y + math.floor(h / 2) - 310, 300)
        label(4, x + w - 306, y + math.floor(h / 2) - 310, 300)
        -- your seat: bid and tricks, left of the message line
        local mine = bids[1] and ((bids[1] == 0 and "nil" or ("bid " .. bids[1])) .. " · took " .. taken[1]) or ""
        local text = msg
        if not text then
            if phase == "bid" and turn == 1 then text = "Your bid"
            elseif phase == "play" and turn == 1 and #trick < 4 then text = "Your turn — tap a raised card"
            else text = "" end
        end
        K.drawText(bb, text, 28, x, y + htop - 85, w, 40, K.C.lyellow, true)
        if mine ~= "" then K.drawText(bb, mine, 24, x + 10, y + htop - 130, 300, 36, K.WHITE, false) end
        for i, c in ipairs(hands[1]) do
            local up = phase == "play" and turn == 1 and #trick < 4 and legal(1, c)
            K.card(bb, x + hpos[i].x, y + hpos[i].y - (up and 30 or 0), hcw, hch, c.r, c.s, true)
        end
        if phase == "bid" and turn == 1 then
            local pad = bidPad(w, htop)
            K.rbox(bb, x + pad.x, y + pad.y, pad.w, pad.h, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, "How many tricks will you take?", 32, x + pad.x, y + pad.y + 14, pad.w, 50, K.BLACK, true)
            local pb = bids[3]
            local hint = (pb == nil and "North bids after you" or ("North bid " .. (pb == 0 and "nil" or pb)))
                .. "   ·   your hand looks like about " .. math.max(1, math.floor(estimate(hands[1]) + 0.35))
            K.drawText(bb, hint, 24, x + pad.x, y + pad.y + 70, pad.w, 40, K.DARK)
            for _, t in ipairs(pad.tiles) do
                K.rbox(bb, x + t.x, y + t.y, t.w, t.h, t.b == 0 and K.C.lpurple or K.C.lgreen, K.BLACK, 2, 16)
                K.drawText(bb, t.b == 0 and "Nil" or tostring(t.b), 36, x + t.x, y + t.y, t.w, t.h, K.BLACK, true)
            end
            K.drawText(bb, "Nil: take no tricks at all for +100 (or -100)", 22, x + pad.x, y + pad.y + pad.h - 36, pad.w, 30, K.DARK)
        end
        if phase == "done" and last then
            local bw, lh = w - 120, 46
            local bh = 130 + #last.lines * lh + 60
            local bx, by = x + 60, y + math.max(40, math.floor((htop - bh) / 2))
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, last.title, 40, bx, by + 20, bw, 60, last.over and K.C.red or K.BLACK, true)
            for k, l in ipairs(last.lines) do K.drawText(bb, l, 28, bx, by + 100 + (k - 1) * lh, bw, lh, K.DARK) end
            K.drawText(bb, last.over and "Tap for a new game" or "Tap to deal the next hand", 26, bx, by + bh - 60, bw, 44, K.C.blue, true)
        end
    end
    local newGame
    local function tap(tx, ty)
        if phase == "done" then
            if last and last.over then newGame() else deal(); msg = nil; advance() end
            return
        end
        local _, _, hpos, htop = handLayout(G.bw, G.bh)
        if phase == "bid" then
            if turn ~= 1 then return end
            for _, t in ipairs(bidPad(G.bw, htop).tiles) do
                if tx >= t.x and tx < t.x + t.w and ty >= t.y and ty < t.y + t.h then
                    msg = nil
                    bidDone(1, t.b)
                    return
                end
            end
            return
        end
        if turn ~= 1 or #trick >= 4 then return end
        local hcw, hch = handLayout(G.bw, G.bh)
        local hit
        for i = #hands[1], 1, -1 do
            local p = hpos[i]
            if tx >= p.x and tx < p.x + hcw and ty >= p.y - 30 and ty < p.y + hch then hit = i; break end
        end
        if not hit then return end
        if legal(1, hands[1][hit]) then
            msg = nil; play(1, hit)
        else
            local c = hands[1][hit]
            msg = (#trick == 0 and c.s == 1) and "Spades aren't broken yet" or "Follow the suit that was led"
            G.redraw()
        end
    end
    newGame = function()
        scores, bags, dealer, last = { 0, 0 }, { 0, 0 }, math.random(4) - 1, nil
        deal(); msg = nil; advance()
    end
    scores, bags, dealer = { 0, 0 }, { 0, 0 }, math.random(4) - 1
    deal()
    G = K.game{ keep = { app = "spades",
            get = function()
                if closed or turn ~= 1 or #trick >= 4 or phase == "done" then return false end
                return { hands = hands, trick = trick, turn = turn, phase = phase, bids = bids, taken = taken,
                    scores = scores, bags = bags, dealer = dealer, broken = broken }
            end,
            set = function(t)
                if type(t.hands) ~= "table" or #t.hands ~= 4 or type(t.scores) ~= "table" or type(t.taken) ~= "table" then return false end
                if t.phase ~= "bid" and t.phase ~= "play" then return false end
                -- a damaged saved hand is checked whole (cards, seats, bids, counts) so ktkit deals a new
                -- game instead of the board failing to paint
                local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
                local seen, ncards = {}, 0
                local function okc(c)
                    if type(c) ~= "table" or not okn(c.r, 1, 13) or not okn(c.s, 1, 4) or seen[c.s * 16 + c.r] then return false end
                    seen[c.s * 16 + c.r] = true; ncards = ncards + 1
                    return true
                end
                for i = 1, 4 do
                    local h = t.hands[i]
                    if type(h) ~= "table" or #h > 13 then return false end
                    for _, c in ipairs(h) do if not okc(c) then return false end end
                end
                if #t.hands[1] == 0 then return false end -- it's your turn: you hold a card
                if t.trick ~= nil then
                    if type(t.trick) ~= "table" or #t.trick > 3 or (t.phase == "bid" and #t.trick > 0) then return false end
                    for _, e in ipairs(t.trick) do if type(e) ~= "table" or not okn(e.p, 1, 4) or not okc(e.c) then return false end end
                end
                local won = 0
                for i = 1, 4 do if not okn(t.taken[i], 0, 13) then return false end won = won + t.taken[i] end
                if ncards + 4 * won ~= 52 then return false end -- every card is in a hand, on the table or in a trick taken
                if t.bids ~= nil and type(t.bids) ~= "table" then return false end
                local tb = t.bids or {}
                for i = 1, 4 do
                    if tb[i] ~= nil and not okn(tb[i], 0, 13) then return false end
                    if t.phase == "play" and tb[i] == nil then return false end -- everyone has bid before play
                end
                if t.phase == "bid" and tb[1] ~= nil then return false end -- your bid is still to come
                if not okn(t.scores[1], -9999, 9999) or not okn(t.scores[2], -9999, 9999) then return false end
                if t.bags ~= nil and (type(t.bags) ~= "table" or not okn(t.bags[1], 0, 999) or not okn(t.bags[2], 0, 999)) then return false end
                if t.dealer ~= nil and not okn(t.dealer, 1, 4) then return false end
                hands, trick, turn, phase = t.hands, t.trick or {}, 1, t.phase
                bids = {}
                for p = 1, 4 do bids[p] = tb[p] end
                taken, scores, bags = t.taken, t.scores, t.bags or { 0, 0 }
                dealer, broken = tonumber(t.dealer) or 1, t.broken == true
                msg = "Game resumed — your turn"
            end },
        title = "Spades", color = K.C.navy, paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "New game", callback = function()
            if turn ~= 1 and phase ~= "done" then return end
            newGame() end },
          { text = "Last hand", callback = function()
            if not last then return K.info("No hand finished yet.") end
            K.viewer("Last hand", last.title .. "\n\n" .. table.concat(last.lines, "\n"))
          end },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end } } } }
    advance(); G.show()
end
