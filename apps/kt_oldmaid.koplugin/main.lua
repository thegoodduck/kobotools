-- Old Maid: Pair off your cards and pass them round: don't get stuck with the lonely Queen! Against two computer players
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.oldmaid = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    K.seed()
    local st = K.settings("oldmaid")
    local wins = st:readSetting("wins", 0)
    local hands, turn, msg, G, over
    local NAMES = { "You", "Bea", "Cal" }
    local function discardPairs(p)
        local by = {}
        for _, c in ipairs(hands[p]) do by[c.r] = (by[c.r] or 0) + 1 end
        local keep = {}
        local removed = {}
        for _, c in ipairs(hands[p]) do
            local n = by[c.r]
            if n >= 2 and (removed[c.r] or 0) < (n - n % 2) then removed[c.r] = (removed[c.r] or 0) + 1 else keep[#keep + 1] = c end
        end
        hands[p] = keep
    end
    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do if not (r == 12 and s ~= 1) then deck[#deck + 1] = { r = r, s = s } end end end
        -- 49 cards: only one queen (the Old Maid) … keep three queens out: remove 3 queens
        local d2 = {}
        for _, c in ipairs(deck) do d2[#d2 + 1] = c end
        K.shuffle(d2)
        hands = { {}, {}, {} }
        for i, c in ipairs(d2) do hands[(i - 1) % 3 + 1][#hands[(i - 1) % 3 + 1] + 1] = c end
        for p = 1, 3 do discardPairs(p) end
        turn, over, msg = 1, false, "Your turn: tap one of Bea's face-down cards to take it"
    end
    local function nextHolder(p) local q = p % 3 + 1; for _ = 1, 3 do if #hands[q] > 0 and q ~= p then return q end q = q % 3 + 1 end end
    local function active() local n = 0 for p = 1, 3 do if #hands[p] > 0 then n = n + 1 end end return n end
    local function endCheck()
        if active() <= 1 then
            for p = 1, 3 do if #hands[p] > 0 then over = (p == 1) and "You're left holding the Old Maid!" or (NAMES[p] .. " is the Old Maid — you win! ★"); if p ~= 1 then wins = wins + 1; st:saveSetting("wins", wins); st:flush() end end end
            return true
        end
    end
    local function takeFrom(p, from, idx)
        local c = table.remove(hands[from], idx)
        hands[p][#hands[p] + 1] = c
        local before = #hands[p]
        discardPairs(p)
        return c, #hands[p] < before
    end
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local aiStep
    aiStep = function()
        if over then return end
        if turn == 1 then G.set("Your turn"); G.redraw() return end
        local p = turn
        if #hands[p] == 0 then turn = nextHolder(p) or 1; return aiStep() end
        local from = nextHolder(p)
        if not from then endCheck(); G.redraw(true) return end
        local c, paired = takeFrom(p, from, math.random(#hands[from]))
        msg = NAMES[p] .. " took a card from " .. NAMES[from] .. (paired and " and made a pair." or ".")
        if endCheck() then G.set(over); G.redraw(true) return end
        turn = nextHolder(p) or 1
        G.redraw()
        UIManager:scheduleIn(1, aiStep)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x6A, 0x2A, 0x4A))
        for p = 2, 3 do
            local bx = x + (p - 2) * w / 2
            K.drawText(bb, NAMES[p] .. " · " .. #hands[p] .. " cards", 24, bx, y + 10, w / 2, 34, K.WHITE, true)
            local n = #hands[p]
            local step = n > 1 and math.min(60, (w / 2 - 120) / (n - 1)) or 0
            for k = 1, n do K.card(bb, bx + 20 + (k - 1) * step, y + 50, 90, 130, 1, 1, false) end
        end
        K.drawWrapped(bb, msg or "", 24, x + 30, y + 220, w - 60, K.WHITE)
        table.sort(hands[1], function(a, b) return a.r < b.r end)
        local n = #hands[1]
        local step = n > 1 and math.min(116, (w - 150) / (n - 1)) or 0
        for k, c in ipairs(hands[1]) do K.card(bb, x + 20 + (k - 1) * step, y + h - 230, 110, 160, c.r, c.s, true, c.r == 12) end
        K.drawText(bb, "You · " .. n .. " cards · wins " .. wins, 24, x, y + h - 60, w, 34, K.WHITE, true)
    end
    local function tap(tx, ty)
        if over or turn ~= 1 then return end
        if ty > 200 then return end
        local from = nextHolder(1)
        if not from then endCheck(); G.redraw(true) return end
        local bx = (from - 2) * G.bw / 2
        local n = #hands[from]
        local step = n > 1 and math.min(60, (G.bw / 2 - 120) / (n - 1)) or 0
        local k = step > 0 and math.floor((tx - bx - 20) / step) + 1 or 1
        k = math.max(1, math.min(n, k))
        local c, paired = takeFrom(1, from, k)
        msg = "You took " .. RN[c.r] .. (c.r == 12 and " — the Old Maid! Pass her on…" or "") .. (paired and " and made a pair!" or "")
        if endCheck() then G.set(over); G.redraw(true) return end
        turn = nextHolder(1) or 1
        G.redraw()
        UIManager:scheduleIn(1, aiStep)
    end
    deal()
    G = K.game{ title = "Old Maid", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New game", callback = function() deal(); G.set("Your turn"); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Old Maid", "Three queens are removed, leaving one lonely Queen — the Old Maid.\n\nEveryone throws away pairs. On your turn, take a face-down card from the next player (tap their cards at the top). If it makes a pair, it's discarded. Then they take one from the next player, and so on.\n\nPlayers who run out of cards are safe. Whoever is left holding the Old Maid loses.") end } } } }
    G.set("Your turn"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_oldmaid", is_doc_only = false }
