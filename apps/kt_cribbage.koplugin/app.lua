-- Cribbage: the classic two-player card game against the computer. Fifteen-two, pegging to 31, crib, nobs — to 121.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local CTX
    local function rank(c) return (c - 1) % 13 + 1 end
    local function suit(c) return math.floor((c - 1) / 13) + 1 end
    local function val(c) return math.min(rank(c), 10) end
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local function name(c) return RN[rank(c)] .. K.SUITS[suit(c)] end
    -- hand (4 cards) + starter -> points, breakdown
    local function scoreHand(hand, starter, crib)
        local cards = { hand[1], hand[2], hand[3], hand[4], starter }
        local pts, parts = 0, {}
        local f = 0
        for mask = 1, 31 do
            local s = 0
            for i = 1, 5 do if bit.band(mask, bit.lshift(1, i - 1)) ~= 0 then s = s + val(cards[i]) end end
            if s == 15 then f = f + 1 end
        end
        if f > 0 then pts = pts + 2 * f; parts[#parts + 1] = string.format("fifteens %d", 2 * f) end
        local pr = 0
        for i = 1, 5 do for j = i + 1, 5 do if rank(cards[i]) == rank(cards[j]) then pr = pr + 2 end end end
        if pr > 0 then pts = pts + pr; parts[#parts + 1] = "pairs " .. pr end
        local cnt = {}
        for r = 1, 14 do cnt[r] = 0 end
        for _, c in ipairs(cards) do cnt[rank(c)] = cnt[rank(c)] + 1 end
        local r = 1
        while r <= 13 do
            if cnt[r] > 0 then
                local len, mult = 0, 1
                while r + len <= 13 and cnt[r + len] > 0 do mult = mult * cnt[r + len]; len = len + 1 end
                if len >= 3 then pts = pts + len * mult; parts[#parts + 1] = string.format("run%s %d", mult > 1 and "s" or "", len * mult) end
                r = r + len
            else r = r + 1 end
        end
        local s1 = suit(hand[1])
        if suit(hand[2]) == s1 and suit(hand[3]) == s1 and suit(hand[4]) == s1 then
            if suit(starter) == s1 then pts = pts + 5; parts[#parts + 1] = "flush 5"
            elseif not crib then pts = pts + 4; parts[#parts + 1] = "flush 4" end
        end
        for i = 1, 4 do if rank(hand[i]) == 11 and suit(hand[i]) == suit(starter) then pts = pts + 1; parts[#parts + 1] = "nobs 1" end end
        return pts, #parts > 0 and table.concat(parts, ", ") or "nineteen (nothing)"
    end
    -- points for playing card c onto the pegging pile
    local function pegPoints(pile, count, c)
        local p = {}
        for i, x in ipairs(pile) do p[i] = x end
        p[#p + 1] = c
        local n = count + val(c)
        local pts, why = 0, {}
        if n == 15 then pts = pts + 2; why[#why + 1] = "fifteen 2" end
        if n == 31 then pts = pts + 2; why[#why + 1] = "thirty-one 2" end
        local k = 1
        while k < #p and rank(p[#p - k]) == rank(c) do k = k + 1 end
        if k >= 2 then local v = ({ 2, 6, 12 })[k - 1]; pts = pts + v; why[#why + 1] = (({ "pair", "pair royal", "double pair royal" })[k - 1]) .. " " .. v end
        for len = #p, 3, -1 do
            local lo, hi, seen, ok = 99, 0, {}, true
            for i = #p - len + 1, #p do
                local r = rank(p[i])
                if seen[r] then ok = false break end
                seen[r] = true; lo, hi = math.min(lo, r), math.max(hi, r)
            end
            if ok and hi - lo == len - 1 then pts = pts + len; why[#why + 1] = "run " .. len break end
        end
        return pts, table.concat(why, ", ")
    end
    local function copyS(s)
        local n = D.copy1(s)
        n.hands = { D.copy1(s.hands[1]), D.copy1(s.hands[2]) }
        n.peg = { D.copy1(s.peg[1]), D.copy1(s.peg[2]) }
        n.crib, n.pile, n.score, n.go, n.log = D.copy1(s.crib), D.copy1(s.pile), D.copy1(s.score), D.copy1(s.go), D.copy1(s.log)
        n.show = s.show and D.copy1(s.show) or nil
        return n
    end
    local function say(s, t) table.insert(s.log, 1, t) while #s.log > 3 do table.remove(s.log) end end
    local function add(s, p, pts, why)
        if pts <= 0 then return end
        s.score[p] = math.min(s.target, s.score[p] + pts)
        say(s, string.format("%s: %s (+%d)", p == 1 and "You" or "Computer", why, pts))
    end
    local function lvl() return CTX and CTX.level() or 2 end
    -- computer's discard: maximise kept hand (+/- crib) over all possible starters
    local function aiDiscard(hand, own, level)
        local best, bv = { 1, 2 }, -math.huge
        local inHand = {}
        for _, c in ipairs(hand) do inHand[c] = true end
        for i = 1, 6 do for j = i + 1, 6 do
            local keep = {}
            for k = 1, 6 do if k ~= i and k ~= j then keep[#keep + 1] = hand[k] end end
            local v
            if level == 1 then v = math.random()
            else
                local tot, n = 0, 0
                local step = level == 2 and 4 or 1
                for st = 1, 52, step do if not inHand[st] then tot = tot + scoreHand(keep, st, false); n = n + 1 end end
                v = tot / n
                local a, b = hand[i], hand[j]
                local cv = (val(a) + val(b) == 15 and 2 or 0) + (rank(a) == rank(b) and 2 or 0) + (rank(a) == 5 and 1 or 0) + (rank(b) == 5 and 1 or 0) + (math.abs(rank(a) - rank(b)) == 1 and 0.6 or 0)
                v = v + (own and cv or -cv)
            end
            if v > bv then bv, best = v, { i, j } end
        end end
        return best
    end
    local function canPlay(s, p)
        for _, c in ipairs(s.peg[p]) do if s.count + val(c) <= 31 then return true end end
        return false
    end
    local function deal(s)
        local deck = {}
        for c = 1, 52 do deck[c] = c end
        D.shuffle(deck)
        s.hands = { {}, {} }
        for i = 1, 6 do s.hands[1][i] = deck[i]; s.hands[2][i] = deck[6 + i] end
        table.sort(s.hands[1], function(a, b) return rank(a) * 4 + suit(a) < rank(b) * 4 + suit(b) end)
        s.starter = deck[13]
        s.crib, s.pile, s.count, s.go, s.peg, s.show = {}, {}, 0, {}, { {}, {} }, nil
        s.phase, s.turn = "discard", 1
        say(s, (s.dealer == 1 and "Your" or "The computer's") .. " deal — choose 2 cards for " .. (s.dealer == 1 and "your" or "its") .. " crib")
        return s
    end
    local function startShow(s)
        s.phase, s.turn = "show", 1
        local nd = 3 - s.dealer
        local lines = {}
        local function count(p, hand, crib, label)
            if s.score[1] >= s.target or s.score[2] >= s.target then return end
            local pts, why = scoreHand(hand, s.starter, crib)
            lines[#lines + 1] = { label, hand, pts, why }
            s.score[p] = math.min(s.target, s.score[p] + pts)
        end
        count(nd, s.peg.orig[nd], false, nd == 1 and "Your hand" or "Computer's hand")
        count(s.dealer, s.peg.orig[s.dealer], false, s.dealer == 1 and "Your hand" or "Computer's hand")
        count(s.dealer, s.crib, true, s.dealer == 1 and "Your crib" or "Computer's crib")
        s.show = lines
    end
    local function moves(s)
        if s.phase == "discard" then
            local out = {}
            for i = 1, 6 do for j = i + 1, 6 do out[#out + 1] = { d = { i, j } } end end
            return out
        elseif s.phase == "peg" then
            local out = {}
            for i, c in ipairs(s.peg[s.turn]) do if s.count + val(c) <= 31 then out[#out + 1] = { c = c } end end
            if #out == 0 then out[1] = { go = true } end
            return out
        elseif s.phase == "show" then return { { next = true } } end
        return {}
    end
    local function endPeg(s)
        if #s.peg[1] == 0 and #s.peg[2] == 0 then
            if s.count > 0 and s.count < 31 and s.lastP then add(s, s.lastP, 1, "last card") end
            startShow(s)
            return true
        end
    end
    local function play(s, m)
        local n = copyS(s)
        if m.next then
            n.dealer = 3 - s.dealer
            n.log = {}
            return deal(n)
        end
        if m.d then
            local keep = {}
            for k = 1, 6 do if k == m.d[1] or k == m.d[2] then n.crib[#n.crib + 1] = s.hands[1][k] else keep[#keep + 1] = s.hands[1][k] end end
            n.hands[1] = keep
            local ad = aiDiscard(s.hands[2], s.dealer == 2, lvl())
            local k2 = {}
            for k = 1, 6 do if k == ad[1] or k == ad[2] then n.crib[#n.crib + 1] = s.hands[2][k] else k2[#k2 + 1] = s.hands[2][k] end end
            n.hands[2] = k2
            n.peg = { D.copy1(keep), D.copy1(k2) }
            n.peg.orig = { D.copy1(keep), D.copy1(k2) }
            n.phase = "peg"
            n.turn = 3 - s.dealer
            n.lastP = nil
            say(n, "Starter: " .. name(s.starter))
            if rank(s.starter) == 11 then add(n, s.dealer, 2, "his heels") end
            return n
        end
        n.peg.orig = s.peg.orig
        local p, o = s.turn, 3 - s.turn
        if m.go then
            if not canPlay(n, o) then
                if n.count < 31 and n.lastP then add(n, n.lastP, 1, "go") end
                n.count, n.pile, n.go = 0, {}, {}
                n.turn = n.lastP and 3 - n.lastP or o
                if #n.peg[n.turn] == 0 then n.turn = 3 - n.turn end
            else
                n.go[p] = true
                say(n, (p == 1 and "You say" or "Computer says") .. " Go")
                n.turn = o
            end
            endPeg(n)
            return n
        end
        local c = m.c
        for i, x in ipairs(n.peg[p]) do if x == c then table.remove(n.peg[p], i) break end end
        local pts, why = pegPoints(s.pile, s.count, c)
        n.pile[#n.pile + 1] = c
        n.count = s.count + val(c)
        n.lastP = p
        say(n, string.format("%s %s → %d", p == 1 and "You play" or "Computer plays", name(c), n.count))
        add(n, p, pts, why)
        if n.count == 31 then
            n.count, n.pile, n.go = 0, {}, {}
            n.turn = o
        elseif not n.go[o] then n.turn = o end
        if #n.peg[n.turn] == 0 and #n.peg[3 - n.turn] > 0 then n.turn = 3 - n.turn end
        endPeg(n)
        return n
    end
    local function over(s)
        if s.score[1] >= s.target then return 1 end
        if s.score[2] >= s.target then return 2 end
    end
    local function ai(s, level)
        local ms = moves(s)
        if s.phase == "discard" then return { d = aiDiscard(s.hands[s.turn], s.dealer == s.turn, level) } end
        if #ms == 1 or s.phase ~= "peg" then return ms[1] end
        if level == 1 then return ms[math.random(#ms)] end
        local best, bv = ms[1], -math.huge
        for _, m in ipairs(ms) do
            local c = m.c
            local pts = pegPoints(s.pile, s.count, c)
            local n = s.count + val(c)
            local v = pts * 10
            if n == 5 or n == 21 then v = v - 6 end
            if n < 15 and n + 10 == 15 then v = v - 4 end
            if n ~= 31 then
                -- opponent pairing us is likely with high cards; keep fives
                if rank(c) == 5 then v = v - 3 end
                if level == 3 and n < 31 then v = v - (#s.pile > 0 and math.abs(rank(c) - rank(s.pile[#s.pile])) <= 2 and 2 or 0) end
            end
            v = v + val(c) * 0.15 + math.random() * 0.3
            if v > bv then bv, best = v, m end
        end
        return best
    end
    local function okState(s)
        local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
        local function okCards(t, n)
            if type(t) ~= "table" or (n and #t ~= n) then return false end
            for _, c in ipairs(t) do if not okn(c, 1, 52) then return false end end
            return true
        end
        if type(s) ~= "table" or type(s.score) ~= "table" or (s.target ~= 121 and s.target ~= 61) then return false end
        if not okn(s.score[1], 0, s.target) or not okn(s.score[2], 0, s.target) then return false end
        if not okn(s.dealer, 1, 2) or not okn(s.turn, 1, 2) or not okn(s.count, 0, 31) or not okn(s.starter, 1, 52) then return false end
        if s.lastP ~= nil and not okn(s.lastP, 1, 2) then return false end
        if type(s.log) ~= "table" or type(s.go) ~= "table" or type(s.hands) ~= "table" or type(s.peg) ~= "table" then return false end
        for _, t in ipairs(s.log) do if type(t) ~= "string" then return false end end
        if not okCards(s.crib) or not okCards(s.pile) or not okCards(s.peg[1]) or not okCards(s.peg[2]) then return false end
        if s.phase == "discard" then
            if not okCards(s.hands[1], 6) or not okCards(s.hands[2], 6) then return false end
        elseif s.phase == "peg" or s.phase == "show" then
            if not okCards(s.hands[1]) or not okCards(s.hands[2]) or type(s.peg.orig) ~= "table" then return false end
            if not okCards(s.peg.orig[1], 4) or not okCards(s.peg.orig[2], 4) then return false end
        else return false end
        if s.show ~= nil then
            if type(s.show) ~= "table" then return false end
            for _, l in ipairs(s.show) do
                if type(l) ~= "table" or type(l[1]) ~= "string" or not okCards(l[2], 4) or type(l[3]) ~= "number" or type(l[4]) ~= "string" then return false end
            end
        end
        return true
    end
    local sel = {}
    local function geo(w, h)
        local cw = math.floor(math.min(w / 6.4, h / 5.4))
        local ch = math.floor(cw * 1.4)
        return cw, ch
    end
    -- a damaged save must not lock the app: drop a saved game that isn't a real position, reset a bad
    -- mode or strength and keep the readable score counts (ktduel trusts all of these)
    do
        local st = K.settings("cribbage")
        for _, k in ipairs{ "mode", "level" } do local v = st:readSetting(k) if v ~= nil and v ~= 1 and v ~= 2 and v ~= 3 then st:delSetting(k) end end
        for _, k in ipairs{ "score_cpu", "score_2p" } do
            local sc = st:readSetting(k)
            if sc ~= nil then
                if type(sc) ~= "table" then sc = {} end
                for i = 1, 3 do if type(sc[i]) ~= "number" or sc[i] < 0 then sc[i] = 0 end end
                st:saveSetting(k, sc)
            end
        end
        local sv = st:readSetting("game")
        if sv ~= nil then
            local ok, good = pcall(okState, type(sv) == "table" and sv.S)
            if not (ok and good) then st:delSetting("game") end
        end
        pcall(st.flush, st)
    end
    D.run{
        app = "cribbage", title = "Cribbage", color = K.C.felt, on_close = on_close, square = false, single_mode = true, version = 1,
        names = { "You", "Computer" }, ai = ai, max_plies = 4000,
        options = { { key = "target", label = "Game to", choices = { "121 (full game)", "61 (short game)" }, values = { 121, 61 }, default = 1 } },
        rules = "Six cards each. Both put two cards face down into the dealer's CRIB. A starter card is cut (a Jack gives the dealer 2: 'his heels').\n\nPEGGING: take turns playing a card, adding to a running count that may not pass 31. Score 2 for making 15 or 31, 2 for a pair (6 for three, 12 for four of a kind), and the length of any run among the last cards played. If you can't play, say Go: your opponent keeps playing, and the last player to play scores 1 (2 at exactly 31). Then the count restarts.\n\nTHE SHOW: each hand counts with the starter — 2 per combination making 15, 2 per pair, runs, flush (4 in hand, or 5 with the starter), and 1 for the Jack of the starter's suit ('nobs'). The non-dealer counts first, then the dealer, then the dealer's crib.\n\nFirst to 121 wins. Tap two cards and 'Send to crib'; during pegging just tap a card; tap the board to continue after the show.",
        new = function(opt, ctx)
            CTX = ctx
            sel = {}
            local s = { score = { 0, 0 }, target = opt.target, dealer = math.random(2), log = {}, hands = { {}, {} }, peg = { {}, {} }, crib = {}, pile = {}, go = {}, count = 0 }
            return deal(s)
        end,
        moves = moves, play = play, over = over,
        status = function(s)
            if s.phase == "discard" then return "pick 2 for the crib" end
            if s.phase == "show" then return "the show — tap to continue" end
            if s.turn == 1 and not canPlay(s, 1) then return "count " .. s.count .. " — tap to say Go" end
            return "count " .. s.count
        end,
        result_text = function(s, r) return r == 1 and string.format("You win %d–%d! ★", s.score[1], s.score[2]) or string.format("The computer wins %d–%d", s.score[2], s.score[1]) end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            CTX = ctx
            local cw, ch = geo(w, h)
            K.fill(bb, x, y, w, h, K.C.felt)
            local fs = math.floor(cw * 0.22)
            -- score bars
            for p = 1, 2 do
                local by = y + 8 + (p - 1) * fs * 1.5
                K.drawTextL(bb, (p == 1 and "You " or "CPU ") .. s.score[p], fs, x + 12, by, K.WHITE, true)
                local bx, bw = x + fs * 4.5, w - fs * 4.5 - 16
                K.rrect(bb, bx, by + 4, bw, fs * 0.9, K.C.lbrown, 6)
                K.rrect(bb, bx, by + 4, math.max(6, bw * s.score[p] / s.target), fs * 0.9, p == 1 and K.C.blue or K.C.red, 6)
            end
            local top = y + 16 + fs * 3
            -- computer's hand (face down)
            local ah = s.phase == "discard" and s.hands[2] or s.peg[2]
            for i = 1, #ah do K.card(bb, x + 12 + (i - 1) * cw * 0.45, top, cw * 0.8, ch * 0.8, 1, 1, false) end
            K.drawTextL(bb, s.dealer == 2 and "dealer" or "", fs, x + 12 + 6 * cw * 0.45 + cw * 0.5, top + 10, K.C.lyellow, true)
            -- starter and crib
            local mx = x + w - cw * 2.3
            K.card(bb, mx, top, cw * 0.8, ch * 0.8, rank(s.starter), suit(s.starter), s.phase ~= "discard")
            if #s.crib > 0 then K.card(bb, mx + cw * 1.0, top, cw * 0.8, ch * 0.8, 1, 1, false) end
            K.drawTextL(bb, "starter", math.floor(fs * 0.8), mx, top + ch * 0.8 + 2, K.WHITE)
            K.drawTextL(bb, "crib (" .. (s.dealer == 1 and "yours" or "CPU") .. ")", math.floor(fs * 0.8), mx + cw * 0.9, top + ch * 0.8 + 2, K.WHITE)
            -- middle: pegging pile or the show
            local my = top + ch * 0.8 + fs * 2
            if s.phase == "show" and s.show then
                local ly = my
                for _, l in ipairs(s.show) do
                    K.drawTextL(bb, string.format("%s: %d", l[1], l[3]), fs, x + 12, ly, K.C.lyellow, true)
                    for i, c in ipairs(l[2]) do K.card(bb, x + 12 + (i - 1) * cw * 0.55, ly + fs * 1.3, cw * 0.6, ch * 0.45, rank(c), suit(c), true) end
                    K.drawWrapped(bb, l[4], math.floor(fs * 0.85), x + 12 + 4.6 * cw * 0.55, ly + fs * 1.4, w - 30 - 4.6 * cw * 0.55, K.WHITE)
                    ly = ly + fs * 1.4 + ch * 0.45 + 10
                end
            else
                for i, c in ipairs(s.pile) do K.card(bb, x + 12 + (i - 1) * cw * 0.5, my, cw * 0.8, ch * 0.8, rank(c), suit(c), true) end
                K.drawTextL(bb, s.phase == "peg" and ("count " .. s.count) or "", math.floor(fs * 1.4), x + w - cw * 2, my + ch * 0.25, K.C.yellow, true)
                local ly = my + ch * 0.8 + 12
                for i, t in ipairs(s.log) do K.drawTextL(bb, t, math.floor(fs * (i == 1 and 0.95 or 0.8)), x + 12, ly, i == 1 and K.WHITE or K.C.lgreen, i == 1); ly = ly + fs * 1.2 end
            end
            -- your hand
            local hy = y + h - ch - 10
            local hand = s.phase == "discard" and s.hands[1] or s.peg[1]
            if s.phase == "show" then hand = {} end
            local playable = {}
            if s.phase == "peg" and s.turn == 1 then for _, c in ipairs(hand) do if s.count + val(c) <= 31 then playable[c] = true end end end
            for i, c in ipairs(hand) do
                local cx = x + 12 + (i - 1) * (cw + 8)
                local lift = (s.phase == "discard" and sel[i]) and ch * 0.18 or 0
                K.card(bb, cx, hy - lift, cw, ch, rank(c), suit(c), true, (s.phase == "discard" and sel[i]) or playable[c])
            end
            if s.dealer == 1 then K.drawTextL(bb, "you deal", fs, x + 12, hy - fs * 1.4, K.C.lyellow, true) end
            if s.phase == "discard" then
                local n = (sel[1] and 1 or 0) for i = 2, 6 do if sel[i] then n = n + 1 end end
                local bx, by2, bw, bh = x + w - cw * 2.9, hy - fs * 2.6, cw * 2.8, fs * 2
                K.rrect(bb, bx, by2, bw, bh, n == 2 and K.C.yellow or K.LIGHT, 10)
                K.drawText(bb, "Send to crib ▶", fs, bx, by2, bw, bh, K.BLACK, true)
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cw, ch = geo(w, h)
            local fs = math.floor(cw * 0.22)
            local hy = h - ch - 10
            if s.turn ~= 1 then return end
            if s.phase == "show" then return { next = true } end
            if s.phase == "discard" then
                local bx, by2, bw, bh = w - cw * 2.9, hy - fs * 2.6, cw * 2.8, fs * 2
                if tx >= bx and tx <= bx + bw and ty >= by2 and ty <= by2 + bh then
                    local pick = {}
                    for i = 1, 6 do if sel[i] then pick[#pick + 1] = i end end
                    if #pick == 2 then sel = {} return { d = pick } end
                    return
                end
                if ty >= hy - ch * 0.2 then
                    local i = math.floor((tx - 12) / (cw + 8)) + 1
                    if i >= 1 and i <= 6 then
                        local n = 0 for k = 1, 6 do if sel[k] then n = n + 1 end end
                        if sel[i] then sel[i] = nil elseif n < 2 then sel[i] = true end
                        return true
                    end
                end
                return
            end
            if s.phase == "peg" then
                if not canPlay(s, 1) then return { go = true } end
                if ty >= hy then
                    local i = math.floor((tx - 12) / (cw + 8)) + 1
                    local c = s.peg[1][i]
                    if c and s.count + val(c) <= 31 then return { c = c } end
                end
            end
        end,
    }
end
