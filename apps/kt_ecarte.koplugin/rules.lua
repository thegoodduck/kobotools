-- Écarté rules and computer player (pure functions; cards are { r = 7..14, s = 1..4 }, A = 14)
local R = {}
-- trick order: K Q J A 10 9 8 7
R.PW = { [13] = 8, [12] = 7, [11] = 6, [14] = 5, [10] = 4, [9] = 3, [8] = 2, [7] = 1 }
function R.deck()
    local d = {}
    for s = 1, 4 do for r = 7, 14 do d[#d + 1] = { r = r, s = s } end end
    return d
end
-- does card b beat card a, a being the best so far of a trick led in suit `led`?
function R.beats(b, a, trump)
    if b.s == a.s then return R.PW[b.r] > R.PW[a.r] end
    return b.s == trump
end
-- legal plays (indexes) for hand h when `lead` was led (nil when leading):
-- follow suit and win if you can; with none of the suit, trump if you can; else anything
function R.legal(h, lead, trump)
    local out = {}
    if not lead then for i = 1, #h do out[i] = i end return out end
    local follow, win = {}, {}
    for i, c in ipairs(h) do
        if c.s == lead.s then
            follow[#follow + 1] = i
            if R.PW[c.r] > R.PW[lead.r] then win[#win + 1] = i end
        end
    end
    if #win > 0 then return win end
    if #follow > 0 then return follow end
    if lead.s ~= trump then
        for i, c in ipairs(h) do if c.s == trump then out[#out + 1] = i end end
        if #out > 0 then return out end
    end
    for i = 1, #h do out[i] = i end
    return out
end
-- exact play-out with both hands known: returns tricks p1 takes from here (p1 = "me", mover = 1 or 2)
local function search(h, lead, leadBy, mover, trump, me)
    if #h[1] == 0 and #h[2] == 0 then return 0 end
    local hand = h[mover]
    local best, bi
    for _, i in ipairs(R.legal(hand, lead, trump)) do
        local c = table.remove(hand, i)
        local v
        if not lead then v = search(h, c, mover, 3 - mover, trump, me)
        else
            local w = R.beats(c, lead, trump) and mover or leadBy
            v = (w == me and 1 or 0) + search(h, nil, nil, w, trump, me)
        end
        table.insert(hand, i, c)
        if not best or (mover == me and v > best) or (mover ~= me and v < best) then best, bi = v, i end
    end
    return best, bi
end
R.search = search
-- value of taking t tricks out of 5 (for the side that wants them): the point, or two for all five
local function worth(t) if t == 5 then return 2 elseif t >= 3 then return 1 elseif t == 0 then return -2 else return -1 end end
R.worth = worth
local function key(c) return c.s * 16 + c.r end
-- unknown cards for a player: the deck minus what they can see
function R.unseen(seen)
    local out = {}
    for _, c in ipairs(R.deck()) do if not seen[key(c)] then out[#out + 1] = c end end
    return out
end
R.key = key
local function shuffle(t) for a = #t, 2, -1 do local b = math.random(a) t[a], t[b] = t[b], t[a] end end
-- sample opponent hands of size n from pool that respect voids (void[s] = true: they can't hold suit s)
local function sample(pool, n, void)
    for _ = 1, 30 do
        shuffle(pool)
        local out = {}
        for _, c in ipairs(pool) do
            if not (void and void[c.s]) then out[#out + 1] = c if #out == n then return out end end
        end
    end
    local out = {}
    for k = 1, n do out[k] = pool[k] end
    return out
end
R.sample = sample
-- chance-ish value of a hand before play: average worth of the exact play-out over sampled opponents.
-- leader = 1 if `hand` leads. Returns expected worth for hand's owner.
function R.handValue(hand, trump, pool, leader, n)
    local tot = 0
    n = n or 24
    for _ = 1, n do
        local opp = sample(pool, 5)
        local h = { {}, {} }
        for i, c in ipairs(hand) do h[1][i] = c end
        for i, c in ipairs(opp) do h[2][i] = c end
        local t = search(h, nil, nil, leader, trump, 1)
        tot = tot + worth(t)
    end
    return tot / n
end
-- choose a card: average over sampled opponent hands of the exact play-out
-- mine = my hand, oppN = their card count, pool = unseen cards, lead = led card or nil,
-- leadBy (2 = opponent led), void = suits the opponent showed out of, have = tricks so far {me, them}
function R.choose(mine, oppN, pool, lead, trump, void, have, n)
    local ok = R.legal(mine, lead, trump)
    if #ok == 1 then return ok[1] end
    n = n or 30
    local score = {}
    for _, i in ipairs(ok) do score[i] = 0 end
    for _ = 1, n do
        local opp = sample(pool, oppN, void)
        for _, i in ipairs(ok) do
            local h = { {}, {} }
            for k, c in ipairs(mine) do h[1][k] = c end
            for k, c in ipairs(opp) do h[2][k] = c end
            local c = table.remove(h[1], i)
            local t
            if lead then
                local w = R.beats(c, lead, trump) and 1 or 2
                t = (w == 1 and 1 or 0) + search(h, nil, nil, w, trump, 1)
            else
                t = search(h, c, 1, 2, trump, 1)
            end
            score[i] = score[i] + worth(have[1] + t)
        end
    end
    local best, bv
    for _, i in ipairs(ok) do
        local v = score[i] - R.PW[mine[i].r] * 0.001 -- ties: keep the stronger card
        if not bv or v > bv then best, bv = i, v end
    end
    return best
end
-- cards to throw in an exchange: everything but trumps and kings/queens, at least one, at most `max`
function R.discards(hand, trump, max)
    local idx = {}
    for i, c in ipairs(hand) do
        if c.s ~= trump and c.r ~= 13 and not (c.r == 12 and false) then idx[#idx + 1] = i end
    end
    table.sort(idx, function(a, b) return R.PW[hand[a].r] < R.PW[hand[b].r] end)
    if #idx == 0 then
        -- all good cards: throw the weakest one anyway
        local w
        for i, c in ipairs(hand) do if not w or (c.s ~= trump and hand[w].s == trump) or ((c.s == trump) == (hand[w].s == trump) and R.PW[c.r] < R.PW[hand[w].r]) then w = i end end
        idx = { w }
    end
    while #idx > max do table.remove(idx) end
    return idx
end
return R
