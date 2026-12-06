-- Whist: 52 cards, four players in two partnerships, must follow suit, the dealer's last card sets trumps.
-- A card is { r = rank (A = 1, 2–10, J = 11, Q = 12, K = 13), s = 1..4 (♠ ♥ ♦ ♣) }; aces are high.
local R = {}
local function power(c) return c.r == 1 and 14 or c.r end
R.power = power

function R.deal(dealer)
    local deck = {}
    for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
    for i = #deck, 2, -1 do local j = math.random(i) deck[i], deck[j] = deck[j], deck[i] end
    local hands = { {}, {}, {}, {} }
    -- dealt one at a time starting left of the dealer, so the dealer gets the last card
    for i, c in ipairs(deck) do table.insert(hands[(dealer + i - 1) % 4 + 1], c) end
    local trumpCard = deck[#deck]
    for p = 1, 4 do R.sortHand(hands[p], trumpCard.s) end
    return hands, trumpCard
end
function R.sortHand(h, trump)
    -- alternate colours where possible, trumps on the right
    local order = { [trump] = 0 }
    local k = 1
    for _, s in ipairs({ 1, 2, 4, 3 }) do if s ~= trump then order[s] = k; k = k + 1 end end
    table.sort(h, function(a, b)
        if a.s ~= b.s then return order[a.s] > order[b.s] end
        return power(a) < power(b)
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

function R.winner(trick, trump)
    local best = 1
    for i = 2, #trick do
        local a, b = trick[best].card, trick[i].card
        if b.s == a.s then
            if power(b) > power(a) then best = i end
        elseif b.s == trump then best = i end
    end
    return best
end

-- the computer's card. me = 1..4 (partner = me + 2), played = cards gone so far
function R.choose(hand, trick, trump, me, played)
    local legal = R.legal(hand, trick)
    if #legal == 1 then return legal[1] end
    local gone = {}
    for _, p in ipairs(played) do gone[p.s * 16 + p.r] = true end
    for _, t in ipairs(trick) do gone[t.card.s * 16 + t.card.r] = true end
    for _, h in ipairs(hand) do gone[h.s * 16 + h.r] = true end
    -- is c the best card left in its suit (all higher ones played or in my hand)?
    local function top(c)
        for p = power(c) + 1, 14 do
            local r = p == 14 and 1 or p
            if not gone[c.s * 16 + r] then return false end
        end
        return true
    end
    local function count(s) local n = 0 for _, h in ipairs(hand) do if h.s == s then n = n + 1 end end return n end
    local function lowest(list, avoidTrump)
        local best
        for _, c in ipairs(list) do
            -- throw from short side suits first, never a trump if there's a choice
            local v = power(c) + (c.s == trump and avoidTrump and 100 or 0) + count(c.s) * 0.5
            if not best or v < best[2] then best = { c, v } end
        end
        return best[1]
    end
    if #trick == 0 then
        -- a sure winner outside trumps; else a low card from the longest side suit
        for _, c in ipairs(legal) do if c.s ~= trump and top(c) then return c end end
        local longest, n = nil, -1
        for s = 1, 4 do if s ~= trump and count(s) > n then longest, n = s, count(s) end end
        local pick
        for _, c in ipairs(legal) do if c.s == longest and (not pick or power(c) < power(pick)) then pick = c end end
        if pick then return pick end
        return lowest(legal, false)
    end
    local w = R.winner(trick, trump)
    local partner = (me + 1) % 4 + 1
    local last = #trick == 3
    local partnerWins = trick[w].who == partner
    if partnerWins and (last or top(trick[w].card) or (trick[w].card.s == trump and trick[1].card.s ~= trump)) then
        return lowest(legal, true)
    end
    -- the cheapest card that takes the trick
    local best
    for _, c in ipairs(legal) do
        local t2 = {}
        for i, t in ipairs(trick) do t2[i] = t end
        t2[#t2 + 1] = { card = c, who = me }
        if R.winner(t2, trump) == #t2 then
            local v = power(c) + (c.s == trump and 20 or 0)
            if not best or v < best[2] then best = { c, v } end
        end
    end
    if best then
        local c = best[1]
        -- second hand low: don't waste a big card if partner still plays after us, unless it's a sure winner
        if #trick == 1 and not top(c) and c.s ~= trump then return lowest(legal, true) end
        return c
    end
    return lowest(legal, true)
end
return R
