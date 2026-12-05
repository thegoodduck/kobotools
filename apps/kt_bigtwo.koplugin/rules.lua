-- Big Two rules. A card is { v = 1..13 (3 low … A = 12, 2 = 13), s = 1..4 (♦ ♣ ♥ ♠) }; id = (v - 1) * 4 + s.
local R = {}
function R.id(c) return (c.v - 1) * 4 + c.s end
-- K.card wants rank A = 1 … K = 13 and suit index into { ♠, ♥, ♦, ♣ }
R.KRANK = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 1, 2 }
R.KSUIT = { 3, 4, 2, 1 }
R.NAME = { "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A", "2" }
R.SUIT = { "♦", "♣", "♥", "♠" }
local FIVE = { "straight", "flush", "full house", "four of a kind", "straight flush" }

local function sortCards(cs) table.sort(cs, function(a, b) return R.id(a) < R.id(b) end) return cs end
R.sort = sortCards

-- what a set of cards is: { n, kind, key } or nil if it isn't a legal play
function R.classify(cs)
    local n = #cs
    if n == 0 or n == 4 or n > 5 then return nil end
    local s = sortCards({ unpack(cs) })
    local top = R.id(s[n])
    if n == 1 then return { n = 1, kind = "single", key = top } end
    if n <= 3 then
        for i = 2, n do if s[i].v ~= s[1].v then return nil end end
        return { n = n, kind = n == 2 and "pair" or "three of a kind", key = top }
    end
    local flush = true
    for i = 2, 5 do if s[i].s ~= s[1].s then flush = false end end
    local straight = true
    for i = 2, 5 do if s[i].v ~= s[i - 1].v + 1 then straight = false end end
    if s[5].v == 13 then straight = false end -- 2s don't go in straights
    local cnt = {}
    for _, c in ipairs(s) do cnt[c.v] = (cnt[c.v] or 0) + 1 end
    local three, four, pair
    for v, k in pairs(cnt) do
        if k == 3 then three = v elseif k == 4 then four = v elseif k == 2 then pair = v end
    end
    local t, key
    if straight and flush then t, key = 5, top
    elseif four then t, key = 4, four
    elseif three and pair then t, key = 3, three
    elseif flush then t, key = 2, top
    elseif straight then t, key = 1, top
    else return nil end
    return { n = 5, kind = FIVE[t], key = t * 1000 + key }
end

function R.beats(a, b)
    if not b then return true end
    return a.n == b.n and a.key > b.key
end

function R.describe(cs)
    local k = R.classify(cs)
    if not k then return "?" end
    local s = sortCards({ unpack(cs) })
    if k.n == 1 then return R.NAME[s[1].v] .. R.SUIT[s[1].s] end
    if k.n == 2 then return "pair of " .. R.NAME[s[1].v] .. "s" end
    if k.n == 3 then return "three " .. R.NAME[s[1].v] .. "s" end
    return k.kind .. " to " .. R.NAME[s[5].v]
end

-- every legal play from a hand (lists of cards), with its class
function R.plays(hand)
    local out = {}
    local h = sortCards({ unpack(hand) })
    local n = #h
    for i = 1, n do out[#out + 1] = { h[i] } end
    for i = 1, n do for j = i + 1, n do
        if h[i].v == h[j].v then out[#out + 1] = { h[i], h[j] } end
        for k = j + 1, n do
            if h[i].v == h[j].v and h[j].v == h[k].v then out[#out + 1] = { h[i], h[j], h[k] } end
        end
    end end
    if n >= 5 then
        local idx = { 1, 2, 3, 4, 5 }
        while true do
            local cs = { h[idx[1]], h[idx[2]], h[idx[3]], h[idx[4]], h[idx[5]] }
            if R.classify(cs) then out[#out + 1] = cs end
            local p = 5
            while p >= 1 and idx[p] == n - 5 + p do p = p - 1 end
            if p < 1 then break end
            idx[p] = idx[p] + 1
            for q = p + 1, 5 do idx[q] = idx[q - 1] + 1 end
        end
    end
    local res = {}
    for _, cs in ipairs(out) do res[#res + 1] = { cards = cs, cls = R.classify(cs) } end
    return res
end

local function has(cs, v, s) for _, c in ipairs(cs) do if c.v == v and c.s == s then return true end end return false end
R.has = has

-- the computer's choice. table = class to beat (nil when leading), first = must include 3♦,
-- danger = an opponent is down to one card
function R.choose(hand, tbl, first, danger, nextLeft)
    local all = R.plays(hand)
    local cands = {}
    for _, p in ipairs(all) do
        if R.beats(p.cls, tbl) and (not first or has(p.cards, 1, 1)) then cands[#cands + 1] = p end
    end
    if #cands == 0 then return nil end
    -- how much a play wrecks the hand: cards taken out of pairs / triples count against it
    local cnt = {}
    for _, c in ipairs(hand) do cnt[c.v] = (cnt[c.v] or 0) + 1 end
    local function cost(p)
        local used = {}
        for _, c in ipairs(p.cards) do used[c.v] = (used[c.v] or 0) + 1 end
        local breaks = 0
        for v, k in pairs(used) do if cnt[v] > k then breaks = breaks + 1 end end
        local hi = 0
        for _, c in ipairs(p.cards) do hi = math.max(hi, c.v) end
        return breaks, hi
    end
    local best, bscore
    for _, p in ipairs(cands) do
        local breaks, hi = cost(p)
        local score
        if not tbl then
            -- leading: shed many low cards at once
            score = -p.cls.n * 6 + hi * 2 + breaks * 8
            if #hand == p.cls.n then score = -1000 end
        else
            score = (p.cls.key % 1000) / 4 + breaks * 10
            if p.cls.n == 5 then score = p.cls.key / 40 + breaks * 4 end
            -- keep the 2s for when they matter
            if hi == 13 and #hand > 6 and not danger then score = score + 30 end
        end
        -- someone is about to go out: hit hard with singles
        if danger and p.cls.n == 1 then score = -p.cls.key end
        if not best or score < bscore then best, bscore = p, score end
    end
    -- following: sometimes pass rather than spend a 2 early
    if tbl and bscore and bscore > 40 and #hand > 7 and not danger then return nil end
    return best.cards
end

function R.deal()
    local deck = {}
    for v = 1, 13 do for s = 1, 4 do deck[#deck + 1] = { v = v, s = s } end end
    for i = #deck, 2, -1 do local j = math.random(i) deck[i], deck[j] = deck[j], deck[i] end
    local hands = { {}, {}, {}, {} }
    for i, c in ipairs(deck) do table.insert(hands[(i - 1) % 4 + 1], c) end
    for p = 1, 4 do sortCards(hands[p]) end
    return hands
end
return R
