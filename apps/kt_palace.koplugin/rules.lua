-- Palace (a.k.a. Shithead): get rid of your hand, then your three face-up cards, then your three blind ones.
-- A card is { r = 1..13 (A = 1), s = 1..4 }. 2 resets the pile, 10 burns it, four of a rank in a row burn it.
local R = {}
-- strength: 3 lowest … K, A highest; 2 and 10 play on anything
function R.pw(c)
    if c.r == 2 then return 0 end
    if c.r == 1 then return 12 end
    return c.r - 2
end
local pw = R.pw
function R.special(c) return c.r == 2 or c.r == 10 end
function R.canPlay(c, pile)
    if R.special(c) then return true end
    local top = pile[#pile]
    return not top or pw(c) >= pw(top)
end
function R.sort(h) table.sort(h, function(a, b) local x, y = R.special(a) and 20 + a.r or pw(a), R.special(b) and 20 + b.r or pw(b) if x ~= y then return x < y end return a.s < b.s end) end
-- s = { n, players = { {hand, up = {c,c,c}, down = {c,c,c}} }, deck, pile, burned, turn, out = {order}, msg }
function R.new(n)
    local d = {}
    for su = 1, 4 do for r = 1, 13 do d[#d + 1] = { r = r, s = su } end end
    for i = #d, 2, -1 do local j = math.random(i) d[i], d[j] = d[j], d[i] end
    local s = { n = n, players = {}, deck = d, pile = {}, burned = 0, out = {} }
    for p = 1, n do
        local P = { hand = {}, up = {}, down = {} }
        for k = 1, 3 do P.down[k] = table.remove(d) end
        for k = 1, 3 do P.up[k] = table.remove(d) end
        for k = 1, 3 do P.hand[k] = table.remove(d) end
        R.sort(P.hand)
        s.players[p] = P
    end
    return s
end
-- which cards p plays from now: "hand", "up", "down" or nil (finished)
function R.source(s, p)
    local P = s.players[p]
    if #P.hand > 0 then return "hand" end
    for k = 1, 3 do if P.up[k] then return "up" end end
    for k = 1, 3 do if P.down[k] then return "down" end end
end
function R.isOut(s, p) for _, q in ipairs(s.out) do if q == p then return true end end return false end
function R.nextPlayer(s, p)
    for i = 1, s.n do
        local q = (p + i - 1) % s.n + 1
        if not R.isOut(s, q) then return q end
    end
end
-- the player with the lowest normal card in hand starts
function R.first(s)
    local best, bp
    for p = 1, s.n do for _, c in ipairs(s.players[p].hand) do
        local v = R.special(c) and 99 or pw(c)
        if not best or v < best then best, bp = v, p end
    end end
    return bp or 1
end
-- the computer's swap: the best three of hand + face-up go face up
function R.swapAI(P)
    local all = {}
    for _, c in ipairs(P.hand) do all[#all + 1] = c end
    for k = 1, 3 do all[#all + 1] = P.up[k] end
    local function val(c) return c.r == 10 and 30 or (c.r == 2 and 25 or pw(c)) end
    table.sort(all, function(a, b) return val(a) > val(b) end)
    P.up = { all[1], all[2], all[3] }
    P.hand = { all[4], all[5], all[6] }
    R.sort(P.hand)
end
local function burnCheck(pile)
    local top = pile[#pile]
    if top.r == 10 then return true end
    if #pile >= 4 then
        for i = #pile - 3, #pile do if pile[i].r ~= top.r then return false end end
        return true
    end
    return false
end
local function finishCheck(s, p)
    if not R.source(s, p) and not R.isOut(s, p) then s.out[#s.out + 1] = p end
end
-- play cards from the source: list of indexes (hand indexes or slot numbers). returns "burn" | "next"
function R.play(s, p, idx)
    local P = s.players[p]
    local src = R.source(s, p)
    local cards = {}
    if src == "hand" then
        table.sort(idx, function(a, b) return a > b end)
        for _, i in ipairs(idx) do cards[#cards + 1] = table.remove(P.hand, i) end
    else
        for _, i in ipairs(idx) do cards[#cards + 1] = P[src][i]; P[src][i] = nil end
    end
    for _, c in ipairs(cards) do s.pile[#s.pile + 1] = c end
    s.lastPlay = { by = p, cards = cards }
    while #P.hand < 3 and #s.deck > 0 do P.hand[#P.hand + 1] = table.remove(s.deck) end
    R.sort(P.hand)
    local burn = burnCheck(s.pile)
    if burn then s.burned = s.burned + #s.pile; s.pile = {} end
    finishCheck(s, p)
    if burn and not R.isOut(s, p) then s.turn = p return "burn" end
    s.turn = R.nextPlayer(s, p)
    return burn and "burn" or "next"
end
function R.pickUp(s, p)
    local P = s.players[p]
    for _, c in ipairs(s.pile) do P.hand[#P.hand + 1] = c end
    s.pile = {}
    s.lastPlay = nil
    R.sort(P.hand)
    s.turn = R.nextPlayer(s, p)
end
-- a blind card: it is played if it can be, otherwise it goes up with the pile. returns the card and ok
function R.flip(s, p, k)
    local P = s.players[p]
    local c = P.down[k]
    if R.canPlay(c, s.pile) then
        local res = R.play(s, p, { k })
        return c, true, res
    end
    P.down[k] = nil
    s.pile[#s.pile + 1] = c
    R.pickUp(s, p)
    return c, false
end
function R.over(s) return #s.out >= s.n - 1 end
-- the computer's move: { kind = "play", idx } | { kind = "flip", k } | { kind = "pick" }
function R.choose(s, p)
    local P = s.players[p]
    local src = R.source(s, p)
    if src == "down" then
        local ks = {}
        for k = 1, 3 do if P.down[k] then ks[#ks + 1] = k end end
        return { kind = "flip", k = ks[math.random(#ks)] }
    end
    local list = src == "hand" and P.hand or P.up
    local groups = {}
    for i = 1, (src == "hand" and #list or 3) do
        local c = list[i]
        if c and R.canPlay(c, s.pile) then
            groups[c.r] = groups[c.r] or {}
            table.insert(groups[c.r], i)
        end
    end
    local best, bv
    for r, g in pairs(groups) do
        local c = list[g[1]]
        local v
        if c.r == 10 then v = 40 - math.min(#s.pile, 10) * 2
        elseif c.r == 2 then v = 30
        else v = pw(c) - #g * 0.5 end
        -- finishing four of a kind burns the pile: very good
        local same = 0
        for i = #s.pile, 1, -1 do if s.pile[i].r == r then same = same + 1 else break end end
        if same + #g >= 4 and r ~= 10 then v = v - 20 end
        if not bv or v < bv then best, bv = g, v end
    end
    if not best then return { kind = "pick" } end
    -- play one special at a time; the rest of a set together
    local c = list[best[1]]
    if R.special(c) then return { kind = "play", idx = { best[1] } } end
    return { kind = "play", idx = best }
end
return R
