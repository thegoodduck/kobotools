-- Go Fish: The classic card game against two computer players: ask for ranks, collect books of four
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gofish = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("gofish")
    local wins = st:readSetting("wins", 0)
    local RN = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
    local hands, books, pond, turn, msg, G, over
    local NAMES = { "You", "Bea", "Cal" }
    local function deal()
        local deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        hands, books = { {}, {}, {} }, { 0, 0, 0 }
        for _ = 1, 7 do for p = 1, 3 do hands[p][#hands[p] + 1] = table.remove(deck) end end
        pond, turn, over, msg = deck, 1, false, "Your turn: tap a card to ask for that rank"
    end
    local function count(p, r) local n = 0 for _, c in ipairs(hands[p]) do if c.r == r then n = n + 1 end end return n end
    local function take(p, r) local out = {} for i = #hands[p], 1, -1 do if hands[p][i].r == r then out[#out + 1] = table.remove(hands[p], i) end end return out end
    local function checkBooks(p)
        for r = 1, 13 do if count(p, r) == 4 then take(p, r); books[p] = books[p] + 1; msg = msg .. " " .. NAMES[p] .. " completed a book of " .. RN[r] .. "s!" end end
    end
    local function refill(p) if #hands[p] == 0 and #pond > 0 then hands[p][1] = table.remove(pond) end end
    local function finished() return books[1] + books[2] + books[3] == 13 end
    local function endCheck()
        if finished() then
            local best, who = -1, 1
            for p = 1, 3 do if books[p] > best then best, who = books[p], p end end
            over = (who == 1 and "You win with " .. best .. " books! ★" or (NAMES[who] .. " wins with " .. best .. " books."))
            if who == 1 then wins = wins + 1; st:saveSetting("wins", wins); st:flush() end
            return true
        end
    end
    local function ask(p, target, r)
        local got = take(target, r)
        if #got > 0 then
            for _, c in ipairs(got) do hands[p][#hands[p] + 1] = c end
            msg = NAMES[p] .. " asked " .. NAMES[target] .. " for " .. RN[r] .. "s and got " .. #got .. "."
            checkBooks(p); refill(target); refill(p)
            return true
        end
        msg = NAMES[p] .. " asked " .. NAMES[target] .. " for " .. RN[r] .. "s — Go fish!"
        if #pond > 0 then local c = table.remove(pond); hands[p][#hands[p] + 1] = c; if c.r == r then msg = msg .. " Lucky catch!"; checkBooks(p); return true end end
        checkBooks(p); refill(p)
        return false
    end
    local function aiTurns()
        while not over and turn ~= 1 do
            local p = turn
            refill(p)
            if #hands[p] == 0 then turn = turn % 3 + 1
            else
                local c = hands[p][math.random(#hands[p])]
                local target = (math.random() < 0.6) and 1 or (p == 2 and 3 or 2)
                if #hands[target] == 0 then target = target == 1 and (p == 2 and 3 or 2) or 1 end
                if not ask(p, target, c.r) then turn = turn % 3 + 1 end
            end
            if endCheck() then break end
        end
        if not over then refill(1); if #hands[1] == 0 then turn = 2; aiTurns() end end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x1C, 0x5E, 0x8C))
        for p = 2, 3 do
            local bx = x + (p - 2) * w / 2
            K.drawText(bb, NAMES[p] .. " · " .. #hands[p] .. " cards · " .. books[p] .. " books", 24, bx, y + 10, w / 2, 34, K.WHITE, true)
            for k = 1, math.min(#hands[p], 10) do K.card(bb, bx + 30 + (k - 1) * 30, y + 50, 70, 100, 1, 1, false) end
        end
        K.drawText(bb, "Pond: " .. #pond .. " cards", 26, x, y + 180, w, 36, K.C.lyellow, true)
        K.drawWrapped(bb, msg, 24, x + 30, y + 230, w - 60, K.WHITE)
        table.sort(hands[1], function(a, b) if a.r ~= b.r then return a.r < b.r end return a.s < b.s end)
        local n = #hands[1]
        local cw = 110
        local step = n > 1 and math.min(cw + 6, (w - 40 - cw) / (n - 1)) or 0
        for k, c in ipairs(hands[1]) do K.card(bb, x + 20 + (k - 1) * step, y + h - 230, cw, 160, c.r, c.s, true, false) end
        K.drawText(bb, "You · " .. books[1] .. " books · wins " .. wins, 24, x, y + h - 60, w, 34, K.WHITE, true)
    end
    local function tap(tx, ty)
        if over or turn ~= 1 then return end
        local n = #hands[1]
        if n == 0 or ty < G.bh - 230 or ty > G.bh - 70 then return end
        local cw = 110
        local step = n > 1 and math.min(cw + 6, (G.bw - 40 - cw) / (n - 1)) or 0
        local k = step > 0 and math.min(n, math.floor((tx - 20) / step) + 1) or 1
        local r = hands[1][math.max(1, k)].r
        K.choose("Ask who for " .. RN[r] .. "s?", { "Bea (" .. #hands[2] .. " cards)", "Cal (" .. #hands[3] .. " cards)" }, function(i)
            local target = i + 1
            if #hands[target] == 0 then K.info(NAMES[target] .. " has no cards.") return end
            if not ask(1, target, r) then turn = 2 end
            if not endCheck() then aiTurns() end
            G.set(over or "Your turn"); G.redraw(over ~= false)
        end)
    end
    deal()
    G = K.game{ title = "Go Fish", color = K.C.blue, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "New game", callback = function() deal(); G.set("Your turn"); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Go Fish", "Collect 'books' — all four cards of a rank.\n\nOn your turn tap one of your cards and choose a player to ask for that rank. If they have any, they hand them all over and you go again. If not: Go fish! Draw from the pond; if it's the rank you asked for, go again.\n\nWhen all 13 books are made, the player with the most wins.") end } } } }
    G.set("Your turn"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gofish", is_doc_only = false }
