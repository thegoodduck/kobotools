-- Auction Pitch (cutthroat): 6 cards each, bid 2–4 (or pass), the pitcher's first lead names trumps.
-- Points: High (top trump played), Low (lowest trump played, to whoever was dealt it), Jack (the trump jack,
-- to whoever takes it), Game (most card points in tricks won: 10 = 10, A 4, K 3, Q 2, J 1).
-- A card is { r = 1..13 (A = 1), s = 1..4 }.
local R = {}
function R.pw(c) return c.r == 1 and 14 or c.r end
local pw = R.pw
local GP = { [10] = 10, [1] = 4, [13] = 3, [12] = 2, [11] = 1 }
function R.gamePts(c) return GP[c.r] or 0 end
function R.deal()
    local d = {}
    for s = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = s } end end
    for i = #d, 2, -1 do local j = math.random(i) d[i], d[j] = d[j], d[i] end
    local hands = { {}, {}, {}, {} }
    for k = 1, 24 do table.insert(hands[(k - 1) % 4 + 1], d[k]) end
    for p = 1, 4 do R.sort(hands[p]) end
    return hands
end
function R.sort(h) table.sort(h, function(a, b) if a.s ~= b.s then return a.s < b.s end return pw(a) < pw(b) end) end
-- legal cards: on a non-trump lead you may follow suit or trump; if you can't follow, anything
function R.legal(hand, trick, trump)
    if #trick == 0 then return hand end
    local led = trick[1].card.s
    local has = false
    for _, c in ipairs(hand) do if c.s == led then has = true end end
    if not has then return hand end
    local out = {}
    for _, c in ipairs(hand) do if c.s == led or c.s == trump then out[#out + 1] = c end end
    return out
end
function R.winner(trick, trump)
    local best = 1
    for i = 2, #trick do
        local a, b = trick[best].card, trick[i].card
        if b.s == a.s then if pw(b) > pw(a) then best = i end
        elseif b.s == trump then best = i end
    end
    return best
end
-- how much a hand is worth with suit s as trumps (the bidding estimate)
function R.estimate(hand, s)
    local v = 0
    local top, low, n, jack = 0, 99, 0, false
    for _, c in ipairs(hand) do
        if c.s == s then
            n = n + 1
            top = math.max(top, pw(c)); low = math.min(low, pw(c))
            if c.r == 11 then jack = true end
        end
    end
    if n == 0 then return 0 end
    if top == 14 then v = v + 1 elseif top == 13 then v = v + 0.6 elseif top == 12 then v = v + 0.35 end
    if low == 2 then v = v + 1 elseif low == 3 then v = v + 0.55 elseif low == 4 then v = v + 0.3 end
    if jack then v = v + (n >= 3 and 0.8 or 0.5) end
    v = v + 0.12 * n
    for _, c in ipairs(hand) do if c.r == 10 or c.r == 1 then v = v + 0.12 end end
    return v
end
function R.bestSuit(hand)
    local bs, bv = 1, -1
    for s = 1, 4 do local v = R.estimate(hand, s) if v > bv then bs, bv = s, v end end
    return bs, bv
end
-- the computer's bid: 0 = pass
function R.bid(hand, high, dealerStuck)
    local _, v = R.bestSuit(hand)
    local b = math.floor(v + 0.25)
    if b > 4 then b = 4 end
    if b >= 2 and b > high then return b end
    if dealerStuck then return 2 end
    return 0
end
-- the computer's card. trick = { {card, who} }, played = cards out so far, me = player, pitcher, bidOf
function R.choose(hand, trick, trump, played, me, pitcher)
    local legal = R.legal(hand, trick, trump)
    if #legal == 1 then return legal[1] end
    local function value(c) return R.gamePts(c) + (c.s == trump and (c.r == 11 and 30 or (pw(c) >= 13 and 6 or 3)) or 0) end
    local function cheapest(list)
        local best
        for _, c in ipairs(list) do
            local v = value(c) * 10 + pw(c)
            if not best or v < best[2] then best = { c, v } end
        end
        return best[1]
    end
    -- the highest trump still out?
    local function topLeft(c)
        for r = pw(c) + 1, 14 do
            local seen = false
            for _, p in ipairs(played) do if p.s == c.s and pw(p) == r then seen = true end end
            for _, h in ipairs(hand) do if h.s == c.s and pw(h) == r then seen = true end end
            if not seen then return false end
        end
        return true
    end
    if #trick == 0 then
        if not trump then
            -- the pitch: lead the top card of the chosen suit
            local s = R.bestSuit(hand)
            local best
            for _, c in ipairs(hand) do if c.s == s and (not best or pw(c) > pw(best)) then best = c end end
            return best
        end
        -- pull trumps with a sure winner, else lead something cheap that isn't a trump
        for _, c in ipairs(legal) do if c.s == trump and topLeft(c) and c.r ~= 11 then return c end end
        local non = {}
        for _, c in ipairs(legal) do if c.s ~= trump then non[#non + 1] = c end end
        return cheapest(#non > 0 and non or legal)
    end
    local stake = 0
    for _, t in ipairs(trick) do stake = stake + R.gamePts(t.card) + ((t.card.s == trump and t.card.r == 11) and 15 or 0) end
    local last = #trick == 3
    -- can we win?
    local winners = {}
    for _, c in ipairs(legal) do
        local t2 = {}
        for i, t in ipairs(trick) do t2[i] = t end
        t2[#t2 + 1] = { card = c, who = me }
        if R.winner(t2, trump) == #t2 then
            -- not sure to hold unless last or a top card
            winners[#winners + 1] = c
        end
    end
    if #winners > 0 and (stake >= 3 or last) then
        local best
        for _, c in ipairs(winners) do
            local v = pw(c) + (c.s == trump and 20 or 0) + (c.r == 11 and c.s == trump and 50 or 0)
            if last then v = v - R.gamePts(c) * 3 end -- dump a 10 when the trick is ours anyway
            if not best or v < best[2] then best = { c, v } end
        end
        return best[1]
    end
    return cheapest(legal)
end
-- score a finished hand: tricks = { {cards = {...}, winner} }, dealtLow = player dealt the lowest trump
function R.score(hands0, tricks, trump)
    local hi, lo, jackBy = nil, nil, nil
    local gp = { 0, 0, 0, 0 }
    for _, t in ipairs(tricks) do
        for _, e in ipairs(t.cards) do
            local c = e.card
            gp[t.winner] = gp[t.winner] + R.gamePts(c)
            if c.s == trump then
                if not hi or pw(c) > pw(hi.card) then hi = { card = c, who = e.who } end
                if not lo or pw(c) < pw(lo.card) then lo = { card = c, who = e.who } end
                if c.r == 11 then jackBy = t.winner end
            end
        end
    end
    local best, bestN = nil, -1
    local tie = false
    for p = 1, 4 do
        if gp[p] > bestN then best, bestN, tie = p, gp[p], false elseif gp[p] == bestN then tie = true end
    end
    return {
        high = hi and hi.who, highCard = hi and hi.card,
        low = lo and lo.who, lowCard = lo and lo.card,
        jack = jackBy,
        game = (not tie) and best or nil, gp = gp,
    }
end
return R
