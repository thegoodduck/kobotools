-- Canasta: classic two-player Canasta against the computer: melds, wild cards, frozen piles, canastas, to 5000
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    K.seed()
    local st = K.settings("canasta")
    local stats = st:readSetting("stats") or { won = 0, lost = 0 }
    local RANKS = { [0] = "Jk", "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local ORDER = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 1, 2, 0 }
    local S, sel, msg, summary, first, busy, turns
    local G

    local function cardName(c)
        if c.r == 0 then return "joker" end
        return RANKS[c.r] .. K.SUITS[c.s]
    end
    local function groups()
        local by = {}
        for _, c in ipairs(S.hands[1]) do by[c.r] = by[c.r] or {}; table.insert(by[c.r], c) end
        local out = {}
        for _, r in ipairs(ORDER) do if by[r] then out[#out + 1] = { r = r, cards = by[r] } end end
        return out
    end
    local function selected()
        local cards, kinds = {}, 0
        for _, g in ipairs(groups()) do
            local n = math.min(sel[g.r] or 0, #g.cards)
            if n > 0 then kinds = kinds + 1 end
            for i = 1, n do cards[#cards + 1] = g.cards[i] end
        end
        return cards, kinds
    end
    local function status()
        G.set(string.format("You %d · Computer %d · first to %d", S.scores[1], S.scores[2], R.GOAL))
    end
    local function newHand()
        S = R.newHand(S and S.scores or { 0, 0 }, first)
        first = 3 - (first or 1)
        sel, summary, turns = {}, nil, 0
        local r3 = #S.red3[1]
        msg = (S.turn == 1 and "Your turn." or "The computer starts.") .. (r3 > 0 and (" You were dealt " .. r3 .. " red three" .. (r3 > 1 and "s" or "") .. ": laid and replaced.") or "")
    end
    local function newGame()
        S = nil
        newHand()
    end

    -- ---------------------------------------------------------------- end of a hand
    local function endHand(out)
        local res = R.score(S, out)
        for p = 1, 2 do S.scores[p] = S.scores[p] + res[p].total end
        local over = S.scores[1] >= R.GOAL or S.scores[2] >= R.GOAL
        if over and S.scores[1] ~= S.scores[2] then
            if S.scores[1] > S.scores[2] then stats.won = stats.won + 1 else stats.lost = stats.lost + 1 end
            st:saveSetting("stats", stats); st:flush()
        end
        summary = { res = res, out = out, over = over }
        sel = {}
        status()
        G.redraw(true)
    end

    -- ---------------------------------------------------------------- the computer
    local function describePlan(plan)
        local parts = {}
        for r, g in pairs(plan) do
            if #g.nat + #g.wild > 0 then
                parts[#parts + 1] = RANKS[r] .. "×" .. #g.nat .. (#g.wild > 0 and ("+" .. #g.wild .. "★") or "")
            end
        end
        table.sort(parts)
        return table.concat(parts, ", ")
    end
    local function cpuTurn()
        if not S or S.turn ~= 2 or summary then busy = false return end
        local how, plan = R.aiDraw(S, 2)
        local said = {}
        if how == "pile" then
            local n = #S.pile
            local ok = R.takePile(S, 2, plan)
            if ok then said[#said + 1] = "took the pile (" .. n .. " cards)"
            else how = "stock" end
        end
        if how ~= "pile" then
            local n, r3 = R.draw(S, 2)
            if not n then busy = false; msg = "The stock is empty: the hand is over."; return endHand(nil) end
            said[#said + 1] = "drew " .. n .. ((r3 or 0) > 0 and (" (and laid " .. r3 .. " red three" .. (r3 > 1 and "s" or "") .. ")") or "")
        end
        local mp = R.aiMeld(S, 2)
        if mp then
            local ok, _, o = R.meld(S, 2, mp)
            if ok then
                said[#said + 1] = "melded " .. describePlan(mp)
                if o == "out" then busy = false; msg = "The computer " .. table.concat(said, ", ") .. " and went out."; return endHand(2) end
            end
        end
        local i = R.aiDiscard(S, 2)
        local c = S.hands[2][i]
        local ok, _, o = R.discard(S, 2, i)
        if ok then said[#said + 1] = "threw " .. cardName(c) end
        busy = false
        msg = "The computer " .. table.concat(said, ", ") .. "."
        if o == "out" then msg = msg .. " It went out!"; return endHand(2) end
        turns = turns + 1
        G.redraw(turns % 8 == 0)
    end
    local function startCpu()
        busy = true
        G.redraw()
        UIManager:scheduleIn(1, cpuTurn)
    end

    -- ---------------------------------------------------------------- your moves
    local function afterYourMove(o)
        sel = {}
        if o == "out" then msg = "You went out!"; return endHand(1) end
        if S.turn == 2 then return startCpu() end
        G.redraw()
    end
    local function drawStock()
        if S.turn ~= 1 or S.phase ~= "draw" then return end
        local n, r3 = R.draw(S, 1)
        if not n then msg = "The stock is empty: the hand is over."; return endHand(nil) end
        msg = "You drew " .. n .. "." .. ((r3 or 0) > 0 and (" A red three — laid and replaced.") or "") .. " Now meld, then discard one card."
        sel = {}
        G.redraw()
    end
    local function takePile()
        if S.turn ~= 1 then return end
        if S.phase ~= "draw" then msg = "You have already drawn: now meld and discard."; return G.redraw() end
        local top = R.pileTop(S)
        if not top then msg = "The pile is empty: tap the stock."; return G.redraw() end
        local plan, err = R.planFrom(S, 1, (selected()), top)
        if not plan then msg = err == "pick" and "Select natural cards to go with the top card." or err; return G.redraw() end
        local ok, err2, n = R.takePile(S, 1, plan)
        if not ok then msg = err2; return G.redraw() end
        msg = "You took the pile: " .. n .. " cards. Meld more if you like, then discard."
        sel = {}
        G.redraw()
    end
    local function doMeld(target)
        if S.turn ~= 1 or summary then return end
        if S.phase ~= "play" then msg = "Draw first: tap the stock (or take the pile)."; return G.redraw() end
        local cards = selected()
        if #cards == 0 then msg = "Select cards first: tap a stack in your hand."; return G.redraw() end
        local plan, err = R.planFrom(S, 1, cards, nil, target)
        if not plan and err == "pick" then
            local opts, rs = {}, {}
            for _, r in ipairs(ORDER) do
                local m = S.melds[1][r]
                if m then
                    local _, w = R.meldInfo(m, r)
                    if w < 3 and r ~= 3 then opts[#opts + 1] = RANKS[r] .. "  (" .. #m .. " cards)"; rs[#rs + 1] = r end
                end
            end
            if #rs == 0 then msg = "Wild cards need natural cards to meld with."; return G.redraw() end
            if #rs == 1 then return doMeld(rs[1]) end
            return K.choose("Add the wild cards to…", opts, function(i) doMeld(rs[i]) end)
        end
        if not plan then msg = err; return G.redraw() end
        local ok, err2, o = R.meld(S, 1, plan)
        if not ok then msg = err2; return G.redraw() end
        local n = R.canastas(S, 1)
        msg = "Melded " .. describePlan(plan) .. "." .. (n > 0 and (" Canastas: " .. n .. ".") or "")
        afterYourMove(o)
    end
    local function doDiscard()
        if S.turn ~= 1 or summary then return end
        if S.phase ~= "play" then msg = "Draw first: tap the stock (or take the pile)."; return G.redraw() end
        local cards, kinds = selected()
        if kinds ~= 1 then msg = kinds == 0 and "Tap a stack to choose the card to throw, then Discard." or "Select just one kind of card to discard."; return G.redraw() end
        local c = cards[1]
        local idx
        for i, d in ipairs(S.hands[1]) do if d == c then idx = i break end end
        local ok, err, o = R.discard(S, 1, idx)
        if not ok then msg = err; return G.redraw() end
        msg = "You threw " .. cardName(c) .. (R.isWild(c) and " — the pile is frozen." or (R.isBlack3(c) and " — it blocks the pile for one turn." or "."))
        afterYourMove(o)
    end

    -- ---------------------------------------------------------------- layout & painting
    local function geo(w)
        local L = {}
        L.chipW, L.chipH = 76, 112
        L.cardW, L.cardH = 120, 168
        L.stockX, L.pileX, L.midY = 10, 150, 176
        L.cpuChipY, L.myLabelY, L.myChipY = 40, 392, 430
        L.slotW = math.floor(w / 7)
        L.handW, L.handH = L.slotW - 10, 232
        L.handY = { 566, 818 }
        return L
    end
    local GREY = K.rgb(0xD4, 0xD4, 0xD4)
    local function chip(bb, x, y, L, r, m)
        local nat, wild = R.meldInfo(m, r)
        local can = #m >= 7
        local fillc, bord, t = K.WHITE, K.BLACK, 2
        if can then
            if wild == 0 then fillc, bord, t = K.C.lred, K.C.red, 5 else fillc, bord, t = GREY, K.BLACK, 5 end
        end
        K.rbox(bb, x, y, L.chipW, L.chipH, fillc, bord, t, 10)
        K.drawText(bb, RANKS[r], 34, x, y + 4, L.chipW, 40, K.BLACK, true)
        K.drawText(bb, "×" .. #m, 28, x, y + 42, L.chipW, 34, K.BLACK, true)
        local foot = can and (wild == 0 and "500" or "300") or (wild > 0 and ("★" .. wild) or "")
        if can and wild > 0 then foot = "★" .. wild .. " 300" end
        if foot ~= "" then K.drawText(bb, foot, 20, x, y + 78, L.chipW, 28, can and wild == 0 and K.C.red or K.BLACK, true) end
        return nat
    end
    local function chips(bb, x, y, w, L, p)
        local i = 0
        local hit = {}
        for _, r in ipairs(ORDER) do
            local m = S.melds[p][r]
            if m then
                local cx = x + i * (L.chipW + 7)
                chip(bb, cx, y, L, r, m)
                hit[#hit + 1] = { r = r, x = cx }
                i = i + 1
            end
        end
        return hit
    end
    local function red3Text(p)
        local t = {}
        for _, c in ipairs(S.red3[p]) do t[#t + 1] = K.SUITS[c.s] .. "3" end
        if #t == 0 then return "" end
        return "  ·  red 3s: " .. table.concat(t, " ")
    end
    local function paintSummary(bb, x, y, w, h)
        local res = summary.res
        K.rbox(bb, x + 40, y + 120, w - 80, 760, K.WHITE, K.BLACK, 4, 20)
        local title = summary.out == 1 and "You went out!" or (summary.out == 2 and "The computer went out." or "The stock ran out.")
        K.drawText(bb, title, 40, x, y + 140, w, 60, K.BLACK, true)
        local rows = {
            { "Canastas", "canasta" }, { "Red threes", "red3" }, { "Going out", "out" },
            { "Cards melded", "melded" }, { "Left in hand", "hand" }, { "This hand", "total" },
        }
        local c1, c2, c3 = x + 80, x + w - 420, x + w - 230
        K.drawText(bb, "You", 30, c2, y + 220, 170, 44, K.BLACK, true)
        K.drawText(bb, "Computer", 30, c3, y + 220, 190, 44, K.BLACK, true)
        local yy = y + 280
        for _, rw in ipairs(rows) do
            local bold = rw[2] == "total"
            if bold then K.fill(bb, x + 70, yy - 6, w - 140, 3, K.BLACK) end
            K.drawTextL(bb, rw[1], 30, c1, yy, K.BLACK, bold)
            K.drawText(bb, tostring(res[1][rw[2]]), 30, c2, yy, 170, 40, K.BLACK, bold)
            K.drawText(bb, tostring(res[2][rw[2]]), 30, c3, yy, 190, 40, K.BLACK, bold)
            yy = yy + 58
        end
        K.fill(bb, x + 70, yy - 6, w - 140, 3, K.BLACK)
        K.drawTextL(bb, "Game total", 32, c1, yy + 4, K.BLACK, true)
        K.drawText(bb, tostring(S.scores[1]), 32, c2, yy + 4, 170, 44, K.BLACK, true)
        K.drawText(bb, tostring(S.scores[2]), 32, c3, yy + 4, 190, 44, K.BLACK, true)
        yy = yy + 90
        local foot
        if summary.over then
            foot = S.scores[1] > S.scores[2] and "★  You win the game!  ★" or (S.scores[1] < S.scores[2] and "The computer wins the game." or "A tie!")
            K.drawText(bb, foot, 36, x, yy, w, 50, S.scores[1] > S.scores[2] and K.C.green or K.BLACK, true)
            K.drawText(bb, string.format("Games: you %d · computer %d  —  tap for a new game", stats.won, stats.lost), 26, x, yy + 64, w, 40, K.BLACK)
        else
            K.drawText(bb, "Tap anywhere for the next hand", 30, x, yy + 20, w, 44, K.BLACK)
        end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        if not S then return end
        local L = geo(w)
        if summary then return paintSummary(bb, x, y, w, h) end
        -- the computer
        K.drawTextL(bb, string.format("Computer: %d cards%s%s", #S.hands[2], red3Text(2), busy and "  ·  thinking…" or ""), 26, x + 10, y + 2, K.WHITE, true)
        chips(bb, x + 10, y + L.cpuChipY, w, L, 2)
        -- stock and pile
        local sy = y + L.midY
        if #S.stock > 0 then K.card(bb, x + L.stockX, sy, L.cardW, L.cardH, 1, 1, false)
        else K.rbox(bb, x + L.stockX, sy, L.cardW, L.cardH, nil, K.WHITE, 2, 12) end
        K.drawText(bb, #S.stock .. " left", 22, x + L.stockX, sy + L.cardH + 2, L.cardW, 30, K.WHITE)
        local top = R.pileTop(S)
        local px = x + L.pileX
        if top then
            if top.r == 0 then
                K.rbox(bb, px, sy, L.cardW, L.cardH, K.WHITE, K.BLACK, 2, 15)
                K.drawText(bb, "★", 60, px, sy, L.cardW, L.cardH - 30, K.C.purple, true)
                K.drawText(bb, "JOKER", 20, px, sy + L.cardH - 40, L.cardW, 30, K.C.purple, true)
            else K.card(bb, px, sy, L.cardW, L.cardH, top.r, top.s, true) end
            if S.frozen then K.border(bb, px - 6, sy - 6, L.cardW + 12, L.cardH + 12, 5, K.C.lblue, 18) end
        else K.rbox(bb, px, sy, L.cardW, L.cardH, nil, K.WHITE, 2, 12) end
        K.drawText(bb, #S.pile .. (S.frozen and " · frozen" or " in pile"), 22, px - 10, sy + L.cardH + 2, L.cardW + 20, 30, S.frozen and K.C.lblue or K.WHITE, S.frozen)
        -- messages
        local tx, tw = x + 290, w - 300
        local yy = sy
        local function line(t, col, px2) yy = yy + K.drawWrapped(bb, t, px2 or 26, tx, yy, tw, col or K.WHITE, false) + 6 end
        if not R.hasMelded(S, 1) then line("Your first meld: " .. R.minMeld(S.scores[1]) .. " points or more", K.C.lyellow)
        else
            local n = R.canastas(S, 1)
            line(string.format("Canastas: you %d · computer %d  (%d to go out)", n, (R.canastas(S, 2)), R.NEED_CANASTAS), K.C.lyellow)
        end
        line(msg or "", K.WHITE)
        if S.turn == 1 and not busy then
            if S.phase == "draw" then line("Tap the stock to draw 2, or select cards that meld with the top card and tap the pile.", K.C.lgreen, 22)
            else line("Select cards → Meld (tap a meld below to add wild cards to it). Then select one card → Discard.", K.C.lgreen, 22) end
        end
        -- your melds
        K.drawTextL(bb, "Your melds" .. red3Text(1), 26, x + 10, y + L.myLabelY, K.WHITE, true)
        chips(bb, x + 10, y + L.myChipY, w, L, 1)
        -- your hand, grouped by rank
        for i, g in ipairs(groups()) do
            local row = i <= 7 and 1 or 2
            local col = (i - 1) % 7
            local cx, cy = x + col * L.slotW + 5, y + L.handY[row]
            local n = math.min(sel[g.r] or 0, #g.cards)
            local on = n > 0
            K.rbox(bb, cx, cy, L.handW, L.handH, on and K.C.lyellow or K.WHITE, on and K.C.orange or K.BLACK, on and 6 or 2, 14)
            local wild = g.r == 0 or g.r == 2
            local lab = RANKS[g.r]
            K.drawTextL(bb, lab, 40, cx + 10, cy + 6, g.r == 0 and K.C.purple or K.BLACK, true)
            if wild then K.drawTextL(bb, "wild", 20, cx + 12, cy + 56, K.C.purple, true) end
            -- suits, coloured
            local sx, sy2 = cx + 10, cy + (wild and 84 or 60)
            for _, c in ipairs(g.cards) do
                if c.r ~= 0 then
                    if sx > cx + L.handW - 30 then sx, sy2 = cx + 10, sy2 + 30 end
                    sx = sx + K.drawTextL(bb, K.SUITS[c.s], 26, sx, sy2, K.suitColor(c.s), true) + 2
                end
            end
            if g.r == 0 then K.drawText(bb, "★", 54, cx, cy + 60, L.handW, 80, K.C.purple, true) end
            if #g.cards > 1 then K.drawText(bb, "×" .. #g.cards, 40, cx, cy + 130, L.handW, 56, K.BLACK, true) end
            if on then
                K.drawText(bb, n == #g.cards and "✓" or ("✓ " .. n), 30, cx, cy + L.handH - 48, L.handW, 40, K.C.orange, true)
            end
        end
    end
    local function tap(tx, ty)
        if not S or busy then return end
        if summary then
            if summary.over then newGame() else newHand() end
            status()
            G.redraw(true)
            if S.turn == 2 then startCpu() end
            return
        end
        if S.turn ~= 1 then return end
        local L = geo(G.bw)
        -- stock / pile
        if ty >= L.midY and ty <= L.midY + L.cardH + 30 then
            if tx >= L.stockX and tx < L.stockX + L.cardW then return drawStock() end
            if tx >= L.pileX - 10 and tx < L.pileX + L.cardW + 10 then return takePile() end
        end
        -- your melds: add the selection there
        if ty >= L.myChipY and ty <= L.myChipY + L.chipH then
            local i = math.floor((tx - 10) / (L.chipW + 7))
            local k = 0
            for _, r in ipairs(ORDER) do
                if S.melds[1][r] then
                    if k == i then return doMeld(r) end
                    k = k + 1
                end
            end
            return
        end
        -- hand
        for row = 1, 2 do
            if ty >= L.handY[row] and ty <= L.handY[row] + L.handH then
                local i = (row - 1) * 7 + math.floor(tx / L.slotW) + 1
                local g = groups()[i]
                if not g then return end
                local n = sel[g.r] or 0
                if g.r == 0 or g.r == 2 then sel[g.r] = (n + 1) % (#g.cards + 1)
                else sel[g.r] = n > 0 and 0 or #g.cards end
                return G.redraw()
            end
        end
    end

    -- ---------------------------------------------------------------- saving
    local function packMelds(m)
        local t = {}
        for r, cs in pairs(m) do t[#t + 1] = { r = r, cards = cs } end
        return t
    end
    local function unpackMelds(t)
        local m = {}
        for _, e in ipairs(t or {}) do if type(e.cards) == "table" then m[e.r] = e.cards end end
        return m
    end
    G = K.game{ title = "Canasta", color = K.C.felt, paint = paint, tap = tap, on_close = on_close,
        keep = { app = "canasta",
            get = function()
                if busy or not S then return false end
                return { stock = S.stock, pile = S.pile, frozen = S.frozen, hands = S.hands, red3 = S.red3, scores = S.scores,
                    turn = S.turn, phase = S.phase, wasMelded = S.wasMelded, first = first, msg = msg,
                    melds = { packMelds(S.melds[1]), packMelds(S.melds[2]) },
                    summary = summary }
            end,
            set = function(t)
                if type(t.hands) ~= "table" or type(t.stock) ~= "table" or type(t.melds) ~= "table" or type(t.scores) ~= "table" then return false end
                S = { stock = t.stock, pile = t.pile or {}, frozen = t.frozen and true or false, hands = t.hands, red3 = t.red3 or { {}, {} },
                    scores = t.scores, turn = t.turn == 2 and 2 or 1, phase = t.phase == "play" and "play" or "draw",
                    wasMelded = t.wasMelded or { false, false }, melds = { unpackMelds(t.melds[1]), unpackMelds(t.melds[2]) } }
                for p = 1, 2 do S.hands[p] = S.hands[p] or {}; R.sortHand(S.hands[p]) end
                first, msg, summary, sel, turns = t.first or 1, t.msg, t.summary, {}, 0
            end },
        rows = { {
            { text = "Meld", callback = function() if S and not busy then doMeld() end end },
            { text = "Discard", callback = function() if S and not busy then doDiscard() end end },
            { text = "Clear", callback = function() if S and not busy then sel = {}; G.redraw() end end },
            { text = "New game", callback = function()
                if busy then return end
                K.confirm("Start a new game? This one will be lost.", function()
                    newGame(); status(); G.redraw(true)
                    if S.turn == 2 then startCpu() end
                end)
            end },
        } } }
    if not S then newGame() end
    status()
    G.show()
    if S.turn == 2 and not summary then startCpu() end
end
