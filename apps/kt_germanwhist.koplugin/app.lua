-- German Whist: two-player whist. First 13 tricks win the face-up stock card, the last 13 tricks score
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("germanwhist")
    local stats = st:readSetting("stats", { won = 0, lost = 0 })
    local SUITCH = { "♠", "♥", "♦", "♣" }
    local SUITNAME = { "spades", "hearts", "diamonds", "clubs" }
    local RNAME = { [11] = "J", [12] = "Q", [13] = "K", [14] = "A" }
    -- ranks 2..14 (ace high). players: 1 you, 2 computer
    local stock, trump, hands, tricks, trick, leader, turn, phase, msg, gen, played, dealer, G
    local closed = false
    local function cname(c) return (RNAME[c.r] or tostring(c.r)) .. SUITCH[c.s] end
    local function sortHand(h)
        table.sort(h, function(a, b)
            if a.s ~= b.s then
                local ta, tb = a.s == trump, b.s == trump
                if ta ~= tb then return tb end
                return a.s < b.s
            end
            return a.r < b.r
        end)
    end
    local function beats(b, a) -- b played after a (a led)
        if b.s == a.s then return b.r > a.r end
        return b.s == trump
    end
    local function legal(h, led)
        local out = {}
        if led then for i, c in ipairs(h) do if c.s == led.s then out[#out + 1] = i end end end
        if #out == 0 then for i = 1, #h do out[i] = i end end
        return out
    end
    local function isLegal(p, i)
        for _, j in ipairs(legal(hands[p], trick[1] and trick[1].c)) do if j == i then return true end end
        return false
    end
    local function newHand()
        local deck = {}
        for s = 1, 4 do for r = 2, 14 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        hands, tricks, trick, played = { {}, {} }, { 0, 0 }, {}, {}
        for _ = 1, 13 do for p = 1, 2 do table.insert(hands[p], table.remove(deck)) end end
        stock = deck -- the last element is the face-up card
        trump = stock[#stock].s
        dealer = (dealer or math.random(2)) % 2 + 1
        leader = 3 - dealer
        turn, phase, msg = leader, "play", nil
        gen = (gen or 0) + 1
        sortHand(hands[1])
    end
    local function drawPhase() return #stock > 0 end

    -- ---------------------------------------------------------------- computer
    -- the highest card of suit s not yet played and not in hand h
    local function topOut(s, h)
        for r = 14, 2, -1 do
            if not played[s * 16 + r] then
                local mine = false
                for _, c in ipairs(h) do if c.s == s and c.r == r then mine = true end end
                if not mine then return r end
            end
        end
        return 0
    end
    -- exact search of the last tricks (no stock: every card is known)
    local function exact(h1, h2, ld, led, mv)
        local best, bi
        local hh = { h1, h2 }
        local h = hh[mv]
        if #h1 == 0 and #h2 == 0 then return 0 end
        for _, i in ipairs(legal(h, led)) do
            local c = table.remove(h, i)
            local v
            if not led then v = exact(h1, h2, mv, c, 3 - mv)
            else
                local w = beats(c, led) and mv or ld
                v = (w == 2 and 1 or -1) + exact(h1, h2, w, nil, w)
            end
            table.insert(h, i, c)
            if not best or (mv == 2 and v > best) or (mv == 1 and v < best) then best, bi = v, i end
        end
        return best, bi
    end
    local function cpuChoose()
        local h = hands[2]
        local led = trick[1] and trick[1].c
        local ok = legal(h, led)
        if #ok == 1 then return ok[1] end
        if not drawPhase() and #h <= 5 then
            local _, i = exact(hands[1], h, leader, led, 2)
            if i then return i end
        end
        local up = drawPhase() and stock[#stock]
        local want = true
        if up then want = up.s == trump or up.r >= 11 end
        local function lowest(list, notTrump)
            local bi
            for _, i in ipairs(list) do
                local c = h[i]
                local key = c.r + (c.s == trump and 20 or 0)
                if not bi or key < (h[bi].r + (h[bi].s == trump and 20 or 0)) then bi = i end
            end
            return bi
        end
        if led then
            local winners = {}
            for _, i in ipairs(ok) do if beats(h[i], led) then winners[#winners + 1] = i end end
            if want and #winners > 0 then return lowest(winners) end
            -- losing on purpose (or can't win): throw the cheapest card
            local losers = {}
            for _, i in ipairs(ok) do if not beats(h[i], led) then losers[#losers + 1] = i end end
            if #losers > 0 then return lowest(losers) end
            return lowest(ok)
        end
        -- leading
        if want then
            -- a sure winner: the top remaining card of its suit (non-trump first)
            for pass = 1, 2 do
                for i, c in ipairs(h) do
                    if (pass == 1) == (c.s ~= trump) and c.r > topOut(c.s, h) then return i end
                end
            end
            -- else the highest non-trump
            local bi
            for i, c in ipairs(h) do if c.s ~= trump and (not bi or c.r > h[bi].r) then bi = i end end
            if bi then return bi end
            return lowest(ok)
        end
        -- want to lose: lowest non-trump
        local bi
        for i, c in ipairs(h) do if c.s ~= trump and (not bi or c.r < h[bi].r) then bi = i end end
        return bi or lowest(ok)
    end

    -- ---------------------------------------------------------------- flow
    local function status()
        if drawPhase() then
            G.set(string.format("Trump %s %s  ·  draw phase  ·  %d cards left", SUITCH[trump], SUITNAME[trump], #stock))
        else
            G.set(string.format("Trump %s %s  ·  tricks: you %d, computer %d", SUITCH[trump], SUITNAME[trump], tricks[1], tricks[2]))
        end
    end
    local advance
    local function finish()
        local g = gen
        local lead, resp = trick[1], trick[2]
        local winner = beats(resp.c, lead.c) and resp.p or lead.p
        trick = {}
        if drawPhase() then
            local up = table.remove(stock)
            local down = table.remove(stock)
            table.insert(hands[winner], up)
            table.insert(hands[3 - winner], down)
            sortHand(hands[1])
            if winner == 1 then msg = "You win the trick and take the " .. cname(up)
            else msg = "The computer wins the trick and takes the " .. cname(up) .. "; you draw the " .. cname(down) end
            if #stock == 0 then msg = msg .. "  ·  Now the tricks count!" end
        else
            tricks[winner] = tricks[winner] + 1
            msg = winner == 1 and "You take the trick" or "The computer takes the trick"
        end
        leader, turn = winner, winner
        if #hands[1] == 0 and #hands[2] == 0 then
            phase = "done"
            if tricks[1] > tricks[2] then stats.won = stats.won + 1 else stats.lost = stats.lost + 1 end
            st:saveSetting("stats", stats); st:flush()
        end
        if g == gen then advance() end
    end
    local function playCard(p, i)
        local c = table.remove(hands[p], i)
        played[c.s * 16 + c.r] = true
        trick[#trick + 1] = { p = p, c = c }
        if p == 2 then msg = "Computer plays " .. cname(c) elseif #trick == 1 then msg = nil end
        if #trick == 2 then
            turn = 0
            status(); G.redraw()
            local g = gen
            UIManager:scheduleIn(1.6, function() if not closed and g == gen then finish() end end)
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
    local function handLayout(w, h)
        local n = #hands[1]
        local per = n > 7 and math.ceil(n / 2) or n
        local cw = math.min(150, math.floor((w - 20 - (per - 1) * 8) / math.max(per, 1)))
        local ch = math.floor(cw * 1.4)
        local rows = n > 7 and 2 or 1
        local pos = {}
        for i = 1, n do
            local row = (rows == 2 and i > per) and 2 or 1
            local inrow = row == 1 and math.min(n, per) or (n - per)
            local k = row == 1 and i or i - per
            local x0 = math.floor((w - (inrow * cw + (inrow - 1) * 8)) / 2)
            pos[i] = { x = x0 + (k - 1) * (cw + 8), y = h - (rows - row + 1) * (ch + 10) - 6, w = cw, h = ch }
        end
        return pos, (rows * (ch + 10) + 6)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x1F, 0x5A, 0x7A))
        -- computer's hand (backs, overlapped)
        local n2 = #hands[2]
        local bw = 70
        local step = math.min(bw + 6, math.floor((w - 40 - bw) / math.max(n2 - 1, 1)))
        local bx0 = x + math.floor((w - (bw + (n2 - 1) * step)) / 2)
        for i = 1, n2 do K.card(bb, bx0 + (i - 1) * step, y + 12, bw, math.floor(bw * 1.4), 1, 1, false) end
        K.drawText(bb, string.format("Computer  ·  %d cards", n2), 22, x, y + 118, w, 30, K.WHITE, true)
        -- stock: face-up card on the deck
        local cw, ch = 140, 196
        local dx, dy = x + 30, y + 170
        if #stock > 0 then
            if #stock > 1 then K.card(bb, dx + 8, dy + 8, cw, ch, 1, 1, false) end
            local up = stock[#stock]
            K.card(bb, dx, dy, cw, ch, up.r == 14 and 1 or up.r, up.s, true)
            K.drawTextL(bb, "Win the trick", 22, dx, dy + ch + 14, K.C.lyellow)
            K.drawTextL(bb, "to take this card", 22, dx, dy + ch + 42, K.C.lyellow)
        else
            K.rbox(bb, dx, dy, cw, ch, false, K.rgb(0x6A, 0x9A, 0xBA), 3, 14)
            K.drawText(bb, "Trump", 24, dx, dy + 30, cw, 40, K.rgb(0x9A, 0xC4, 0xDE), true)
            K.drawText(bb, SUITCH[trump], 70, dx, dy + 80, cw, 90, (trump == 2 or trump == 3) and K.C.red or K.WHITE, true)
        end
        -- the trick
        local tx = x + math.floor(w / 2) + 10
        for k, t in ipairs(trick) do
            K.card(bb, tx + (k - 1) * 170, y + 170 + (t.p == 2 and 0 or 50), cw + 10, ch + 14, t.c.r == 14 and 1 or t.c.r, t.c.s, true)
        end
        -- your hand
        local pos, hh = handLayout(w, h)
        local text = msg or ""
        if phase == "play" and turn == 1 then text = (msg and (msg .. " — ") or "") .. "your turn" end
        K.drawText(bb, text, 24, x + 10, y + h - hh - 50, w - 20, 40, K.C.lyellow, true)
        local led = trick[1] and trick[1].c
        local okset = {}
        if turn == 1 then for _, i in ipairs(legal(hands[1], led)) do okset[i] = true end end
        for i, c in ipairs(hands[1]) do
            local p = pos[i]
            K.card(bb, x + p.x, y + p.y, p.w, p.h, c.r == 14 and 1 or c.r, c.s, true)
            if turn == 1 and not okset[i] then K.rbox(bb, x + p.x + 4, y + p.y + p.h - 34, p.w - 8, 28, K.rgb(0x60, 0x60, 0x60), false, 0, 6); K.drawText(bb, "follow suit", 18, x + p.x, y + p.y + p.h - 34, p.w, 28, K.WHITE) end
        end
        if phase == "done" then
            local a, b = tricks[1], tricks[2]
            local bx, bwid, bhh = x + 70, w - 140, 380
            local by = y + math.floor((h - bhh) / 2) - 40
            K.rbox(bb, bx, by, bwid, bhh, K.WHITE, K.BLACK, 3, 24)
            K.drawText(bb, a > b and "You win! ★" or "The computer wins", 44, bx, by + 30, bwid, 64, a > b and K.C.green or K.BLACK, true)
            K.drawText(bb, string.format("Tricks: you %d · computer %d", a, b), 32, bx, by + 120, bwid, 50, K.BLACK, true)
            K.drawText(bb, string.format("Hands won %d · lost %d", stats.won, stats.lost), 26, bx, by + 195, bwid, 40, K.DARK)
            K.drawText(bb, "Tap for a new hand", 28, bx, by + 280, bwid, 50, K.C.blue, true)
        end
    end
    local function tap(tx, ty)
        if phase == "done" then newHand(); advance() return end
        if turn ~= 1 then return end
        local pos = handLayout(G.bw, G.bh)
        for i, p in ipairs(pos) do
            if tx >= p.x and tx < p.x + p.w + 8 and ty >= p.y and ty < p.y + p.h + 10 then
                if not isLegal(1, i) then msg = "You must follow suit: " .. SUITNAME[trick[1].c.s]; status(); return G.redraw() end
                return playCard(1, i)
            end
        end
    end
    newHand()
    G = K.game{ keep = { app = "germanwhist",
            get = function()
                if closed or turn ~= 1 or phase ~= "play" or #trick > 0 then return false end
                local pl = {}
                for k in pairs(played) do pl[#pl + 1] = k end
                return { stock = stock, trump = trump, hands = hands, tricks = tricks, leader = leader, played = pl, dealer = dealer }
            end,
            set = function(t)
                if type(t.hands) ~= "table" or #t.hands ~= 2 or type(t.stock) ~= "table" or type(t.tricks) ~= "table" then return false end
                stock, trump, hands, tricks, leader, dealer = t.stock, tonumber(t.trump) or 1, t.hands, t.tricks, tonumber(t.leader) or 1, tonumber(t.dealer) or 1
                played = {}
                for _, k in ipairs(t.played or {}) do played[k] = true end
                trick, turn, phase, msg = {}, 1, "play", "Game resumed"
            end },
        title = "German Whist", color = K.rgb(0x1F, 0x5A, 0x7A), paint = paint, tap = tap, on_close = on_close,
        on_exit = function() closed = true end, rows = {
        { { text = "New hand", callback = function() newHand(); advance() end },
          { text = "Stats", callback = function() K.info(string.format("Hands won %d, lost %d", stats.won, stats.lost)) end } } } }
    advance(); G.show()
end
