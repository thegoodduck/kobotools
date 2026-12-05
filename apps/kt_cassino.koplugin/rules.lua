-- Cassino rules (two players). Card { r = 1..13 (A..K), s = 1..4 (♠ ♥ ♦ ♣) }.
-- The table is a list of items { cards = {...}, val = n, build = true|nil, owner = p|nil }.
local R = {}
local function val(c) return c.r end
local function face(c) return c.r > 10 end
R.SUIT = { "♠", "♥", "♦", "♣" }
local NAMES = { "A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K" }
function R.name(c) return NAMES[c.r] .. R.SUIT[c.s] end
function R.itemName(it)
    if it.build then return "build of " .. it.val end
    return R.name(it.cards[1])
end

function R.newHand()
    local deck = {}
    for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
    for i = #deck, 2, -1 do local j = math.random(i) deck[i], deck[j] = deck[j], deck[i] end
    local s = { deck = deck, hands = { {}, {}, }, table = {}, piles = { {}, {} }, sweeps = { 0, 0 }, last = nil }
    for _ = 1, 4 do s.table[#s.table + 1] = { cards = { table.remove(deck) }, val = 0 } end
    for _, it in ipairs(s.table) do it.val = it.cards[1].r end
    R.dealRound(s)
    return s
end
function R.dealRound(s)
    for _ = 1, 4 do for p = 1, 2 do s.hands[p][#s.hands[p] + 1] = table.remove(s.deck) end end
end

-- groups of table items a numeric card of value v takes: as many cards as possible, in disjoint sets summing to v
local function bestCapture(items, v)
    local cand = {}
    for i, it in ipairs(items) do
        local f = not it.build and face(it.cards[1])
        if not f and it.val <= v then cand[#cand + 1] = i end
    end
    local sets = {}
    local n = #cand
    for m = 1, 2 ^ n - 1 do
        local sum, idx = 0, {}
        for b = 0, n - 1 do
            if math.floor(m / 2 ^ b) % 2 == 1 then sum = sum + items[cand[b + 1]].val; idx[#idx + 1] = cand[b + 1] end
        end
        if sum == v then sets[#sets + 1] = idx end
    end
    local best, bestN = nil, 0
    local function cards(list) local k = 0 for _, i in ipairs(list) do k = k + #items[i].cards end return k end
    local function rec(start, used, chosen)
        local k = cards(chosen)
        if k > bestN then best, bestN = { unpack(chosen) }, k end
        for j = start, #sets do
            local ok = true
            for _, i in ipairs(sets[j]) do if used[i] then ok = false break end end
            if ok then
                for _, i in ipairs(sets[j]) do used[i] = true; chosen[#chosen + 1] = i end
                rec(j + 1, used, chosen)
                for _ = 1, #sets[j] do local i = table.remove(chosen) used[i] = nil end
            end
        end
    end
    rec(1, {}, {})
    return best
end

-- every action for player p playing hand card c:
-- { kind = "take", idx = {table indexes} } | { kind = "build", idx = i, to = v } | { kind = "trail" }
function R.actions(s, p, c)
    local out = {}
    local items = s.table
    if face(c) then
        -- court cards take one card of the same rank
        for i, it in ipairs(items) do
            if not it.build and it.cards[1].r == c.r then out[#out + 1] = { kind = "take", idx = { i } } break end
        end
    else
        local best = bestCapture(items, c.r)
        if best then table.sort(best); out[#out + 1] = { kind = "take", idx = best } end
        -- build: onto a plain card or a build, making a value you hold another card of
        for i, it in ipairs(items) do
            local okItem = it.build or not face(it.cards[1])
            local nv = it.val + c.r
            if okItem and nv <= 10 then
                local hold = false
                local used = false
                for _, h in ipairs(s.hands[p]) do
                    if h == c and not used then used = true
                    elseif h.r == nv then hold = true end
                end
                if hold then out[#out + 1] = { kind = "build", idx = i, to = nv } end
            end
        end
    end
    -- you may not trail while you own a build
    local owns = false
    for _, it in ipairs(items) do if it.build and it.owner == p then owns = true end end
    if not owns then out[#out + 1] = { kind = "trail" } end
    -- the last card that can take one of your builds must be kept for it
    local mine = {}
    for i, it in ipairs(items) do if it.build and it.owner == p and it.val == c.r then mine[#mine + 1] = i end end
    if #mine > 0 then
        local same = 0
        for _, h in ipairs(s.hands[p]) do if h.r == c.r then same = same + 1 end end
        if same == 1 then
            local keep = {}
            for _, a in ipairs(out) do
                local ok = false
                if a.kind == "take" then
                    for _, i in ipairs(a.idx) do if i == mine[1] then ok = true end end
                end
                if ok then keep[#keep + 1] = a end
            end
            out = keep
        end
    end
    return out
end

-- can p make any move at all? (an owner of builds always has a capturing card)
function R.anyAction(s, p)
    for _, c in ipairs(s.hands[p]) do if #R.actions(s, p, c) > 0 then return true end end
    return false
end

function R.apply(s, p, c, a)
    for i, h in ipairs(s.hands[p]) do if h == c then table.remove(s.hands[p], i) break end end
    local res = {}
    if a.kind == "take" then
        local taken = { c }
        local keep = {}
        local set = {}
        for _, i in ipairs(a.idx) do set[i] = true end
        for i, it in ipairs(s.table) do
            if set[i] then for _, x in ipairs(it.cards) do taken[#taken + 1] = x end
            else keep[#keep + 1] = it end
        end
        s.table = keep
        for _, x in ipairs(taken) do s.piles[p][#s.piles[p] + 1] = x end
        s.last = p
        res.taken = #taken
        -- a sweep: the table is cleared (not on the very last card of the deal)
        local lastPlay = #s.deck == 0 and #s.hands[1] == 0 and #s.hands[2] == 0
        if #s.table == 0 and not lastPlay then s.sweeps[p] = s.sweeps[p] + 1; res.sweep = true end
    elseif a.kind == "build" then
        local it = s.table[a.idx]
        local cards = { unpack(it.cards) }
        cards[#cards + 1] = c
        s.table[a.idx] = { cards = cards, val = a.to, build = true, owner = p }
    else
        s.table[#s.table + 1] = { cards = { c }, val = c.r }
    end
    return res
end

-- end of the deck: the last player to take gets what is left
function R.finish(s)
    if s.last then
        for _, it in ipairs(s.table) do for _, x in ipairs(it.cards) do s.piles[s.last][#s.piles[s.last] + 1] = x end end
        s.table = {}
    end
end

function R.score(s)
    local sc = { { total = 0 }, { total = 0 } }
    local n = { #s.piles[1], #s.piles[2] }
    local sp = { 0, 0 }
    for p = 1, 2 do
        local t = sc[p]
        t.aces, t.big, t.little = 0, 0, 0
        for _, c in ipairs(s.piles[p]) do
            if c.s == 1 then sp[p] = sp[p] + 1 end
            if c.r == 1 then t.aces = t.aces + 1 end
            if c.r == 10 and c.s == 3 then t.big = 2 end
            if c.r == 2 and c.s == 1 then t.little = 1 end
        end
        t.sweeps = s.sweeps[p]
    end
    for p = 1, 2 do
        local t = sc[p]
        t.cards = n[p] > n[3 - p] and 3 or 0
        t.spades = sp[p] > sp[3 - p] and 1 or 0
        t.total = t.cards + t.spades + t.aces + t.big + t.little + t.sweeps
        t.ncards, t.nspades = n[p], sp[p]
    end
    return sc
end

-- the computer: value each action, and keep a card to take its own builds
local function worth(c) return 1 + (c.s == 1 and 0.4 or 0) + (c.r == 1 and 2 or 0) + ((c.r == 10 and c.s == 3) and 4 or 0) + ((c.r == 2 and c.s == 1) and 2 or 0) end
function R.choose(s, p)
    local best, bscore
    local ownBuild = {}
    for _, it in ipairs(s.table) do if it.build and it.owner == p then ownBuild[it.val] = true end end
    for _, c in ipairs(s.hands[p]) do
        for _, a in ipairs(R.actions(s, p, c)) do
            local sc
            if a.kind == "take" then
                sc = worth(c) + 5
                for _, i in ipairs(a.idx) do for _, x in ipairs(s.table[i].cards) do sc = sc + worth(x) end end
                if #a.idx == #s.table then sc = sc + 4 end
            elseif a.kind == "build" then
                local it = s.table[a.idx]
                sc = 3 + worth(c)
                for _, x in ipairs(it.cards) do sc = sc + worth(x) * 0.8 end
                -- raising the opponent's build steals it
                if it.build and it.owner ~= p then sc = sc + 2 end
            else
                -- trail: cheap cards, never the one that takes our build
                sc = -worth(c) - (ownBuild[c.r] and 50 or 0)
                -- don't hand the opponent an easy sweep
                local sum = c.r
                for _, it in ipairs(s.table) do sum = sum + (it.build and it.val or (face(it.cards[1]) and 99 or it.val)) end
                if sum <= 10 then sc = sc - 3 end
                if c.r > 10 then sc = sc + 0.5 end
            end
            -- keep the card that takes our own build in hand unless we're taking with it
            if ownBuild[c.r] and a.kind ~= "take" then sc = sc - 20 end
            if not best or sc > bscore then best, bscore = { c, a }, sc end
        end
    end
    return best[1], best[2]
end
return R
