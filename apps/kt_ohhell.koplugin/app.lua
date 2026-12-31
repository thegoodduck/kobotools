-- Oh Hell: Bid exactly how many tricks you'll take. Hands shrink to one card and grow back; trump turns up each hand
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("ohhell")
    local stats = st:readSetting("stats", { games = 0, wins = 0 })
    local long = st:readSetting("long") == true
    -- damaged counts read as 0; readable ones are kept
    if type(stats) ~= "table" then stats = {} end
    for _, k in ipairs{ "games", "wins" } do if type(stats[k]) ~= "number" or stats[k] < 0 then stats[k] = 0 end end
    -- players clockwise: 1 You (south), 2 West, 3 North, 4 East. Suits: 1 ♠ 2 ♥ 3 ♦ 4 ♣
    local NAMES = { "You", "West", "North", "East" }
    local SUITCH = { "♠", "♥", "♦", "♣" }
    local hands, trick, turn, phase, bids, taken, scores, dealer, handno, trump, msg, last, G
    local closed = false
    local function plan() -- cards per hand, hand by hand
        local top = long and 10 or 7
        local t = {}
        for n = top, 1, -1 do t[#t + 1] = n end
        for n = 2, top do t[#t + 1] = n end
        return t
    end
    local PLAN = plan()
    local function cards() return PLAN[handno] end
    local function val(c) return c.r == 1 and 14 or c.r end
    local SORT = { [1] = 1, [2] = 2, [4] = 3, [3] = 4 } -- ♠ ♥ ♣ ♦: colours alternate in the hand
    local function sortHand(h)
        table.sort(h, function(a, b)
            local ta, tb = a.s == trump.s and 0 or 1, b.s == trump.s and 0 or 1 -- trumps first
            if ta ~= tb then return ta < tb end
            if a.s ~= b.s then return SORT[a.s] < SORT[b.s] end
            return val(a) < val(b)
        end)
    end
    local function deal()
        local d = {}
        for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
        K.shuffle(d)
        local n = cards()
        hands = { {}, {}, {}, {} }
        for i = 1, 4 * n do table.insert(hands[(i - 1) % 4 + 1], d[i]) end
        trump = d[4 * n + 1]
        sortHand(hands[1])
        trick = {}
        bids, taken = {}, { 0, 0, 0, 0 }
        dealer = dealer % 4 + 1
        turn = dealer % 4 + 1
        phase = "bid"
    end

    -- ---------------------------------------------------------------- rules
    local function legal(p, c)
        if #trick == 0 then return true end
        local suit = trick[1].c.s
        if c.s == suit then return true end
        for _, x in ipairs(hands[p]) do if x.s == suit then return false end end
        return true
    end
    local function beats(c, w)
        if c.s == w.s then return val(c) > val(w) end
        return c.s == trump.s
    end
    local function winnerOf(tr)
        local win = tr[1]
        for i = 2, #tr do if beats(tr[i].c, win.c) then win = tr[i] end end
        return win
    end
    local function bidTotal() local t = 0 for p = 1, 4 do t = t + (bids[p] or 0) end return t end
    -- the dealer bids last and may not make the bids add up to the number of tricks
    local function forbidden(p)
        if p ~= dealer then return nil end
        local f = cards() - bidTotal()
        return f >= 0 and f or nil
    end

    -- ---------------------------------------------------------------- computer players
    local function estimate(h)
        local n = #h
        local cnt = { 0, 0, 0, 0 }
        for _, c in ipairs(h) do cnt[c.s] = cnt[c.s] + 1 end
        local ts = trump.s
        local est = 0
        for _, c in ipairs(h) do
            local v = val(c)
            if c.s == ts then
                if v == 14 then est = est + 1
                elseif v == 13 then est = est + (cnt[ts] >= 2 and 0.9 or 0.6)
                elseif v == 12 then est = est + (cnt[ts] >= 3 and 0.75 or 0.35)
                elseif v >= 10 then est = est + (cnt[ts] >= 3 and 0.5 or 0.2)
                else est = est + (cnt[ts] >= 4 and 0.45 or 0.15) end
            else
                -- side cards are worth more in short hands (fewer chances to be trumped or out-ranked)
                if v == 14 then est = est + (cnt[c.s] <= 3 and 0.9 or 0.65)
                elseif v == 13 then est = est + (cnt[c.s] >= 2 and cnt[c.s] <= 3 and 0.55 or (n <= 3 and 0.45 or 0.2))
                elseif v == 12 and n <= 2 then est = est + 0.2 end
            end
        end
        if cnt[ts] >= 2 then
            for s = 1, 4 do if s ~= ts and cnt[s] == 0 and n >= 4 then est = est + 0.4 end end
        end
        return est
    end
    local function cpuBid(p)
        local est = estimate(hands[p])
        local b = math.max(0, math.min(cards(), math.floor(est + 0.45)))
        local f = forbidden(p)
        if f and b == f then
            if b == 0 then b = 1
            elseif est + 0.45 - b >= 0.5 or b == 0 then b = math.min(cards(), b + 1)
            else b = b - 1 end
            if b == f then b = f > 0 and f - 1 or f + 1 end
        end
        return b
    end
    local function cpuPick(p)
        local h = hands[p]
        local opts = {}
        for i, c in ipairs(h) do if legal(p, c) then opts[#opts + 1] = i end end
        local function key(i) return val(h[i]) + (h[i].s == trump.s and 20 or 0) end
        local function lowest(list) local b for _, i in ipairs(list) do if not b or key(i) < key(b) then b = i end end return b end
        local function highest(list) local b for _, i in ipairs(list) do if not b or key(i) > key(b) then b = i end end return b end
        local want = taken[p] < bids[p]
        if #trick == 0 then
            if want then
                -- a side ace, else the top trump if it's high, else the lowest card of the longest side suit
                for _, i in ipairs(opts) do if h[i].s ~= trump.s and val(h[i]) == 14 then return i end end
                local hi = highest(opts)
                if h[hi].s == trump.s and val(h[hi]) >= 13 then return hi end
                return lowest(opts)
            end
            return lowest(opts)
        end
        local win = winnerOf(trick)
        local wins, loses = {}, {}
        for _, i in ipairs(opts) do
            if beats(h[i], win.c) then wins[#wins + 1] = i else loses[#loses + 1] = i end
        end
        local last_seat = #trick == 3
        if want then
            if #wins > 0 then return last_seat and lowest(wins) or highest(wins) end
            return lowest(loses)
        end
        -- enough tricks: duck with the highest card that still loses, else win with the highest
        if #loses > 0 then return highest(loses) end
        return highest(wins)
    end

    -- ---------------------------------------------------------------- flow
    local advance
    local function status()
        G.set(string.format("Hand %d of %d · %d card%s · You %d  W %d  N %d  E %d", handno, #PLAN, cards(), cards() == 1 and "" or "s",
            scores[1], scores[2], scores[3], scores[4]))
    end
    local function scoreHand()
        last = { lines = {} }
        for p = 1, 4 do
            local made = taken[p] == bids[p]
            local pts = made and (10 + bids[p]) or 0
            scores[p] = scores[p] + pts
            last.lines[#last.lines + 1] = string.format("%s: bid %d, took %d  %s", NAMES[p], bids[p], taken[p], made and ("✓ +" .. pts) or "✗ 0")
        end
        if handno >= #PLAN then
            local best, top = {}, -1
            for p = 1, 4 do
                if scores[p] > top then best, top = { p }, scores[p] elseif scores[p] == top then best[#best + 1] = p end
            end
            local won = best[1] == 1
            stats.games = stats.games + 1
            if won then stats.wins = stats.wins + 1 end
            st:saveSetting("stats", stats); st:flush()
            local names = {}
            for _, p in ipairs(best) do names[#names + 1] = NAMES[p] end
            last.title = won and (#best > 1 and "You tie for the win!" or "You win!") or (table.concat(names, " & ") .. " win" .. (#best > 1 and "" or "s"))
            last.over = true
        else
            last.title = "Hand " .. handno .. " over"
        end
        last.lines[#last.lines + 1] = string.format("Scores: you %d, West %d, North %d, East %d", scores[1], scores[2], scores[3], scores[4])
        phase = "done"
    end
    local function play(p, i)
        local c = table.remove(hands[p], i)
        trick[#trick + 1] = { p = p, c = c }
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
            local t = bidTotal()
            local n = cards()
            msg = string.format("Bids total %d for %d trick%s — %s", t, n, n == 1 and "" or "s", t > n and "too many, someone will miss" or "too few, someone gets extra")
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
        return cw, ch, pos, h - 10 - math.floor(150 * 1.4) - (n > 7 and math.floor(150 * 1.4 * 0.55) or 0)
    end
    -- the bid pad: 0 .. cards, up to six tiles a row
    local function bidPad(w, htop)
        local n = cards()
        local cols = math.min(6, n + 1)
        local rows = math.ceil((n + 1) / cols)
        local gap, th = 12, 96
        local tw = math.min(150, math.floor((w - 60 - (cols - 1) * gap) / cols))
        local bx, bw = 20, w - 40
        local bh = 130 + rows * (th + gap) + 60
        local by = math.max(60, math.floor((htop - 60 - bh) / 2))
        local x0 = bx + math.floor((bw - (cols * tw + (cols - 1) * gap)) / 2)
        local tiles = {}
        for k = 0, n do
            local col, row = k % cols, math.floor(k / cols)
            tiles[#tiles + 1] = { b = k, x = x0 + col * (tw + gap), y = by + 130 + row * (th + gap), w = tw, h = th }
        end
        return { x = bx, y = by, w = bw, h = bh, tiles = tiles }
    end
    local function seatLabel(p)
        local b = bids[p]
        if b == nil then return NAMES[p] .. "  " .. scores[p] end
        return string.format("%s  bid %d · took %d", NAMES[p], b, taken[p])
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
        -- the trump card, top left
        local tcw = 96
        K.rbox(bb, x + 8, y + 8, tcw + 24, math.floor(tcw * 1.4) + 62, K.rgb(0x1E, 0x5A, 0x3C), false, nil, 14)
        K.drawText(bb, "Trump", 22, x + 8, y + 10, tcw + 24, 30, K.C.lyellow, true)
        K.card(bb, x + 20, y + 42, tcw, math.floor(tcw * 1.4), trump.r, trump.s, true)
        local function label(p, lx, ly, lw)
            local on = turn == p and phase ~= "done"
            if on then K.rbox(bb, lx, ly, lw, 44, K.C.lyellow, false, nil, 22) end
            K.drawText(bb, seatLabel(p), 26, lx, ly, lw, 44, on and K.BLACK or K.WHITE, true)
        end
        label(3, x + math.floor(w / 2) - 180, y + 6, 360)
        label(2, x + 6, y + math.floor(h / 2) - 310, 300)
        label(4, x + w - 306, y + math.floor(h / 2) - 310, 300)
        local mine = bids[1] and string.format("bid %d · took %d", bids[1], taken[1]) or ""
        local text = msg
        if not text then
            if phase == "bid" and turn == 1 then text = "Your bid"
            elseif phase == "play" and turn == 1 and #trick < 4 then text = "Your turn — tap a raised card"
            else text = "" end
        end
        K.drawText(bb, text, 28, x, y + htop - 85, w, 40, K.C.lyellow, true)
        if mine ~= "" then
            local need = bids[1] - taken[1]
            local col = need == 0 and K.C.lgreen or (need < 0 and K.rgb(0xFF, 0xA0, 0xA0) or K.WHITE)
            K.drawText(bb, mine .. (need == 0 and "  ✓" or (need < 0 and "  over" or "")), 24, x + 10, y + htop - 130, 340, 36, col, true)
        end
        for i, c in ipairs(hands[1]) do
            local up = phase == "play" and turn == 1 and #trick < 4 and legal(1, c)
            K.card(bb, x + hpos[i].x, y + hpos[i].y - (up and 30 or 0), hcw, hch, c.r, c.s, true)
        end
        if phase == "bid" and turn == 1 then
            local pad = bidPad(w, htop)
            local f = forbidden(1)
            K.rbox(bb, x + pad.x, y + pad.y, pad.w, pad.h, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, "How many tricks will you take — exactly?", 32, x + pad.x, y + pad.y + 14, pad.w, 50, K.BLACK, true)
            local others = {}
            for p = 2, 4 do if bids[p] then others[#others + 1] = NAMES[p]:sub(1, 1) .. " " .. bids[p] end end
            local hint = (#others > 0 and ("Bids so far: " .. table.concat(others, ", ") .. "   ·   ") or "")
                .. "trump " .. SUITCH[trump.s] .. "   ·   your hand: about " .. math.floor(estimate(hands[1]) + 0.45)
            K.drawText(bb, hint, 24, x + pad.x, y + pad.y + 70, pad.w, 40, K.DARK)
            for _, t in ipairs(pad.tiles) do
                local no = f == t.b
                K.rbox(bb, x + t.x, y + t.y, t.w, t.h, no and K.rgb(0xDD, 0xDD, 0xDD) or K.C.lgreen, no and K.rgb(0xAA, 0xAA, 0xAA) or K.BLACK, 2, 16)
                K.drawText(bb, tostring(t.b), 36, x + t.x, y + t.y, t.w, t.h, no and K.rgb(0x99, 0x99, 0x99) or K.BLACK, true)
            end
            K.drawText(bb, f and ("You deal: the total can't be " .. cards() .. ", so not " .. f) or "Exact bid: 10 + bid.  Any miss: 0.", 22,
                x + pad.x, y + pad.y + pad.h - 48, pad.w, 30, K.DARK)
        end
        if phase == "done" and last then
            local bw, lh = w - 120, 46
            local bh = 130 + #last.lines * lh + 60
            local bx, by = x + 60, y + math.max(40, math.floor((htop - bh) / 2))
            K.rbox(bb, bx, by, bw, bh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, last.title, 40, bx, by + 20, bw, 60, last.over and K.C.red or K.BLACK, true)
            for k, l in ipairs(last.lines) do K.drawText(bb, l, 28, bx, by + 100 + (k - 1) * lh, bw, lh, K.DARK) end
            K.drawText(bb, last.over and "Tap for a new game" or ("Tap to deal hand " .. (handno + 1) .. " (" .. PLAN[handno + 1] .. " cards)"), 26,
                bx, by + bh - 60, bw, 44, K.C.blue, true)
        end
    end
    local newGame
    local function tap(tx, ty)
        if phase == "done" then
            if last and last.over then newGame() else handno = handno + 1; deal(); msg = nil; advance() end
            return
        end
        local _, _, hpos, htop = handLayout(G.bw, G.bh)
        if phase == "bid" then
            if turn ~= 1 then return end
            for _, t in ipairs(bidPad(G.bw, htop).tiles) do
                if tx >= t.x and tx < t.x + t.w and ty >= t.y and ty < t.y + t.h then
                    if forbidden(1) == t.b then
                        msg = "The dealer can't make the bids add up to " .. cards(); G.redraw(); return
                    end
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
            msg = "Follow the suit that was led (" .. SUITCH[trick[1].c.s] .. ")"
            G.redraw()
        end
    end
    newGame = function()
        PLAN = plan()
        scores, dealer, handno, last = { 0, 0, 0, 0 }, math.random(4) - 1, 1, nil
        deal(); msg = nil; advance()
    end
    scores, dealer, handno = { 0, 0, 0, 0 }, math.random(4) - 1, 1
    deal()
    G = K.game{ keep = { app = "ohhell",
            get = function()
                if closed or turn ~= 1 or #trick >= 4 or phase == "done" then return false end
                return { hands = hands, trick = trick, phase = phase, bids = bids, taken = taken, scores = scores,
                    dealer = dealer, handno = handno, trump = trump, long = long }
            end,
            set = function(t)
                if type(t.hands) ~= "table" or #t.hands ~= 4 or type(t.scores) ~= "table" or type(t.taken) ~= "table" then return false end
                if (t.phase ~= "bid" and t.phase ~= "play") or type(t.trump) ~= "table" then return false end
                -- a damaged saved game is dropped for a new one: check it all before anything is restored
                local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
                local function okCard(c) return type(c) == "table" and okn(c.r, 1, 13) and okn(c.s, 1, 4) end
                if not okCard(t.trump) or not okn(t.dealer, 1, 4) or (t.trick ~= nil and type(t.trick) ~= "table") then return false end
                if t.bids ~= nil and type(t.bids) ~= "table" then return false end
                local top = t.long == true and 10 or 7
                if not okn(t.handno, 1, 2 * top - 1) then return false end
                for p = 1, 4 do
                    if type(t.hands[p]) ~= "table" or not okn(t.taken[p], 0, top) or type(t.scores[p]) ~= "number" then return false end
                    for _, c in ipairs(t.hands[p]) do if not okCard(c) then return false end end
                    local b = t.bids and t.bids[p]
                    if (b ~= nil or t.phase == "play") and not okn(b, 0, top) then return false end
                end
                for _, e in ipairs(t.trick or {}) do if type(e) ~= "table" or not okn(e.p, 1, 4) or not okCard(e.c) then return false end end
                if #(t.trick or {}) >= 4 then return false end
                long = t.long == true; PLAN = plan()
                handno = tonumber(t.handno) or 1
                if not PLAN[handno] then return false end
                hands, trick, turn, phase, trump = t.hands, t.trick or {}, 1, t.phase, t.trump
                bids = {}
                for p = 1, 4 do bids[p] = t.bids and tonumber(t.bids[p]) or nil end
                taken, scores, dealer = t.taken, t.scores, tonumber(t.dealer) or 1
                msg = "Game resumed — your turn"
            end },
        title = "Oh Hell", color = K.rgb(0x8E, 0x24, 0x4A), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "New game", callback = function()
            if turn ~= 1 and phase ~= "done" then return end
            K.choose("New game", { "Short: 7 cards down to 1 and back (13 hands)", "Long: 10 cards down to 1 and back (19 hands)" }, function(i)
                long = i == 2; st:saveSetting("long", long)
                newGame()
            end)
          end },
          { text = "Last hand", callback = function()
            if not last then return K.info("No hand finished yet.") end
            K.viewer("Last hand", last.title .. "\n\n" .. table.concat(last.lines, "\n"))
          end },
          { text = "Stats", callback = function() K.info(string.format("Games %d, won %d", stats.games, stats.wins)) end } } } }
    advance(); G.show()
end
