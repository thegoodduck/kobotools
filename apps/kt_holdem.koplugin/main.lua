-- Texas Hold'em: Heads-up no-frills poker against the computer: blinds, betting rounds and real hand ranking
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.holdem = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("holdem")
    local chips = st:readSetting("chips") or { 1000, 1000 }
    local SUITS = { "♠", "♥", "♦", "♣" }
    local RN = { "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A" }
    local deck, hole, board, pot, bets, stage, toAct, msg, G, dealer, handOver
    local BIG = 20
    local function save() st:saveSetting("chips", chips); st:flush() end
    local function rank5(cs)
        local r, s = {}, {}
        for i, c in ipairs(cs) do r[i] = c.r; s[i] = c.s end
        table.sort(r, function(a, b) return a > b end)
        local flush = s[1] == s[2] and s[2] == s[3] and s[3] == s[4] and s[4] == s[5]
        local uniq = {}
        for _, v in ipairs(r) do if uniq[#uniq] ~= v then uniq[#uniq + 1] = v end end
        local straight, high = false, 0
        if #uniq == 5 and r[1] - r[5] == 4 then straight, high = true, r[1] end
        if #uniq == 5 and r[1] == 13 and r[2] == 4 then straight, high = true, 4 end
        local cnt = {}
        for _, v in ipairs(r) do cnt[v] = (cnt[v] or 0) + 1 end
        local groups = {}
        for v, n in pairs(cnt) do groups[#groups + 1] = { n, v } end
        table.sort(groups, function(a, b) if a[1] ~= b[1] then return a[1] > b[1] end return a[2] > b[2] end)
        local function key(cat, ...) local t = { cat, ... } local k = 0 for _, v in ipairs(t) do k = k * 16 + v end for _ = #t, 6 do k = k * 16 end return k end
        if straight and flush then return key(9, high) end
        if groups[1][1] == 4 then return key(8, groups[1][2], groups[2][2]) end
        if groups[1][1] == 3 and groups[2][1] == 2 then return key(7, groups[1][2], groups[2][2]) end
        if flush then return key(6, r[1], r[2], r[3], r[4], r[5]) end
        if straight then return key(5, high) end
        if groups[1][1] == 3 then return key(4, groups[1][2], groups[2][2], groups[3][2]) end
        if groups[1][1] == 2 and groups[2][1] == 2 then return key(3, groups[1][2], groups[2][2], groups[3][2]) end
        if groups[1][1] == 2 then return key(2, groups[1][2], groups[2][2], groups[3][2], groups[4][2]) end
        return key(1, r[1], r[2], r[3], r[4], r[5])
    end
    local NAMES = { "High card", "Pair", "Two pair", "Three of a kind", "Straight", "Flush", "Full house", "Four of a kind", "Straight flush" }
    local function best7(cs)
        local best = 0
        local n = #cs
        for a = 1, n do for b = a + 1, n do
            local five = {}
            for i = 1, n do if i ~= a and i ~= b then five[#five + 1] = cs[i] end end
            if #five == 5 then local v = rank5(five); if v > best then best = v end end
        end end
        if n == 5 then best = rank5(cs) end
        return best
    end
    local function catName(v) return NAMES[math.floor(v / 16 ^ 6)] or "?" end
    local function draw() return table.remove(deck) end
    local function strength(p)
        -- 0..1 estimate of the computer's hand strength
        local cs = { hole[p][1], hole[p][2] }
        for _, c in ipairs(board) do cs[#cs + 1] = c end
        if #board == 0 then
            local a, b = hole[p][1], hole[p][2]
            local s = (a.r + b.r) / 26 + (a.r == b.r and 0.35 or 0) + (a.s == b.s and 0.06 or 0)
            return math.min(1, s)
        end
        local cat = math.floor(best7(cs) / 16 ^ 6)
        return math.min(1, 0.15 + cat * 0.14)
    end
    local function newHand()
        if chips[1] <= 0 or chips[2] <= 0 then chips = { 1000, 1000 } end
        deck = {}
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        K.shuffle(deck)
        hole = { { draw(), draw() }, { draw(), draw() } }
        board, pot, bets = {}, 0, { 0, 0 }
        dealer = dealer == 1 and 2 or 1
        local sb, bb = dealer, 3 - dealer
        local function post(p, a) a = math.min(a, chips[p]); chips[p] = chips[p] - a; bets[p] = bets[p] + a end
        post(sb, BIG / 2); post(bb, BIG)
        stage, toAct, handOver = 0, sb, false
        msg = (dealer == 1 and "You are" or "The computer is") .. " the dealer (small blind)."
    end
    local function collect() pot = pot + bets[1] + bets[2]; bets = { 0, 0 } end
    local acted
    local function showdown()
        collect()
        while #board < 5 do board[#board + 1] = draw() end
        local v1 = best7({ hole[1][1], hole[1][2], board[1], board[2], board[3], board[4], board[5] })
        local v2 = best7({ hole[2][1], hole[2][2], board[1], board[2], board[3], board[4], board[5] })
        if v1 > v2 then chips[1] = chips[1] + pot; msg = "You win " .. pot .. " with " .. catName(v1) .. "!"
        elseif v2 > v1 then chips[2] = chips[2] + pot; msg = "Computer wins " .. pot .. " with " .. catName(v2) .. " (you: " .. catName(v1) .. ")"
        else chips[1] = chips[1] + math.floor(pot / 2); chips[2] = chips[2] + pot - math.floor(pot / 2); msg = "Split pot: both " .. catName(v1) end
        pot, handOver = 0, true
        save()
    end
    local function nextStage()
        collect()
        stage = stage + 1
        acted = {}
        if stage == 1 then board = { draw(), draw(), draw() } elseif stage == 2 or stage == 3 then board[#board + 1] = draw() else showdown() return end
        toAct = 3 - dealer
        if chips[1] == 0 or chips[2] == 0 then while stage < 4 do stage = stage + 1; if #board < 5 then board[#board + 1] = draw() end end showdown() end
    end
    local function act(p, kind)
        local o = 3 - p
        local need = bets[o] - bets[p]
        if kind == "fold" then collect(); chips[o] = chips[o] + pot; msg = (p == 1 and "You fold." or "Computer folds — you win " .. pot .. ".") ; pot = 0; handOver = true; save() return end
        if kind == "call" then
            local a = math.min(need, chips[p]); chips[p] = chips[p] - a; bets[p] = bets[p] + a
            msg = (p == 1 and "You " or "Computer ") .. (need > 0 and "call." or "check.")
        else
            local a = math.min(need + BIG * (stage >= 2 and 2 or 1), chips[p]); chips[p] = chips[p] - a; bets[p] = bets[p] + a
            msg = (p == 1 and "You raise." or "Computer raises.")
            acted = {}
        end
        acted = acted or {}
        acted[p] = true
        if bets[1] == bets[2] and acted[1] and acted[2] then nextStage() else toAct = o end
    end
    local function cpu()
        while not handOver and toAct == 2 do
            local sgt = strength(2)
            local need = bets[1] - bets[2]
            local r = math.random()
            if need > 0 and sgt < 0.3 and r < 0.6 then act(2, "fold")
            elseif sgt > 0.7 and r < 0.6 and bets[2] < 200 then act(2, "raise")
            elseif sgt > 0.45 and r < 0.2 and bets[2] < 120 then act(2, "raise")
            else act(2, "call") end
        end
    end
    local function card(bb, x, y, w, h, c, up)
        if not up then K.rbox(bb, x, y, w, h, K.C.navy, K.WHITE, 3, 12) return end
        K.rbox(bb, x, y, w, h, K.WHITE, K.DARK, 2, 12)
        local col = (c.s == 2 or c.s == 3) and K.C.red or K.BLACK
        K.drawText(bb, RN[c.r], math.floor(h * 0.3), x, y + h * 0.05, w, h * 0.4, col, true)
        K.drawText(bb, SUITS[c.s], math.floor(h * 0.4), x, y + h * 0.42, w, h * 0.5, col)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0x18, 0x60, 0x38))
        local cw, ch = 130, 180
        K.drawText(bb, "Computer · " .. chips[2] .. (bets[2] > 0 and ("  (bet " .. bets[2] .. ")") or ""), 26, x, y + 6, w, 36, K.WHITE, true)
        for i = 1, 2 do card(bb, x + w / 2 - cw - 10 + (i - 1) * (cw + 20), y + 46, cw, ch, hole[2][i], handOver) end
        for i = 1, 5 do
            local bx = x + (w - (5 * cw + 4 * 14)) / 2 + (i - 1) * (cw + 14)
            if board[i] then card(bb, bx, y + h / 2 - ch / 2 - 20, cw, ch, board[i], true) else K.rbox(bb, bx, y + h / 2 - ch / 2 - 20, cw, ch, nil, K.rgb(0x60, 0xA0, 0x70), 2, 12) end
        end
        K.drawText(bb, "Pot " .. (pot + bets[1] + bets[2]), 30, x, y + h / 2 + ch / 2 - 10, w, 40, K.C.yellow, true)
        for i = 1, 2 do card(bb, x + w / 2 - cw - 10 + (i - 1) * (cw + 20), y + h - ch - 60, cw, ch, hole[1][i], true) end
        local mine = { hole[1][1], hole[1][2] }
        for _, c in ipairs(board) do mine[#mine + 1] = c end
        local label = #board >= 3 and catName(best7(mine)) or ""
        K.drawText(bb, "You · " .. chips[1] .. (bets[1] > 0 and ("  (bet " .. bets[1] .. ")") or "") .. (label ~= "" and ("  · " .. label) or ""), 26, x, y + h - 50, w, 36, K.WHITE, true)
    end
    local function status() G.set(msg .. (handOver and "  Tap Deal." or (toAct == 1 and "  Your move." or ""))) end
    local function you(kind) if handOver or toAct ~= 1 then return end act(1, kind); cpu(); status(); G.redraw() end
    newHand(); acted = {}; cpu()
    G = K.game{ title = "Texas Hold'em", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Fold", callback = function() you("fold") end }, { text = "Check / Call", callback = function() you("call") end }, { text = "Raise", callback = function() you("raise") end },
          { text = "Deal", callback = function() if handOver then newHand(); acted = {}; cpu(); status(); G.redraw(true) end end } },
        { { text = "Hand ranks", callback = function() K.viewer("Poker hands (best first)", "Straight flush · Four of a kind · Full house · Flush · Straight · Three of a kind · Two pair · Pair · High card\n\nEach player gets two private cards; five shared cards come in three stages (flop, turn, river). Your best five of seven make your hand.\n\nBlinds 10/20; raises are 20 before the turn, 40 after. Chips: " .. chips[1] .. " vs " .. chips[2]) end },
          { text = "Reset chips", callback = function() chips = { 1000, 1000 }; save(); newHand(); acted = {}; cpu(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_holdem", is_doc_only = false }
