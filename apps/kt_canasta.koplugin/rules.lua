-- Canasta for two (classic rules): two 52-card decks and four jokers, 15 cards each, draw two and discard one.
-- A card is { r = 0 (joker) or 1..13 (A..K), s = 1..4 (K.SUITS order ♠ ♥ ♦ ♣) }.
-- Melds belong to a side: melds[p][rank] = list of cards (naturals of that rank plus wild cards).
local R = {}
R.GOAL = 5000
R.NEED_CANASTAS = 2
R.NAMES = { [0] = "jokers", "aces", "2s", "3s", "4s", "5s", "6s", "7s", "8s", "9s", "10s", "jacks", "queens", "kings" }

function R.isWild(c) return c.r == 0 or c.r == 2 end
function R.isRed3(c) return c.r == 3 and (c.s == 2 or c.s == 3) end
function R.isBlack3(c) return c.r == 3 and (c.s == 1 or c.s == 4) end
function R.value(c)
    if c.r == 0 then return 50 end
    if c.r == 2 or c.r == 1 then return 20 end
    if c.r >= 8 then return 10 end
    return 5 -- 3 (black) to 7
end
-- the smallest first meld, by the side's score so far
function R.minMeld(score)
    if score < 0 then return 15 elseif score < 1500 then return 50 elseif score < 3000 then return 90 end
    return 120
end
local function shuffle(t)
    for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end
    return t
end
function R.sortHand(h)
    -- 3, 4 … K, A, then the wild 2s and jokers
    local function key(c) if c.r == 0 then return 16 elseif c.r == 2 then return 15 elseif c.r == 1 then return 14 end return c.r end
    table.sort(h, function(a, b) local ka, kb = key(a), key(b) if ka ~= kb then return ka < kb end return a.s < b.s end)
end

-- red threes go face up at once and are replaced from the stock; returns the ones laid
local function layRed3(S, p)
    local laid = {}
    local h = S.hands[p]
    local i = 1
    while i <= #h do
        if R.isRed3(h[i]) then
            local c = table.remove(h, i)
            table.insert(S.red3[p], c); laid[#laid + 1] = c
            if #S.stock > 0 then table.insert(h, table.remove(S.stock)) end
            i = 1
        else i = i + 1 end
    end
    return laid
end
R.layRed3 = layRed3

function R.newHand(scores, first)
    local deck = {}
    for _ = 1, 2 do
        for s = 1, 4 do for r = 1, 13 do deck[#deck + 1] = { r = r, s = s } end end
        deck[#deck + 1] = { r = 0, s = 1 }; deck[#deck + 1] = { r = 0, s = 2 }
    end
    shuffle(deck)
    local S = { stock = deck, pile = {}, frozen = false, hands = { {}, {} }, melds = { {}, {} }, red3 = { {}, {} },
        scores = scores or { 0, 0 }, turn = first or 1, phase = "draw", wasMelded = { false, false } }
    for _ = 1, 15 do for p = 1, 2 do table.insert(S.hands[p], table.remove(S.stock)) end end
    for p = 1, 2 do layRed3(S, p); R.sortHand(S.hands[p]) end
    -- the upcard: a wild card or red three turned up freezes the pile and another card goes on it
    while true do
        local c = table.remove(S.stock)
        table.insert(S.pile, c)
        if R.isWild(c) or R.isRed3(c) then S.frozen = true else break end
    end
    return S
end

function R.hasMelded(S, p) return next(S.melds[p]) ~= nil end
function R.meldInfo(m, r)
    local nat, wild = 0, 0
    for _, c in ipairs(m) do if c.r == r then nat = nat + 1 else wild = wild + 1 end end
    return nat, wild
end
function R.canastas(S, p)
    local n, nat, mixed = 0, 0, 0
    for r, m in pairs(S.melds[p]) do
        if #m >= 7 then
            n = n + 1
            local _, w = R.meldInfo(m, r)
            if w == 0 then nat = nat + 1 else mixed = mixed + 1 end
        end
    end
    return n, nat, mixed
end

-- draw two from the stock (fewer if it runs out); red threes are laid and replaced.
-- Returns how many were drawn and how many red threes came, or nil when the stock was already empty (the hand ends).
function R.draw(S, p)
    if #S.stock == 0 then return nil end
    local n = 0
    for _ = 1, 2 do
        if #S.stock == 0 then break end
        table.insert(S.hands[p], table.remove(S.stock)); n = n + 1
    end
    local before = #S.red3[p]
    layRed3(S, p)
    R.sortHand(S.hands[p])
    S.phase = "play"
    S.wasMelded[p] = R.hasMelded(S, p)
    return n, #S.red3[p] - before
end

-- A plan is { [rank] = { nat = {cards}, wild = {cards} } }: cards from the hand added to (or starting) the side's melds.
-- top = the pile's top card when the plan goes with taking the pile (it joins its rank's meld).
-- Returns ok, error text, { points = , canastas = , handAfter = }.
function R.checkPlan(S, p, plan, top)
    local hand = #S.hands[p]
    local used, points = 0, 0
    local melded = R.hasMelded(S, p)
    local canastas = 0
    local ranks = {}
    for r in pairs(S.melds[p]) do ranks[r] = true end
    for r in pairs(plan) do ranks[r] = true end
    if top then ranks[top.r] = true end
    local any = false
    for r in pairs(ranks) do
        local g = plan[r] or { nat = {}, wild = {} }
        local m = S.melds[p][r]
        local en, ew = 0, 0
        if m then en, ew = R.meldInfo(m, r) end
        local an, aw = #g.nat, #g.wild
        if top and top.r == r then an = an + 1; points = points + R.value(top) end
        if an + aw > 0 then
            any = true
            if r == 0 or r == 2 then return false, "Wild cards can't make a meld of their own." end
            for _, c in ipairs(g.nat) do if c.r ~= r then return false, "That card doesn't belong with the " .. R.NAMES[r] .. "." end end
            for _, c in ipairs(g.wild) do if not R.isWild(c) then return false, "That card isn't wild." end end
            if r == 3 then
                if aw > 0 then return false, "Black threes can't be melded with wild cards." end
            end
            local n, w = en + an, ew + aw
            if not m and n < 2 then return false, "A new meld of " .. R.NAMES[r] .. " needs at least two natural " .. R.NAMES[r] .. "." end
            if not m and n + w < 3 then return false, "A meld of " .. R.NAMES[r] .. " needs at least three cards (add a wild card?)." end
            if w > 3 then return false, "The " .. R.NAMES[r] .. " can hold at most three wild cards." end
            used = used + #g.nat + aw
            for _, c in ipairs(g.nat) do points = points + R.value(c) end
            for _, c in ipairs(g.wild) do points = points + R.value(c) end
        end
        local total = en + ew + an + aw
        if total >= 7 then canastas = canastas + 1 end
    end
    if not any then return false, "Select the cards to meld." end
    local inHand, seen = {}, {}
    for _, c in ipairs(S.hands[p]) do inHand[c] = true end
    for _, g in pairs(plan) do
        for _, list in ipairs({ g.nat, g.wild }) do
            for _, c in ipairs(list) do
                if not inHand[c] or seen[c] then return false, "You don't have those cards." end
                seen[c] = true
            end
        end
    end
    local handAfter = hand - used + (top and (#S.pile - 1) or 0)
    if handAfter < 0 then return false, "You don't have those cards." end
    local canOut = canastas >= R.NEED_CANASTAS
    local g3 = plan[3]
    if g3 and #g3.nat > 0 and not (canOut and handAfter <= 1) then
        return false, "Black threes can only be melded as you go out."
    end
    if not canOut and handAfter < 2 then
        return false, "You need " .. R.NEED_CANASTAS .. " canastas to go out, so keep two cards: one to discard and one to hold."
    end
    if not melded then
        local need = R.minMeld(S.scores[p])
        if points < need then
            return false, string.format("Your first meld must be worth at least %d (this is %d). Select more melds together.", need, points)
        end
    end
    return true, nil, { points = points, canastas = canastas, handAfter = handAfter }
end

local function removeCard(h, c)
    for i, d in ipairs(h) do if d == c then return table.remove(h, i) end end
    for i, d in ipairs(h) do if d.r == c.r and d.s == c.s then return table.remove(h, i) end end
end
function R.applyPlan(S, p, plan)
    for r, g in pairs(plan) do
        if #g.nat + #g.wild > 0 then
            local m = S.melds[p][r] or {}
            S.melds[p][r] = m
            for _, c in ipairs(g.nat) do m[#m + 1] = removeCard(S.hands[p], c) end
            for _, c in ipairs(g.wild) do m[#m + 1] = removeCard(S.hands[p], c) end
        end
    end
end

function R.meld(S, p, plan)
    if S.phase ~= "play" then return false, "Draw first." end
    local ok, err = R.checkPlan(S, p, plan)
    if not ok then return false, err end
    R.applyPlan(S, p, plan)
    if #S.hands[p] == 0 then return true, nil, "out" end
    return true
end

-- can the pile be taken at all right now, and on what terms (for messages)
function R.pileTop(S) return S.pile[#S.pile] end
function R.pileFrozenFor(S, p) return S.frozen or not R.hasMelded(S, p) end
function R.takePile(S, p, plan, dry)
    if S.phase ~= "draw" then return false, "You have already drawn this turn." end
    local top = R.pileTop(S)
    if not top then return false, "The discard pile is empty." end
    if R.isBlack3(top) then return false, "A black three on top blocks the pile for this turn." end
    if R.isWild(top) then return false, "A wild card on top: the pile can't be taken until it's covered." end
    local r = top.r
    local g = plan[r] or { nat = {}, wild = {} }
    if R.pileFrozenFor(S, p) then
        if #g.nat < 2 then
            return false, (S.frozen and "The pile is frozen" or "Until your side has melded the pile is frozen") ..
                ": take it only with two natural cards matching the top card."
        end
    elseif not S.melds[p][r] and not (#g.nat >= 2 or (#g.nat >= 1 and #g.wild >= 1)) then
        return false, "To take the pile, select two cards that meld with the top card (two naturals, or one and a wild card)."
    end
    local ok, err, info = R.checkPlan(S, p, plan, top)
    if not ok then return false, err end
    if dry then return true, nil, info end
    table.remove(S.pile)
    S.wasMelded[p] = R.hasMelded(S, p)
    R.applyPlan(S, p, plan)
    local m = S.melds[p][r] or {}
    S.melds[p][r] = m
    table.insert(m, top)
    for _, c in ipairs(S.pile) do table.insert(S.hands[p], c) end
    local n = #S.pile
    S.pile = {}
    S.frozen = false
    R.sortHand(S.hands[p])
    S.phase = "play"
    return true, nil, n + 1
end

-- discard the hand's card i; returns ok, err, "out" when that was the last card
function R.discard(S, p, i)
    if S.phase ~= "play" then return false, "Draw first." end
    local h = S.hands[p]
    local c = h[i]
    if not c then return false, "No such card." end
    if #h == 1 and R.canastas(S, p) < R.NEED_CANASTAS then
        return false, "You need " .. R.NEED_CANASTAS .. " canastas to go out."
    end
    table.remove(h, i)
    table.insert(S.pile, c)
    if R.isWild(c) then S.frozen = true end
    if #h == 0 then return true, nil, "out" end
    S.turn = 3 - p
    S.phase = "draw"
    return true
end

-- the hand's score for both sides. out = the side that went out (nil when the stock ran out)
function R.score(S, out)
    local res = {}
    for p = 1, 2 do
        local t = { canasta = 0, red3 = 0, out = 0, melded = 0, hand = 0 }
        local _, nat, mixed = R.canastas(S, p)
        t.canasta = nat * 500 + mixed * 300
        local n3 = #S.red3[p]
        local r3 = n3 == 4 and 800 or n3 * 100
        t.red3 = R.hasMelded(S, p) and r3 or -r3
        if out == p then t.out = S.wasMelded[p] and 100 or 200 end
        for _, m in pairs(S.melds[p]) do for _, c in ipairs(m) do t.melded = t.melded + R.value(c) end end
        for _, c in ipairs(S.hands[p]) do t.hand = t.hand - R.value(c) end
        t.total = t.canasta + t.red3 + t.out + t.melded + t.hand
        res[p] = t
    end
    return res
end

-- ---------------------------------------------------------------- selection → plan
-- cards: list of hand cards picked by the player. Wild cards go first where a new meld needs them,
-- then to the biggest meld among the picked ranks (or, with no naturals picked, to target).
-- Returns plan or nil, error.
function R.planFrom(S, p, cards, top, target)
    local plan, wilds = {}, {}
    for _, c in ipairs(cards) do
        if R.isWild(c) then wilds[#wilds + 1] = c
        else
            plan[c.r] = plan[c.r] or { nat = {}, wild = {} }
            table.insert(plan[c.r].nat, c)
        end
    end
    if top and not plan[top.r] then plan[top.r] = { nat = {}, wild = {} } end
    local function size(r)
        local m = S.melds[p][r]
        local n = (m and #m or 0) + #plan[r].nat + #plan[r].wild + ((top and top.r == r) and 1 or 0)
        return n, m
    end
    local function wildIn(r)
        local m = S.melds[p][r]
        local w = 0
        if m then local _, ew = R.meldInfo(m, r); w = ew end
        return w + #plan[r].wild
    end
    local ranks = {}
    for r in pairs(plan) do ranks[#ranks + 1] = r end
    -- needs first: a new meld of two naturals needs one wild card
    table.sort(ranks, function(a, b) return a < b end)
    for _, r in ipairs(ranks) do
        local n = size(r)
        while n < 3 and #wilds > 0 and r ~= 3 do
            table.insert(plan[r].wild, table.remove(wilds)); n = n + 1
        end
    end
    if #wilds > 0 then
        if #ranks == 0 then
            if not target then return nil, "pick" end
            plan[target] = { nat = {}, wild = wilds }
            return plan
        end
        table.sort(ranks, function(a, b) return size(a) > size(b) end)
        for _, r in ipairs(ranks) do
            while #wilds > 0 and wildIn(r) < 3 and r ~= 3 do table.insert(plan[r].wild, table.remove(wilds)) end
        end
        if #wilds > 0 then return nil, "Too many wild cards: a meld can hold at most three." end
    end
    return plan
end

-- ---------------------------------------------------------------- computer player
local function countRanks(h)
    local nat, wild = {}, {}
    for _, c in ipairs(h) do
        if R.isWild(c) then wild[#wild + 1] = c
        else nat[c.r] = nat[c.r] or {}; table.insert(nat[c.r], c) end
    end
    return nat, wild
end
local function copyPlan(plan)
    local o = {}
    for r, g in pairs(plan) do
        o[r] = { nat = {}, wild = {} }
        for i, c in ipairs(g.nat) do o[r].nat[i] = c end
        for i, c in ipairs(g.wild) do o[r].wild[i] = c end
    end
    return o
end

-- The melds the computer would like to make now. goingOut = also use pairs and every wild card.
local function wantPlan(S, p, top, goingOut, reserve)
    local nat, wild = countRanks(S.hands[p])
    local plan = {}
    local melded = R.hasMelded(S, p)
    local wl = {}
    for _, c in ipairs(wild) do wl[#wl + 1] = c end
    table.sort(wl, function(a, b) return R.value(a) < R.value(b) end) -- spend 2s before jokers
    local function takeWild() return table.remove(wl, 1) end
    for r, cs in pairs(nat) do
        if r ~= 3 then
            local have = S.melds[p][r] or (top and top.r == r)
            local n = #cs + ((top and top.r == r) and 1 or 0)
            if have or n >= 3 then
                plan[r] = { nat = cs, wild = {} }
            elseif n == 2 and (goingOut or not melded) and #wl > reserve then
                plan[r] = { nat = cs, wild = { takeWild() } }
            end
        elseif goingOut and #cs >= 3 then
            plan[3] = { nat = cs, wild = {} }
        end
    end
    -- wild cards: finish canastas (a meld of 5 or 6), or anything when going out
    local ranks = {}
    for r in pairs(S.melds[p]) do ranks[#ranks + 1] = r end
    for r in pairs(plan) do if not S.melds[p][r] then ranks[#ranks + 1] = r end end
    local function size(r)
        local m = S.melds[p][r]
        local g = plan[r]
        return (m and #m or 0) + (g and (#g.nat + #g.wild) or 0) + ((top and top.r == r) and 1 or 0)
    end
    local function wildIn(r)
        local m = S.melds[p][r]
        local w = 0
        if m then local _, ew = R.meldInfo(m, r); w = ew end
        return w + (plan[r] and #plan[r].wild or 0)
    end
    table.sort(ranks, function(a, b) return size(a) > size(b) end)
    for _, r in ipairs(ranks) do
        if r ~= 3 then
            local s = size(r)
            while #wl > reserve and wildIn(r) < 3 and (goingOut or (s >= 5 and s < 7)) do
                plan[r] = plan[r] or { nat = {}, wild = {} }
                table.insert(plan[r].wild, takeWild()); s = s + 1
            end
        end
    end
    return plan
end

-- shrink a plan until it is legal (dropping the smallest new melds and loose wild cards first)
local function legalize(S, p, plan, top)
    plan = copyPlan(plan)
    for _ = 1, 30 do
        local ok, err
        if top then ok, err = R.takePile(S, p, plan, true) else ok, err = R.checkPlan(S, p, plan) end
        if ok then return plan end
        -- drop something: a wild card from the meld with most of them, else the smallest group not tied to top
        local worst, wn
        for r, g in pairs(plan) do
            if #g.wild > 0 and (not wn or #g.wild > wn) then worst, wn = r, #g.wild end
        end
        local dropR, dn
        for r, g in pairs(plan) do
            if not (top and top.r == r) and #g.nat + #g.wild > 0 then
                local n = #g.nat + #g.wild
                if not dn or n < dn then dropR, dn = r, n end
            end
        end
        if err and err:find("first meld") then return nil end
        if dropR and (not worst or (top and worst == top.r)) then plan[dropR] = nil
        elseif worst then table.remove(plan[worst].wild)
        else return nil end
        local any = false
        for _, g in pairs(plan) do if #g.nat + #g.wild > 0 then any = true end end
        if not any and not top then return nil end
    end
end

-- the computer's draw: returns "pile", plan or "stock"
function R.aiDraw(S, p)
    local top = R.pileTop(S)
    if top and not R.isBlack3(top) and not R.isWild(top) then
        local plan = wantPlan(S, p, top, false, 0)
        plan[top.r] = plan[top.r] or { nat = {}, wild = {} }
        local nat = countRanks(S.hands[p])
        -- take the matching naturals along
        plan[top.r].nat = nat[top.r] or {}
        if #plan[top.r].nat == 1 and not S.melds[p][top.r] and not R.pileFrozenFor(S, p) and #plan[top.r].wild == 0 then
            local _, wild = countRanks(S.hands[p])
            local used = {}
            for _, g in pairs(plan) do for _, c in ipairs(g.wild) do used[c] = true end end
            for _, c in ipairs(wild) do if not used[c] then plan[top.r].wild = { c } break end end
        end
        local good = legalize(S, p, plan, top)
        if good then
            local wildsUsed = #(good[top.r] and good[top.r].wild or {})
            if #S.pile >= 3 or wildsUsed == 0 then return "pile", good end
        end
    end
    return "stock"
end

-- the computer's melds after drawing (a plan, or nil)
function R.aiMeld(S, p)
    local n = R.canastas(S, p)
    -- try to go out if two canastas are (or will be) down
    local all = wantPlan(S, p, nil, true, 0)
    local ok, _, info = R.checkPlan(S, p, all)
    if ok and info.canastas >= R.NEED_CANASTAS and info.handAfter <= 1 then return all end
    local opp = #S.hands[3 - p]
    -- keep a wild card or two in reserve unless the opponent is close to going out
    local reserve = (opp <= 4 or n >= 1) and 0 or 1
    local plan = legalize(S, p, wantPlan(S, p, nil, false, reserve))
    if not plan or R.aiStyle == "dump" then return plan end
    -- a first meld only as big as the minimum needs: pairs and triples left in hand can take the pile later
    if not R.hasMelded(S, p) and opp > 4 then
        local list = {}
        for r, g in pairs(plan) do
            local pts = 0
            for _, c in ipairs(g.nat) do pts = pts + R.value(c) end
            for _, c in ipairs(g.wild) do pts = pts + R.value(c) end
            list[#list + 1] = { r = r, g = g, pts = pts, w = #g.wild }
        end
        table.sort(list, function(a, b) if a.w ~= b.w then return a.w < b.w end return a.pts > b.pts end)
        local small = {}
        for _, e in ipairs(list) do
            small[e.r] = e.g
            if R.checkPlan(S, p, small) then return small end
        end
    end
    return plan
end

-- the card to throw: index into the hand
function R.aiDiscard(S, p)
    local h = S.hands[p]
    local q = 3 - p
    local nat = countRanks(h)
    local oppFrozen = R.pileFrozenFor(S, q)
    local pileBig = #S.pile >= 4
    local best, bv
    for i, c in ipairs(h) do
        local v = R.value(c)
        if R.isWild(c) then v = v + 300
        elseif R.isBlack3(c) then v = pileBig and -50 or 2
        else
            local n = #(nat[c.r] or {})
            if n >= 2 then v = v + 40 * (n - 1) end
            if S.melds[q][c.r] and not oppFrozen then v = v + 150 end -- it would hand them the pile
            if S.melds[p][c.r] then v = v + 60 end
            -- a card the opponent just threw is safe-ish to throw back
            for _, d in ipairs(S.pile) do if d.r == c.r then v = v - 6 end end
        end
        if not bv or v < bv then best, bv = i, v end
    end
    return best
end

return R
