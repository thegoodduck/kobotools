-- Video Poker: Jacks or Better video poker with hold/draw and paytable
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.videopoker = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("videopoker")
    local credits = st:readSetting("credits", 200)
    local bet = 1
    local hand, hold, deckc, phase, result, G
    local PAY = { { "Royal Flush", 250 }, { "Straight Flush", 50 }, { "Four of a Kind", 25 }, { "Full House", 9 }, { "Flush", 6 },
        { "Straight", 4 }, { "Three of a Kind", 3 }, { "Two Pair", 2 }, { "Jacks or Better", 1 } }
    local function handRank(h)
        local cnt, suits, ranks = {}, {}, {}
        for _, c in ipairs(h) do cnt[c.r] = (cnt[c.r] or 0) + 1; suits[c.s] = true; ranks[#ranks + 1] = c.r end
        table.sort(ranks)
        local flush = 0 for _ in pairs(suits) do flush = flush + 1 end
        flush = flush == 1
        local straight = false
        local uniq = 0 for _ in pairs(cnt) do uniq = uniq + 1 end
        if uniq == 5 then
            if ranks[5] - ranks[1] == 4 then straight = true end
            if ranks[1] == 1 and ranks[2] == 10 and ranks[5] == 13 then straight = true end
        end
        local royal = straight and ranks[1] == 1 and ranks[2] == 10
        local counts = {}
        for r, n in pairs(cnt) do counts[#counts + 1] = { n, r } end
        table.sort(counts, function(a, b) return a[1] > b[1] end)
        if straight and flush and royal then return 1 end
        if straight and flush then return 2 end
        if counts[1][1] == 4 then return 3 end
        if counts[1][1] == 3 and counts[2][1] == 2 then return 4 end
        if flush then return 5 end
        if straight then return 6 end
        if counts[1][1] == 3 then return 7 end
        if counts[1][1] == 2 and counts[2][1] == 2 then return 8 end
        if counts[1][1] == 2 and (counts[1][2] >= 11 or counts[1][2] == 1) then return 9 end
        return nil
    end
    local function save() st:saveSetting("credits", credits); st:flush() end
    local function deal()
        if credits < bet then credits = 200; K.info("Out of credits — here are 200 more.") end
        credits = credits - bet
        deckc = {}
        for s = 1, 4 do for r = 1, 13 do deckc[#deckc + 1] = { r = r, s = s } end end
        K.shuffle(deckc)
        hand = {} for i = 1, 5 do hand[i] = table.remove(deckc) end
        hold = {}
        phase, result = "hold", nil
        save()
    end
    local function drawCards()
        for i = 1, 5 do if not hold[i] then hand[i] = table.remove(deckc) end end
        local e = handRank(hand)
        if e then
            local win = PAY[e][2] * bet
            if e == 1 and bet == 5 then win = 4000 end
            credits = credits + win
            result = PAY[e][1] .. "!  +" .. win
        else result = "No win" end
        phase = "done"
        save()
    end
    local function status() G.set(string.format("Credits %d   Bet %d   %s", credits, bet, result or (phase == "hold" and "Tap cards to HOLD, then Draw" or "Press Deal"))) end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.navy)
        local ph = 46
        for i, p in ipairs(PAY) do
            local hit = hand and phase == "done" and handRank(hand) == i
            K.drawTextL(bb, p[1], 30, x + 30, y + 10 + (i - 1) * ph, hit and K.C.yellow or K.WHITE, hit)
            for b2 = 1, 5 do
                local v = p[2] * b2
                if i == 1 and b2 == 5 then v = 4000 end
                K.drawText(bb, tostring(v), 28, x + w - 5 * 110 + (b2 - 1) * 110, y + 10 + (i - 1) * ph, 110, 40, b2 == bet and K.C.yellow or K.C.lblue, b2 == bet)
            end
        end
        if hand then
            local cw = math.floor((w - 60) / 5)
            local ch = math.floor(cw * 1.45)
            local cy = y + h - ch - 70
            for i, c in ipairs(hand) do
                K.card(bb, x + 10 + (i - 1) * (cw + 10), cy, cw, ch, c.r, c.s, true, hold[i])
                if hold[i] then K.drawText(bb, "HELD", 32, x + 10 + (i - 1) * (cw + 10), cy + ch + 10, cw, 50, K.C.yellow, true) end
            end
        end
    end
    local function tap(tx, ty)
        if phase ~= "hold" then return end
        local cw = math.floor((G.bw - 60) / 5)
        local i = math.floor((tx - 10) / (cw + 10)) + 1
        if i >= 1 and i <= 5 and ty > G.bh * 0.4 then hold[i] = not hold[i] or nil; G.redraw() end
    end
    G = K.game{ title = "Video Poker", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Bet +1", callback = function() if phase ~= "hold" then bet = bet % 5 + 1; status(); G.redraw() end end },
          { text = "Deal / Draw", bg = K.C.lyellow, callback = function() if phase == "hold" then drawCards() else deal() end status(); G.redraw() end },
          { text = "Reset 200", callback = function() credits = 200; save(); status(); G.redraw() end } } } }
    phase = "done"
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_videopoker", is_doc_only = false }
