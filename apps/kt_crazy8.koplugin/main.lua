-- Crazy Eights: Shed your cards by matching suit or rank; eights are wild. vs 1–3 CPUs
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.crazy8 = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("crazy8")
    local wins = st:readSetting("wins", 0)
    local hands, pile, deckc, turn, suit, nplayers, msg, G
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local SUITN = { "Spades ♠", "Hearts ♥", "Diamonds ♦", "Clubs ♣" }
    local function setup(n)
        nplayers = n or nplayers or 2
        deckc = {}
        for s = 1, 4 do for r = 1, 13 do deckc[#deckc + 1] = { r = r, s = s } end end
        K.shuffle(deckc)
        hands = {}
        for p = 1, nplayers do hands[p] = {} for _ = 1, 7 do hands[p][#hands[p] + 1] = table.remove(deckc) end end
        repeat pile = { table.remove(deckc) } until pile[1].r ~= 8 or #deckc == 0
        suit = pile[1].s
        turn = 1
        msg = "Your turn"
    end
    local function draw(p)
        if #deckc == 0 then
            local top = table.remove(pile)
            deckc = K.shuffle(pile); pile = { top }
        end
        local c = table.remove(deckc)
        if c then hands[p][#hands[p] + 1] = c end
        return c
    end
    local function playable(c) local t = pile[#pile]; return c.r == 8 or c.s == suit or c.r == t.r end
    local function sortHand() table.sort(hands[1], function(a, b) if a.s ~= b.s then return a.s < b.s end return a.r < b.r end) end
    local nextTurn
    local function finish(p)
        if #hands[p] == 0 then
            if p == 1 then wins = wins + 1; st:saveSetting("wins", wins); st:flush(); K.info("You win! 🎉 (" .. wins .. " wins)") else K.info("CPU " .. (p - 1) .. " wins.") end
            msg = "Game over – tap New"
            turn = 0
            return true
        end
    end
    local function cpu(p)
        local h = hands[p]
        local idx
        for i, c in ipairs(h) do if playable(c) and c.r ~= 8 then idx = i; break end end
        if not idx then for i, c in ipairs(h) do if playable(c) then idx = i; break end end end
        if not idx then
            local c = draw(p)
            if c and playable(c) then idx = #h end
        end
        if idx then
            local c = table.remove(h, idx)
            pile[#pile + 1] = c
            suit = c.s
            if c.r == 8 then
                local cnt = { 0, 0, 0, 0 } for _, x in ipairs(h) do cnt[x.s] = cnt[x.s] + 1 end
                local best = 1 for s = 2, 4 do if cnt[s] > cnt[best] then best = s end end
                suit = best
                msg = "CPU " .. (p - 1) .. " plays an 8 → " .. SUITN[suit]
            else msg = "CPU " .. (p - 1) .. " plays " .. RN[c.r] .. K.SUITS[c.s] end
        else msg = "CPU " .. (p - 1) .. " draws and passes" end
        if finish(p) then return end
        nextTurn()
    end
    nextTurn = function()
        turn = turn % nplayers + 1
        G.redraw()
        if turn ~= 1 then require("ui/uimanager"):scheduleIn(1, function() if turn > 1 then cpu(turn) end end) end
    end
    local function layoutHand(w)
        local n = #hands[1]
        local cw = math.min(130, math.floor(w / 6))
        local step = n > 1 and math.min(cw + 6, math.floor((w - cw) / (n - 1))) or cw
        return cw, step
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.felt)
        for p = 2, nplayers do
            K.drawText(bb, "CPU " .. (p - 1) .. ": " .. #hands[p] .. " cards" .. (turn == p and " ◀" or ""), 30, x + (p - 2) * math.floor(w / (nplayers - 1)), y + 10, math.floor(w / (nplayers - 1)), 50, K.WHITE, true)
        end
        local cw = 170
        K.card(bb, x + math.floor(w / 2) - cw - 30, y + 120, cw, math.floor(cw * 1.4), 1, 1, false)
        K.drawText(bb, #deckc .. " in deck — tap to draw", 24, x + math.floor(w / 2) - cw - 60, y + 130 + math.floor(cw * 1.4), cw + 60, 36, K.WHITE)
        local t = pile[#pile]
        K.card(bb, x + math.floor(w / 2) + 30, y + 120, cw, math.floor(cw * 1.4), t.r, t.s, true)
        K.drawText(bb, "Suit: " .. SUITN[suit], 30, x + math.floor(w / 2), y + 130 + math.floor(cw * 1.4), math.floor(w / 2), 40, K.C.lyellow, true)
        K.drawText(bb, msg or "", 32, x, y + 450, w, 50, K.WHITE, true)
        local hcw, step = layoutHand(w)
        local hy = y + h - math.floor(hcw * 1.4) - 20
        for i, c in ipairs(hands[1]) do
            K.card(bb, x + (i - 1) * step, hy - ((turn == 1 and playable(c)) and 30 or 0), hcw, math.floor(hcw * 1.4), c.r, c.s, true)
        end
    end
    local function tap(tx, ty)
        if turn ~= 1 then return end
        local cw = 170
        if ty > 120 and ty < 120 + cw * 1.4 and tx < G.bw / 2 then
            local c = draw(1)
            sortHand()
            msg = c and ("You drew " .. RN[c.r] .. K.SUITS[c.s] .. (playable(c) and " – you may play it" or " – passing")) or "Deck empty"
            if not (c and playable(c)) then nextTurn() end
            G.redraw(); return
        end
        local hcw, step = layoutHand(G.bw)
        local hy = G.bh - math.floor(hcw * 1.4) - 50
        if ty < hy then return end
        local i = math.min(#hands[1], math.floor(tx / step) + 1)
        local c = hands[1][i]
        if not c or not playable(c) then msg = "Can't play that card"; G.redraw(); return end
        table.remove(hands[1], i)
        pile[#pile + 1] = c
        suit = c.s
        if finish(1) then G.redraw(); return end
        if c.r == 8 then
            K.choose("Eight! Choose the suit", SUITN, function(s) suit = s; msg = "You chose " .. SUITN[s]; nextTurn() end)
        else msg = "You played " .. RN[c.r] .. K.SUITS[c.s]; nextTurn() end
        G.redraw()
    end
    setup(2); sortHand()
    G = K.game{ title = "Crazy Eights", color = K.C.felt, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New (1 CPU)", callback = function() setup(2); sortHand(); G.redraw(true) end },
          { text = "New (3 CPUs)", callback = function() setup(4); sortHand(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Crazy Eights", "Play a card matching the top card's suit or rank. Eights are wild: play one any time and choose the new suit. If you can't play, tap the deck to draw one card (play it if you can, otherwise your turn passes). First to empty their hand wins.") end } } } }
    G.set("Wins: " .. wins); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_crazy8", is_doc_only = false }
