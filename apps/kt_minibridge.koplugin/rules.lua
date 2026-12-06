-- Minibridge: bridge without bidding. Players 1 South (you), 2 West, 3 North, 4 East (play goes 1→2→3→4).
-- A card is { r = 2..14 (J 11, Q 12, K 13, A 14), s = 1..4 in K.SUITS order ♠ ♥ ♦ ♣ }. Strain 1..4 = that suit, 5 = NT.
local R = {}
R.NT = 5
-- bidding order of the strains, lowest first: ♣ ♦ ♥ ♠ NT
R.STRAIN_RANK = { [4] = 1, [3] = 2, [2] = 3, [1] = 4, [5] = 5 }
function R.partner(p) return (p + 1) % 4 + 1 end
function R.nextP(p) return p % 4 + 1 end
function R.side(p) return (p == 1 or p == 3) and 1 or 2 end -- 1 = NS, 2 = EW
function R.hcp(h)
    local n = 0
    for _, c in ipairs(h) do if c.r >= 11 then n = n + c.r - 10 end end
    return n
end
function R.lengths(h)
    local L = { 0, 0, 0, 0 }
    for _, c in ipairs(h) do L[c.s] = L[c.s] + 1 end
    return L
end
function R.sortHand(h)
    -- ♠ ♥ ♣ ♦: the colours alternate
    local order = { 1, 2, 4, 3 }
    local pos = {}
    for i, s in ipairs(order) do pos[s] = i end
    table.sort(h, function(a, b) if a.s ~= b.s then return pos[a.s] < pos[b.s] end return a.r > b.r end)
end

function R.deal()
    local deck = {}
    for s = 1, 4 do for r = 2, 14 do deck[#deck + 1] = { r = r, s = s } end end
    for i = #deck, 2, -1 do local j = math.random(i); deck[i], deck[j] = deck[j], deck[i] end
    local hands = { {}, {}, {}, {} }
    for i, c in ipairs(deck) do table.insert(hands[(i - 1) % 4 + 1], c) end
    for p = 1, 4 do R.sortHand(hands[p]) end
    return hands
end
-- who declares: the side with more points, its player with more (South on a tie). nil when 20–20.
function R.declarer(hands)
    local h = {}
    for p = 1, 4 do h[p] = R.hcp(hands[p]) end
    local ns, ew = h[1] + h[3], h[2] + h[4]
    if ns == ew then return nil, h end
    if ns > ew then return (h[3] > h[1]) and 3 or 1, h end
    return (h[4] > h[2]) and 4 or 2, h
end

-- the contract the computer picks for declarer d (seeing both hands of the side): level, strain
function R.autoContract(hands, d)
    local a, b = hands[d], hands[R.partner(d)]
    local H = R.hcp(a) + R.hcp(b)
    local La, Lb = R.lengths(a), R.lengths(b)
    local fit, fs = 0, nil
    for _, s in ipairs({ 1, 2, 3, 4 }) do -- majors first on a tie
        local n = La[s] + Lb[s]
        if n > fit then fit, fs = n, s end
    end
    local short = false
    for s = 1, 4 do if La[s] <= 1 or Lb[s] <= 1 then short = true end end
    local major = fs == 1 or fs == 2
    if fit >= 8 and major then
        local lvl = H >= 37 and 7 or (H >= 33 and 6 or (H >= 24 and 4 or (H >= 22 and 3 or 2)))
        return lvl, fs
    end
    if fit >= 8 and not major then
        if H >= 37 then return 7, fs end
        if H >= 33 then return 6, fs end
        if H >= 28 and short then return 5, fs end
        if H >= 25 then return 3, R.NT end
        if short then return (H >= 23 and 3 or 2), fs end
    end
    if H >= 37 then return 7, R.NT end
    if H >= 33 then return 6, R.NT end
    if H >= 25 then return 3, R.NT end
    if H >= 23 then return 2, R.NT end
    return 1, R.NT
end

function R.legal(hand, trick)
    if #trick == 0 then return hand end
    local led = trick[1].card.s
    local out = {}
    for _, c in ipairs(hand) do if c.s == led then out[#out + 1] = c end end
    if #out > 0 then return out end
    return hand
end
function R.isLegal(hand, trick, c)
    for _, d in ipairs(R.legal(hand, trick)) do if d == c then return true end end
    return false
end
-- index in trick of the winning play; trump = 1..4 or 5 (none)
function R.winner(trick, trump)
    local best = 1
    for i = 2, #trick do
        local a, b = trick[best].card, trick[i].card
        if b.s == a.s then
            if b.r > a.r then best = i end
        elseif b.s == trump then best = i end
    end
    return best
end

-- ---------------------------------------------------------------- scoring (duplicate bridge, no doubles)
function R.score(level, strain, tricks, vul)
    local need = level + 6
    if tricks < need then
        local down = need - tricks
        return -(down * (vul and 100 or 50)), false
    end
    local per = (strain == 1 or strain == 2) and 30 or ((strain == 5) and 30 or 20)
    local contract = level * per + (strain == 5 and 10 or 0)
    local pts = contract
    if contract >= 100 then pts = pts + (vul and 500 or 300) else pts = pts + 50 end
    if level == 6 then pts = pts + (vul and 750 or 500) elseif level == 7 then pts = pts + (vul and 1500 or 1000) end
    pts = pts + (tricks - need) * per
    return pts, true
end
-- vulnerability by deal number, as on duplicate boards 1..4: none, NS, EW, both
function R.vul(deal, side)
    local k = (deal - 1) % 4
    if k == 0 then return false end
    if k == 3 then return true end
    return (k == 1 and side == 1) or (k == 2 and side == 2)
end

-- ---------------------------------------------------------------- computer play
-- G = { hands, played = { cards }, trick = { {who, card} }, trump, declarer, dummy, dummyShown }
-- p = the player whose card it is (declarer also plays dummy's cards with its own view)
local function seen(G, viewer)
    -- cards the viewer knows the place of: played, own hand, dummy (once shown), and when declarer, the dummy too
    local k = {}
    for _, c in ipairs(G.played) do k[c] = true end
    for _, t in ipairs(G.trick) do k[t.card] = true end
    for _, c in ipairs(G.hands[viewer]) do k[c] = true end
    if G.dummyShown then for _, c in ipairs(G.hands[G.dummy]) do k[c] = true end end
    return k
end
-- every card of suit s higher than c either known (played / in view) or in our side's visible hands?
local function isTop(G, viewer, c)
    local k = seen(G, viewer)
    for _, h in ipairs(G.hands) do
        for _, d in ipairs(h) do
            if d.s == c.s and d.r > c.r and not k[d] then return false end
        end
    end
    -- higher cards held by the other side in view (dummy) beat it too
    local vs = R.side(viewer)
    if G.dummyShown and R.side(G.dummy) ~= vs then
        for _, d in ipairs(G.hands[G.dummy]) do if d.s == c.s and d.r > c.r then return false end end
    end
    return true
end
R.isTop = isTop
local function lowest(list) local b for _, c in ipairs(list) do if not b or c.r < b.r then b = c end end return b end
local function highest(list) local b for _, c in ipairs(list) do if not b or c.r > b.r then b = c end end return b end
local function bySuit(list)
    local t = { {}, {}, {}, {} }
    for _, c in ipairs(list) do table.insert(t[c.s], c) end
    for s = 1, 4 do table.sort(t[s], function(a, b) return a.r > b.r end) end
    return t
end
-- are opponents of viewer's side still holding trumps? (unknown trumps count as theirs for declarer's side)
local function enemyTrumps(G, viewer)
    if G.trump == R.NT then return 0 end
    local k = seen(G, viewer)
    local n = 0
    for _, h in ipairs(G.hands) do for _, d in ipairs(h) do if d.s == G.trump and not k[d] then n = n + 1 end end end
    return n
end

local function chooseLead(G, p, hand)
    local trump = G.trump
    local S = bySuit(hand)
    local declSide = R.side(p) == R.side(G.declarer)
    -- declarer: draw trumps while the opponents have some and we hold the top one
    if declSide and trump ~= R.NT and #S[trump] > 0 and enemyTrumps(G, p) > 0 then
        local t = S[trump][1]
        if isTop(G, p, t) then return t end
        local partnerTrumps = #G.hands[R.partner(p)] > 0 and #bySuit(G.hands[R.partner(p)])[trump] or 0
        if #S[trump] + partnerTrumps >= 8 then return S[trump][#S[trump]] end
    end
    -- cash a sure winner outside trumps
    for s = 1, 4 do
        if s ~= trump and #S[s] > 0 and isTop(G, p, S[s][1]) then return S[s][1] end
    end
    if not declSide then
        -- defenders: return partner's suit
        if G.partnerLed and G.partnerLed[p] then
            local s = G.partnerLed[p]
            if #S[s] > 0 then return #S[s] >= 3 and S[s][#S[s]] or S[s][1] end
        end
        -- top of a sequence (A-K, K-Q, Q-J, J-10)
        for s = 1, 4 do
            if s ~= trump and #S[s] >= 2 and S[s][1].r >= 11 and S[s][2].r == S[s][1].r - 1 then return S[s][1] end
        end
    end
    -- else the fourth best (or lowest) of the longest suit, not trumps unless only trumps are left
    local bestS, bl
    for s = 1, 4 do
        if s ~= trump or declSide then
            if #S[s] > 0 and (not bl or #S[s] > bl) then bestS, bl = s, #S[s] end
        end
    end
    if not bestS then bestS = trump end
    local suit = S[bestS]
    if #suit >= 4 then return suit[4] end
    return suit[#suit]
end

function R.choose(G, p)
    local hand = G.hands[p]
    local trick = G.trick
    local legal = R.legal(hand, trick)
    if #legal == 1 then return legal[1] end
    local trump = G.trump
    if #trick == 0 then return chooseLead(G, p, hand) end
    local led = trick[1].card.s
    local w = R.winner(trick, trump)
    local wc = trick[w].card
    local partnerWins = R.side(trick[w].who) == R.side(p)
    local last = #trick == 3
    -- cards that would win the trick now
    local winners = {}
    for _, c in ipairs(legal) do
        local t2 = {}
        for i, t in ipairs(trick) do t2[i] = t end
        t2[#t2 + 1] = { who = p, card = c }
        if R.winner(t2, trump) == #t2 then winners[#winners + 1] = c end
    end
    local function cheapest(list)
        local b
        for _, c in ipairs(list) do
            local v = c.r + ((c.s == trump) and 100 or 0)
            if not b or v < b[2] then b = { c, v } end
        end
        return b and b[1]
    end
    local function discard()
        -- the lowest card from the weakest side suit (never a trump if avoidable)
        local S = bySuit(legal)
        local pick
        for s = 1, 4 do
            if s ~= trump and #S[s] > 0 then
                local c = S[s][#S[s]]
                local keep = isTop(G, p, S[s][1]) and 10 or 0
                local v = c.r + keep - #S[s]
                if not pick or v < pick[2] then pick = { c, v } end
            end
        end
        return pick and pick[1] or cheapest(legal)
    end
    local following = legal[1].s == led
    if partnerWins then
        -- partner has it: play low (unless partner's card can still be beaten and we can top it cheaply in 3rd seat)
        if not last and #trick == 2 and not isTop(G, p, wc) and wc.s == led and following then
            local over = {}
            for _, c in ipairs(winners) do if c.s == led then over[#over + 1] = c end end
            local top = highest(over)
            if top and isTop(G, p, top) then return cheapest(over) end
        end
        return following and lowest(legal) or discard()
    end
    if following then
        if #winners > 0 then
            if last then return cheapest(winners) end
            if #trick == 1 then
                -- second hand low, unless we hold the top card or an honour was led and we can cover it
                local top = highest(winners)
                if isTop(G, p, top) and top.r >= 13 then return top end
                if trick[1].card.r >= 11 then return cheapest(winners) end
                return lowest(legal)
            end
            -- third hand high (the cheapest card that is likely to hold)
            local best
            for _, c in ipairs(winners) do if isTop(G, p, c) and (not best or c.r < best.r) then best = c end end
            return best or highest(winners)
        end
        return lowest(legal)
    end
    -- can't follow: ruff if it wins, else discard
    if #winners > 0 then return cheapest(winners) end
    return discard()
end
return R
