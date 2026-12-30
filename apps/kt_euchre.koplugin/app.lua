-- Euchre: The partnership card game with bowers: you and North against West and East, first team to 10
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("euchre")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    -- damaged counts read as 0; readable ones are kept
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "games", "wins" } do if type(stats[k]) ~= "number" or stats[k] < 0 or stats[k] % 1 ~= 0 then stats[k] = 0 end end
    local GOAL = 10
    -- players clockwise: 1 You (south), 2 West, 3 North (partner), 4 East. Suits: 1 ♠ 2 ♥ 3 ♦ 4 ♣
    local NAMES = { "You", "West", "North", "East" }
    local SUITN = { "spades", "hearts", "diamonds", "clubs" }
    local RANKS = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local hands, up, dealer, phase, turn, trump, maker, trick, tricks, scores, said, msg, last, G
    -- going alone: the maker plays without their partner (out), 4 points for all five tricks
    local alone, out, solo_pick = nil, nil, false
    local closed = false
    local function team(p) return (p == 1 or p == 3) and 1 or 2 end
    local function partner(p) return (p + 1) % 4 + 1 end
    local function val(c) return c.r == 1 and 14 or c.r end
    local function sameColour(s) return ({ 4, 3, 2, 1 })[s] end
    local function cname(c) return RANKS[c.r] .. K.SUITS[c.s] end
    -- the jack of the other suit of trump's colour (left bower) belongs to trump
    local function suitOf(c, t)
        t = t or trump
        if t and c.r == 11 and c.s == sameColour(t) then return t end
        return c.s
    end
    local function power(c, led)
        local es = suitOf(c)
        if trump and es == trump then
            if c.r == 11 then return c.s == trump and 200 or 199 end
            return 100 + val(c)
        end
        if es == led then return val(c) end
        return 0
    end
    local function sortMine()
        local order = {}
        local t = trump or 0
        -- trump first, then the other suits alternating colours
        local seq = t > 0 and { t, ({ 2, 1, 4, 3 })[t], sameColour(t), ({ 3, 4, 1, 2 })[t] } or { 1, 2, 4, 3 }
        for i, s in ipairs(seq) do order[s] = i end
        table.sort(hands[1], function(a, b)
            local sa, sb = suitOf(a), suitOf(b)
            if sa ~= sb then return order[sa] < order[sb] end
            return power(a, sa) < power(b, sb)
        end)
    end
    local function deal()
        local d = {}
        for s = 1, 4 do for _, r in ipairs({ 9, 10, 11, 12, 13, 1 }) do d[#d + 1] = { r = r, s = s } end end
        K.shuffle(d)
        dealer = (dealer or 0) % 4 + 1
        hands = { {}, {}, {}, {} }
        for i = 1, 20 do table.insert(hands[(dealer + i - 1) % 4 + 1], d[i]) end
        up = d[21]
        trump, maker, trick = nil, nil, {}
        alone, out, solo_pick = nil, nil, false
        tricks, said = { 0, 0, 0, 0 }, {}
        phase, turn = "bid1", dealer % 4 + 1
        sortMine()
    end

    -- ---------------------------------------------------------------- computer players
    local function strength(h, t)
        local s, nt, suits = 0, 0, {}
        for _, c in ipairs(h) do
            local es = suitOf(c, t)
            suits[es] = true
            if es == t then
                nt = nt + 1
                if c.r == 11 then s = s + (c.s == t and 3 or 2.5)
                elseif c.r == 1 then s = s + 2
                elseif c.r == 13 then s = s + 1.5
                elseif c.r == 12 then s = s + 1.2
                else s = s + 1 end
            elseif c.r == 1 then s = s + 1 end
        end
        if nt >= 2 then for x = 1, 4 do if x ~= t and not suits[x] then s = s + 0.4 end end end
        return s
    end
    local function cardWorth(c, t)
        if suitOf(c, t) ~= t then return c.r == 1 and 1 or 0 end
        if c.r == 11 then return c.s == t and 3 or 2.5 end
        return ({ [1] = 2, [13] = 1.5, [12] = 1.2 })[c.r] or 1
    end
    local function cpuBid1(p)
        local s = strength(hands[p], up.s)
        if p == dealer then s = s + cardWorth(up, up.s) - 0.3
        elseif team(p) == team(dealer) then s = s + 0.5 * cardWorth(up, up.s)
        else s = s - 0.6 * cardWorth(up, up.s) end
        return s >= 6
    end
    local function cpuBid2(p)
        local best, bs
        for t = 1, 4 do
            if t ~= up.s then
                local s = strength(hands[p], t)
                if not bs or s > bs then best, bs = t, s end
            end
        end
        if bs >= 6 or p == dealer then return best end
    end
    -- go alone with a near-certain hand (bowers and top trumps)
    local function cpuAlone(p, t)
        local s = strength(hands[p], t)
        if p == dealer and phase == "bid1" then s = s + cardWorth(up, t) - 0.3 end
        return s >= 9.5
    end
    local function cpuDiscard(p)
        local h = hands[p]
        local count = {}
        for _, c in ipairs(h) do local es = suitOf(c); count[es] = (count[es] or 0) + 1 end
        local worst, ws
        for i, c in ipairs(h) do
            local score
            if suitOf(c) == trump then score = 100 + power(c, trump)
            else score = val(c) + (c.r == 1 and 20 or 0) - (count[c.s] == 1 and 3 or 0) end
            if not ws or score < ws then worst, ws = i, score end
        end
        table.remove(h, worst)
    end
    local function legal(p, c)
        if #trick == 0 then return true end
        local led = suitOf(trick[1].c)
        if suitOf(c) == led then return true end
        for _, x in ipairs(hands[p]) do if suitOf(x) == led then return false end end
        return true
    end
    local function winnerOf(tr)
        local led = suitOf(tr[1].c)
        local win = tr[1]
        for i = 2, #tr do if power(tr[i].c, led) > power(win.c, led) then win = tr[i] end end
        return win
    end
    local function cpuPick(p)
        local h = hands[p]
        local opts = {}
        for i, c in ipairs(h) do if legal(p, c) then opts[#opts + 1] = i end end
        local function key(i, led)
            local c = h[i]
            local pw = power(c, led)
            if pw == 0 then return val(c) - 20 end -- a throw-away: lowest first
            return pw
        end
        local function lowest(led)
            local b
            for _, i in ipairs(opts) do if not b or key(i, led) < key(b, led) then b = i end end
            return b
        end
        if #trick == 0 then
            local trumps = {}
            for _, i in ipairs(opts) do if suitOf(h[i]) == trump then trumps[#trumps + 1] = i end end
            if team(p) == team(maker) and #trumps >= 2 then
                local b
                for _, i in ipairs(trumps) do if not b or power(h[i], trump) > power(h[b], trump) then b = i end end
                return b
            end
            for _, i in ipairs(opts) do if suitOf(h[i]) ~= trump and h[i].r == 1 then return i end end
            local b
            for _, i in ipairs(opts) do
                if suitOf(h[i]) ~= trump and (not b or val(h[i]) < val(h[b])) then b = i end
            end
            return b or lowest(trump)
        end
        local led = suitOf(trick[1].c)
        local win = winnerOf(trick)
        if win.p == partner(p) and (#trick == (out and 2 or 3) or power(win.c, led) >= 100 or val(win.c) >= 13) then return lowest(led) end
        local cheapest
        for _, i in ipairs(opts) do
            if power(h[i], led) > power(win.c, led) and (not cheapest or power(h[i], led) < power(h[cheapest], led)) then cheapest = i end
        end
        return cheapest or lowest(led)
    end

    -- ---------------------------------------------------------------- flow
    local advance
    local function status()
        G.set(string.format("Us %d  ·  Them %d  ·  to %d", scores[1], scores[2], GOAL))
    end
    local function full() return #trick >= (out and 3 or 4) end -- the trick is complete (being collected)
    local function nextp(p)
        local q = p % 4 + 1
        if q == out then q = q % 4 + 1 end
        return q
    end
    local function startPlay()
        phase = "play"
        trick = {}
        turn = nextp(dealer)
        sortMine()
        msg = string.format("%s made %s trump%s", maker == 1 and "You" or NAMES[maker], SUITN[trump], alone and ", alone" or "")
        if out == 1 then msg = "North is going alone: you sit this hand out" end
    end
    local function scoreHand()
        local mt = team(maker)
        local got = tricks[1] + tricks[3]
        if mt == 2 then got = tricks[2] + tricks[4] end
        local who = mt == 1 and "You and North" or "West and East"
        last = { lines = {} }
        last.lines[1] = string.format("%s made %s trump and took %d of 5", maker == 1 and "You" or NAMES[maker], SUITN[trump], got)
        if got == 5 and alone then scores[mt] = scores[mt] + 4; last.lines[2] = (maker == 1 and "You" or NAMES[maker]) .. " took all five alone: +4"
        elseif got == 5 then scores[mt] = scores[mt] + 2; last.lines[2] = who .. " took all five: +2"
        elseif got >= 3 then scores[mt] = scores[mt] + 1; last.lines[2] = who .. ": +1"
        else scores[3 - mt] = scores[3 - mt] + 2; last.lines[2] = "Euchred! " .. (mt == 1 and "West and East" or "You and North") .. ": +2" end
        last.lines[3] = string.format("Score: us %d, them %d", scores[1], scores[2])
        if scores[1] >= GOAL or scores[2] >= GOAL then
            local w = scores[1] >= GOAL and 1 or 2
            stats.games = stats.games + 1; if w == 1 then stats.wins = stats.wins + 1 end
            st:saveSetting("stats", stats); st:flush()
            last.title = w == 1 and "You and North win!" or "West and East win."
            last.over = true
        else
            last.title = got >= 3 and "Hand over" or "Euchred!"
        end
        phase = "done"
    end
    local function play(p, i)
        local c = table.remove(hands[p], i)
        trick[#trick + 1] = { p = p, c = c }
        turn = nextp(p)
        if #trick == (out and 3 or 4) then
            local win = winnerOf(trick)
            tricks[win.p] = tricks[win.p] + 1
            msg = (win.p == 1 and "You take" or (NAMES[win.p] .. " takes")) .. " the trick"
            status(); G.redraw()
            UIManager:scheduleIn(1.5, function()
                if closed then return end
                trick = {}
                turn = win.p
                msg = nil
                if tricks[1] + tricks[2] + tricks[3] + tricks[4] == 5 then scoreHand() end
                advance()
            end)
            return
        end
        advance()
    end
    -- a bid: "order" / "pass" in the first round, a suit number / "pass" in the second
    local function bid(p, act, solo)
        if phase == "bid1" then
            if act == "order" then
                trump, maker = up.s, p
                if solo then alone, out = p, partner(p) end
                said[p] = (p == dealer and "picks it up" or "orders it up") .. (solo and ", alone" or "")
                table.insert(hands[dealer], up)
                if dealer == 1 and out ~= 1 then
                    sortMine()
                    phase, turn = "discard", 1
                    msg = "Tap a card to discard"
                else
                    cpuDiscard(dealer)
                    startPlay()
                end
            else
                said[p] = "pass"
                if p == dealer then
                    phase, said = "bid2", {}
                    turn = dealer % 4 + 1
                else turn = p % 4 + 1 end
            end
        else
            if act ~= "pass" then
                trump, maker = act, p
                if solo then alone, out = p, partner(p) end
                said[p] = "names " .. K.SUITS[act] .. (solo and ", alone" or "")
                startPlay()
            else
                said[p] = "pass"
                turn = p % 4 + 1
            end
        end
        advance()
    end
    advance = function()
        status(); G.redraw()
        if closed or turn == 1 or phase == "done" or phase == "discard" then return end
        UIManager:scheduleIn(1, function()
            if closed or turn == 1 then return end
            if phase == "bid1" then
                local o = cpuBid1(turn)
                bid(turn, o and "order" or "pass", o and cpuAlone(turn, up.s))
            elseif phase == "bid2" then
                local t = cpuBid2(turn)
                bid(turn, t or "pass", t and cpuAlone(turn, t))
            elseif phase == "play" and not full() then play(turn, cpuPick(turn)) end
        end)
    end

    -- ---------------------------------------------------------------- drawing
    local function handLayout(w, h)
        local n = #hands[1]
        local cw = math.min(160, math.floor((w - 8) / math.max(n, 1)) - 6)
        local ch = math.floor(cw * 1.4)
        local top = h - 10 - ch
        local step = n > 1 and math.min(cw + 8, math.floor((w - cw) / (n - 1))) or cw
        local x0 = math.floor((w - (step * (n - 1) + cw)) / 2)
        local pos = {}
        for i = 1, n do pos[i] = { x = x0 + (i - 1) * step, y = top } end
        return cw, ch, pos, top
    end
    -- the buttons of your bid (board coordinates)
    local function bidButtons(w)
        local b = {}
        local by = 480
        if phase == "bid1" then
            local bw3, gap = math.floor((w - 80 - 40) / 3), 20
            b[1] = { act = "order", text = dealer == 1 and "Pick it up" or "Order it up", x = 40, y = by, w = bw3, h = 100, bg = K.C.lgreen }
            b[2] = { act = "order", solo = true, text = "Go alone", x = 40 + bw3 + gap, y = by, w = bw3, h = 100, bg = K.C.lyellow }
            b[3] = { act = "pass", text = "Pass", x = 40 + 2 * (bw3 + gap), y = by, w = bw3, h = 100, bg = K.GRAY_E }
        elseif phase == "bid2" then
            local tw, gap = 170, 20
            local x0 = math.floor((w - 4 * tw - 3 * gap) / 2)
            for s = 1, 4 do
                b[#b + 1] = { act = s, text = K.SUITS[s], x = x0 + (s - 1) * (tw + gap), y = by, w = tw, h = 110,
                    bg = s == up.s and K.GRAY_E or K.WHITE, off = s == up.s, suit = s }
            end
            local tog = { act = "toggle", text = solo_pick and "Alone ✓" or "Go alone", x = math.floor(w / 2) - 330, y = by + 135, w = 310, h = 100,
                bg = solo_pick and K.C.lyellow or K.WHITE }
            if dealer ~= 1 then
                b[#b + 1] = tog
                b[#b + 1] = { act = "pass", text = "Pass", x = math.floor(w / 2) + 20, y = by + 135, w = 310, h = 100, bg = K.GRAY_E }
            else
                tog.x = math.floor(w / 2) - 155
                b[#b + 1] = tog
            end
        end
        return b
    end
    local function seatLabel(p)
        local s = NAMES[p] .. (dealer == p and " (dealer)" or "")
        if phase == "bid1" or phase == "bid2" then
            if said[p] then s = s .. " · " .. said[p] end
        elseif phase ~= "done" then
            if p == out then s = s .. " · sits out"
            else s = s .. " · " .. tricks[p] .. (maker == p and (alone and " ★ alone" or " ★") or "") end
        end
        return s
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        local cw = 150
        local ch = math.floor(cw * 1.4)
        local hcw, hch, hpos, htop = handLayout(w, h)
        local function label(p, lx, ly, lw)
            local on = turn == p and phase ~= "done"
            if on then K.rbox(bb, lx, ly, lw, 44, K.C.lyellow, false, nil, 22) end
            K.drawText(bb, seatLabel(p), 24, lx, ly, lw, 44, on and K.BLACK or K.WHITE, true)
        end
        label(3, x + math.floor(w / 2) - 220, y + 6, 440)
        label(2, x + 6, y + math.floor(h / 2) - 310, 320)
        label(4, x + w - 326, y + math.floor(h / 2) - 310, 320)
        if trump and phase ~= "done" then
            K.rbox(bb, x + 16, y + 60, 180, 60, K.WHITE, false, nil, 16)
            K.drawText(bb, "trump " .. K.SUITS[trump], 28, x + 16, y + 60, 180, 60, K.suitColor(trump), true)
        end
        if phase == "bid1" or phase == "bid2" then
            -- the turned-up card (face down once everyone has passed)
            local ux, uy = math.floor(w / 2 - cw / 2), 110
            K.card(bb, x + ux, y + uy, cw, ch, up.r, up.s, phase == "bid1")
            K.drawText(bb, phase == "bid1" and "turned up" or "turned down", 24, x, y + uy + ch + 4, w, 34, K.WHITE)
            if turn == 1 then
                local title = phase == "bid1" and ("Make " .. SUITN[up.s] .. " trump?")
                    or (dealer == 1 and "Everyone passed: you must name trump" or "Name trump, or pass")
                K.drawText(bb, title, 30, x, y + 395, w, 44, K.C.lyellow, true)
                for _, b in ipairs(bidButtons(w)) do
                    K.rbox(bb, x + b.x, y + b.y, b.w, b.h, b.bg, K.BLACK, 3, 18)
                    if b.suit then
                        K.drawText(bb, b.text, 64, x + b.x, y + b.y, b.w, b.h, b.off and K.GRAY or K.suitColor(b.suit), true)
                    else
                        K.drawText(bb, b.text, 32, x + b.x, y + b.y, b.w, b.h, K.BLACK, true)
                    end
                end
            end
        end
        local pos = { { w / 2 - cw / 2, h / 2 + 10 }, { w / 2 - cw * 1.7, h / 2 - ch / 2 - 60 }, { w / 2 - cw / 2, h / 2 - ch - 120 }, { w / 2 + cw * 0.7, h / 2 - ch / 2 - 60 } }
        for _, t in ipairs(trick) do
            local ty = pos[t.p][2] - 80
            if t.p == 1 then ty = math.min(ty, htop - 130 - ch) end
            K.card(bb, x + pos[t.p][1], y + ty, cw, ch, t.c.r, t.c.s, true)
        end
        local text = msg
        if not text then
            if phase == "play" and turn == 1 and not full() then text = "Your turn — tap a raised card"
            elseif phase == "discard" then text = "Tap a card to discard"
            else text = "" end
        end
        K.drawText(bb, text, 28, x, y + htop - 85, w, 40, K.C.lyellow, true)
        if phase == "play" or phase == "discard" then
            local us = tricks[1] + tricks[3]
            K.drawText(bb, "your side " .. us .. " · theirs " .. (tricks[2] + tricks[4]), 22, x + 10, y + htop - 130, 360, 34, K.WHITE)
        end
        for i, c in ipairs(hands[1]) do
            local raised = (phase == "play" and turn == 1 and not full() and legal(1, c)) or phase == "discard"
            K.card(bb, x + hpos[i].x, y + hpos[i].y - (raised and 30 or 0), hcw, hch, c.r, c.s, true,
                trump and suitOf(c) == trump and phase ~= "bid1" and phase ~= "bid2" or nil)
        end
        if phase == "done" and last then
            local bw, lh = w - 120, 46
            local bh = 130 + #last.lines * lh + 60
            local bx, by = x + 60, y + math.max(40, math.floor((htop - bh) / 2))
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, last.title, 40, bx, by + 20, bw, 60, (last.over or last.title == "Euchred!") and K.C.red or K.BLACK, true)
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
        if turn ~= 1 then return end
        if phase == "bid1" or phase == "bid2" then
            for _, b in ipairs(bidButtons(G.bw)) do
                if not b.off and tx >= b.x and tx < b.x + b.w and ty >= b.y and ty < b.y + b.h then
                    if b.act == "toggle" then solo_pick = not solo_pick; G.redraw(); return end
                    msg = nil
                    bid(1, b.act, b.solo or (phase == "bid2" and b.act ~= "pass" and solo_pick))
                    return
                end
            end
            return
        end
        local hcw, hch, hpos = handLayout(G.bw, G.bh)
        local hit
        for i = #hands[1], 1, -1 do
            local p = hpos[i]
            if tx >= p.x and tx < p.x + hcw and ty >= p.y - 30 and ty < p.y + hch then hit = i; break end
        end
        if not hit then return end
        if phase == "discard" then
            local c = table.remove(hands[1], hit)
            msg = "You discarded " .. cname(c)
            startPlay()
            advance()
            return
        end
        if full() then return end
        if legal(1, hands[1][hit]) then
            msg = nil; play(1, hit)
        else
            msg = "Follow the suit that was led (the left bower counts as trump)"
            G.redraw()
        end
    end
    newGame = function()
        scores, dealer, last = { 0, 0 }, math.random(4) - 1, nil
        deal(); msg = nil; advance()
    end
    scores, dealer = { 0, 0 }, math.random(4) - 1
    deal()
    G = K.game{ keep = { app = "euchre",
            get = function()
                if closed or turn ~= 1 or full() or phase == "done" then return false end
                return { hands = hands, up = up, dealer = dealer, phase = phase, trump = trump, maker = maker,
                    trick = trick, tricks = tricks, scores = scores, said = said, alone = alone }
            end,
            set = function(t)
                if type(t.hands) ~= "table" or #t.hands ~= 4 or type(t.up) ~= "table" or type(t.scores) ~= "table" then return false end
                if not ({ bid1 = true, bid2 = true, discard = true, play = true })[t.phase] then return false end
                -- a damaged saved hand is checked whole (cards, seats, counts) so ktkit deals a new game
                -- instead of the board failing to paint
                local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
                local function optn(v, lo, hi) return v == nil or okn(v, lo, hi) end
                local seen = {}
                local function card(c) return type(c) == "table" and okn(c.s, 1, 4) and (c.r == 1 or okn(c.r, 9, 13)) end
                local function okc(c)
                    if not card(c) then return false end
                    local k = c.s * 16 + c.r
                    if seen[k] then return false end -- a card twice
                    seen[k] = true
                    return true
                end
                if not card(t.up) then return false end -- (a picked-up card is also in the dealer's hand)
                for i = 1, 4 do
                    local h = t.hands[i]
                    if type(h) ~= "table" or #h > 6 then return false end
                    for _, c in ipairs(h) do if not okc(c) then return false end end
                end
                if #t.hands[1] == 0 then return false end -- it's your turn: you hold a card
                if t.trick ~= nil then
                    if type(t.trick) ~= "table" or #t.trick > 3 then return false end
                    for _, e in ipairs(t.trick) do if type(e) ~= "table" or not okn(e.p, 1, 4) or not okc(e.c) then return false end end
                end
                if t.tricks ~= nil then
                    if type(t.tricks) ~= "table" then return false end
                    local n = 0
                    for i = 1, 4 do if not okn(t.tricks[i], 0, 5) then return false end n = n + t.tricks[i] end
                    if n > 4 then return false end
                end
                if not okn(t.scores[1], 0, 99) or not okn(t.scores[2], 0, 99) then return false end
                if t.said ~= nil then
                    if type(t.said) ~= "table" then return false end
                    for i = 1, 4 do if t.said[i] ~= nil and type(t.said[i]) ~= "string" then return false end end
                end
                if not optn(t.dealer, 1, 4) or not optn(t.trump, 1, 4) or not optn(t.maker, 1, 4) or not optn(t.alone, 1, 4) then return false end
                if (t.phase == "play" or t.phase == "discard") and (t.trump == nil or t.maker == nil) then return false end
                hands, up, dealer, phase, turn = t.hands, t.up, tonumber(t.dealer) or 1, t.phase, 1
                trump, maker = tonumber(t.trump), tonumber(t.maker)
                trick, tricks, scores, said = t.trick or {}, t.tricks or { 0, 0, 0, 0 }, t.scores, t.said or {}
                alone = tonumber(t.alone); out = alone and partner(alone) or nil
                msg = "Game resumed — your turn"
            end },
        title = "Euchre", color = K.C.green, paint = paint, tap = tap, on_close = on_close,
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
