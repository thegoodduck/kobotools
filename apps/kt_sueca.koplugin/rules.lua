-- Sueca: 40 cards (no 8 9 10), four players in two teams, must follow suit, 120 points a deal.
-- A card is { r = real rank (A = 1, 2–7, J = 11, Q = 12, K = 13), s = 1..4 (K.SUITS order ♠ ♥ ♦ ♣) }.
local R = {}
-- strength inside a suit: A 7 K J Q 6 5 4 3 2
local POWER = { [1] = 10, [7] = 9, [13] = 8, [11] = 7, [12] = 6, [6] = 5, [5] = 4, [4] = 3, [3] = 2, [2] = 1 }
local POINTS = { [1] = 11, [7] = 10, [13] = 4, [11] = 3, [12] = 2 }
R.POWER = POWER
function R.points(c) return POINTS[c.r] or 0 end

function R.deal(dealer)
    local deck = {}
    for s = 1, 4 do for _, r in ipairs({ 1, 2, 3, 4, 5, 6, 7, 11, 12, 13 }) do deck[#deck + 1] = { r = r, s = s } end end
    for i = #deck, 2, -1 do local j = math.random(i) deck[i], deck[j] = deck[j], deck[i] end
    local hands = { {}, {}, {}, {} }
    for i, c in ipairs(deck) do table.insert(hands[(i - 1) % 4 + 1], c) end
    -- the dealer's last card shows the trump suit
    local trumpCard = hands[dealer][#hands[dealer]]
    for p = 1, 4 do R.sortHand(hands[p], trumpCard.s) end
    return hands, trumpCard
end
function R.sortHand(h, trump)
    local order = { [trump] = 0 }
    local k = 1
    for s = 1, 4 do if s ~= trump then order[s] = k; k = k + 1 end end
    table.sort(h, function(a, b)
        if a.s ~= b.s then return order[a.s] > order[b.s] end
        return POWER[a.r] < POWER[b.r]
    end)
end

function R.legal(hand, trick)
    if #trick == 0 then return hand end
    local led = trick[1].card.s
    local out = {}
    for _, c in ipairs(hand) do if c.s == led then out[#out + 1] = c end end
    if #out > 0 then return out end
    return hand
end

-- the index in trick of the winning play
function R.winner(trick, trump)
    local best = 1
    for i = 2, #trick do
        local a, b = trick[best].card, trick[i].card
        if b.s == a.s then
            if POWER[b.r] > POWER[a.r] then best = i end
        elseif b.s == trump then best = i end
    end
    return best
end

-- the computer's card. me = player (1..4, partner = me + 2), played = cards seen so far (for counting)
function R.choose(hand, trick, trump, me, played)
    local legal = R.legal(hand, trick)
    if #legal == 1 then return legal[1] end
    local function cheapest(list)
        local best
        for _, c in ipairs(list) do
            local v = R.points(c) * 10 + POWER[c.r] + (c.s == trump and 50 or 0)
            if not best or v < best[2] then best = { c, v } end
        end
        return best[1]
    end
    -- is c the highest card left in its suit?
    local function top(c)
        for _, r in ipairs({ 1, 7, 13, 11, 12, 6, 5, 4, 3, 2 }) do
            if r == c.r then return true end
            local seen = false
            for _, p in ipairs(played) do if p.s == c.s and p.r == r then seen = true end end
            for _, h in ipairs(hand) do if h.s == c.s and h.r == r then seen = true end end
            if not seen then return false end
        end
        return true
    end
    if #trick == 0 then
        -- lead a sure winner outside trumps, else something cheap
        for _, c in ipairs(legal) do if c.s ~= trump and top(c) and POWER[c.r] >= 9 then return c end end
        local nonTrump = {}
        for _, c in ipairs(legal) do if c.s ~= trump then nonTrump[#nonTrump + 1] = c end end
        return cheapest(#nonTrump > 0 and nonTrump or legal)
    end
    local w = R.winner(trick, trump)
    local partnerWinning = trick[w].who == ((me + 1) % 4) + 1
    local last = #trick == 3
    local pts = 0
    for _, t in ipairs(trick) do pts = pts + R.points(t.card) end
    if partnerWinning and (last or top(trick[w].card) or trick[w].card.s == trump) then
        -- feed the partner points (but not trumps)
        local best
        for _, c in ipairs(legal) do
            if c.s ~= trump and (not best or R.points(c) > R.points(best)) then best = c end
        end
        if best and R.points(best) > 0 then return best end
        return cheapest(legal)
    end
    -- win it as cheaply as possible if it is worth it (or we're last)
    local winners = {}
    for _, c in ipairs(legal) do
        local t2 = {}
        for i, t in ipairs(trick) do t2[i] = t end
        t2[#t2 + 1] = { card = c, who = me }
        if R.winner(t2, trump) == #t2 then winners[#winners + 1] = c end
    end
    if #winners > 0 and (last or pts >= 4 or not partnerWinning) then
        local best
        for _, c in ipairs(winners) do
            local v = POWER[c.r] + (c.s == trump and 20 or 0)
            if not best or v < best[2] then best = { c, v } end
        end
        if last or best[1].s ~= trump or pts >= 10 then return best[1] end
    end
    return cheapest(legal)
end
return R
