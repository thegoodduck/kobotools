-- Two-handed pinochle. 48 cards: A 10 K Q J 9 twice in each suit. A card = { r, s, id, used = { A = true, ... } }
-- with r as in K.card (1 = A, 9, 10, 11 = J, 12 = Q, 13 = K) and s 1..4 = ♠ ♥ ♦ ♣.
local R = {}
R.POW = { [1] = 6, [10] = 5, [13] = 4, [12] = 3, [11] = 2, [9] = 1 }
R.RANKS = { 1, 10, 13, 12, 11, 9 }
R.NAME = { [1] = "A", [9] = "9", [10] = "10", [11] = "J", [12] = "Q", [13] = "K" }
function R.counter(c) return (c.r == 1 or c.r == 10 or c.r == 13) and 10 or 0 end
function R.deck()
    local d, id = {}, 0
    for _ = 1, 2 do for s = 1, 4 do for _, r in ipairs(R.RANKS) do id = id + 1; d[#d + 1] = { r = r, s = s, id = id, used = {} } end end end
    for i = #d, 2, -1 do local j = math.random(i); d[i], d[j] = d[j], d[i] end
    return d
end
function R.sort(h)
    local order = { 1, 2, 4, 3 } -- ♠ ♥ ♣ ♦: colours alternate
    local pos = {}
    for i, s in ipairs(order) do pos[s] = i end
    table.sort(h, function(a, b)
        if a.s ~= b.s then return pos[a.s] < pos[b.s] end
        if a.r ~= b.r then return R.POW[a.r] > R.POW[b.r] end
        return a.id < b.id
    end)
end
-- does b beat a (a played first)?
function R.beats(b, a, trump)
    if b.s == a.s then return R.POW[b.r] > R.POW[a.r] end
    return b.s == trump
end

-- ---------------------------------------------------------------- melds
-- kinds: { key, name, class, points, cards = { {r, s}... } } for this trump
function R.kinds(trump)
    local K = {}
    local S = { "♠", "♥", "♦", "♣" }
    K[#K + 1] = { key = "run", name = "Run in " .. S[trump], class = "A", points = 150,
        cards = { { 1, trump }, { 10, trump }, { 13, trump }, { 12, trump }, { 11, trump } } }
    K[#K + 1] = { key = "royal", name = "Royal marriage " .. S[trump], class = "A", points = 40, cards = { { 13, trump }, { 12, trump } } }
    for s = 1, 4 do
        if s ~= trump then K[#K + 1] = { key = "mar" .. s, name = "Marriage " .. S[s], class = "A", points = 20, cards = { { 13, s }, { 12, s } } } end
    end
    K[#K + 1] = { key = "pin", name = "Pinochle (Q♠ J♦)", class = "B", points = 40, cards = { { 12, 1 }, { 11, 3 } } }
    K[#K + 1] = { key = "dix", name = "Dix (9" .. S[trump] .. ")", class = "B", points = 10, cards = { { 9, trump } } }
    local AR = { { 1, "Aces", 100 }, { 13, "Kings", 80 }, { 12, "Queens", 60 }, { 11, "Jacks", 40 } }
    for _, a in ipairs(AR) do
        K[#K + 1] = { key = "ar" .. a[1], name = a[2] .. " around", class = "C", points = a[3], cards = { { a[1], 1 }, { a[1], 2 }, { a[1], 3 }, { a[1], 4 } } }
    end
    return K
end
-- the cards a player could meld kind k with: table cards first (reused in another class), at least one from the hand.
-- hand, table: lists of cards. Returns the list of card objects or nil.
function R.fit(k, hand, tbl)
    local pick, taken = {}, {}
    local fromHand = false
    for n, need in ipairs(k.cards) do
        local got
        for _, c in ipairs(tbl) do
            if not taken[c] and c.r == need[1] and c.s == need[2] and not c.used[k.class] then got = c break end
        end
        if not got then
            for _, c in ipairs(hand) do
                if not taken[c] and c.r == need[1] and c.s == need[2] and not c.used[k.class] then got = c; fromHand = true break end
            end
        end
        if not got then return nil end
        taken[got] = true
        pick[n] = got
    end
    if not fromHand then
        -- swap one table card for a matching unused hand card, if there is one
        for n, c in ipairs(pick) do
            for _, h in ipairs(hand) do
                if not taken[h] and h.r == c.r and h.s == c.s and not h.used[k.class] then
                    taken[c] = nil; taken[h] = true; pick[n] = h; return pick
                end
            end
        end
        return nil
    end
    return pick
end
-- every meld available now: { kind, cards }
function R.available(trump, hand, tbl)
    local out = {}
    for _, k in ipairs(R.kinds(trump)) do
        local p = R.fit(k, hand, tbl)
        if p then out[#out + 1] = { kind = k, cards = p } end
    end
    table.sort(out, function(a, b) return a.kind.points > b.kind.points end)
    return out
end
-- lay the meld down: mark the cards, move hand cards to the table; returns points
function R.meld(m, hand, tbl)
    for _, c in ipairs(m.cards) do
        c.used[m.kind.class] = true
        for i, h in ipairs(hand) do if h == c then table.remove(hand, i); tbl[#tbl + 1] = c break end end
    end
    return m.kind.points
end

-- ---------------------------------------------------------------- legal plays
-- phase 2 (stock gone): follow suit and win if you can; if void, trump (and over-trump) if you can
function R.legal(cards, led, trump, strict)
    if not led or not strict then return cards end
    local same, higher = {}, {}
    for _, c in ipairs(cards) do
        if c.s == led.s then same[#same + 1] = c; if R.POW[c.r] > R.POW[led.r] then higher[#higher + 1] = c end end
    end
    if #same > 0 then return #higher > 0 and higher or same end
    if led.s ~= trump then
        local tr = {}
        for _, c in ipairs(cards) do if c.s == trump then tr[#tr + 1] = c end end
        if #tr > 0 then return tr end
    end
    return cards
end

-- ---------------------------------------------------------------- computer
-- how much a card is worth keeping (higher = keep): its trick value, trumps, and the melds it may still make
local function keepValue(c, trump, all, strict)
    local v = R.POW[c.r] * 2 + R.counter(c) * 0.6
    if c.s == trump then v = v + 6 end
    if not strict then
        for _, k in ipairs(R.kinds(trump)) do
            local inK = false
            for _, need in ipairs(k.cards) do if need[1] == c.r and need[2] == c.s then inK = true end end
            if inK and not c.used[k.class] then
                local have = 0
                for _, need in ipairs(k.cards) do
                    for _, d in ipairs(all) do if d.r == need[1] and d.s == need[2] then have = have + 1 break end end
                end
                v = v + k.points / 20 * (have / #k.cards)
            end
        end
    end
    return v
end
R.keepValue = keepValue
local function cheapest(list, trump, all, strict)
    local b, bv
    for _, c in ipairs(list) do
        local v = keepValue(c, trump, all, strict)
        if not bv or v < bv then b, bv = c, v end
    end
    return b
end
-- choose a card. cards = hand + table cards; led = the card led (nil when leading); strict = phase 2
function R.choose(cards, led, trump, strict, seen)
    local legal = R.legal(cards, led, trump, strict)
    if #legal == 1 then return legal[1] end
    if not led then
        if strict then
            -- cash an ace in a side suit, else lead low
            for _, c in ipairs(legal) do if c.r == 1 and c.s ~= trump then return c end end
            return cheapest(legal, trump, cards, strict)
        end
        -- early: lead a card worth little, avoiding counters and meld cards
        return cheapest(legal, trump, cards, strict)
    end
    local winners = {}
    for _, c in ipairs(legal) do if R.beats(c, led, trump) then winners[#winners + 1] = c end end
    local worth = R.counter(led)
    if #winners > 0 then
        local w = cheapest(winners, trump, cards, strict)
        if strict then return w end
        -- take counters, or win cheaply with a same-suit card that is a counter itself
        if worth > 0 then return w end
        if w.s == led.s and R.counter(w) > 0 then return w end
        if w.s == led.s and R.POW[w.r] <= 2 then return w end
    end
    if strict and #winners == 0 then return cheapest(legal, trump, cards, strict) end
    return cheapest(legal, trump, cards, strict)
end
-- the meld the computer makes after winning a trick (the most points), or a dix exchange
function R.chooseMeld(trump, hand, tbl)
    local av = R.available(trump, hand, tbl)
    return av[1]
end
return R
