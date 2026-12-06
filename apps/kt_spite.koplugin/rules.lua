-- Spite and Malice for two. Two decks (104 cards); kings are wild. A card = { r = 1..13, s = 1..4, id }.
-- Player state: pay (pay-off pile, top = last), hand, disc = 4 discard piles. Shared: stock, build = 4 piles, done (full piles).
local R = {}
R.PAYOFF = 20
R.NB, R.ND = 4, 4
function R.new(payoff)
    local deck, id = {}, 0
    for _ = 1, 2 do for s = 1, 4 do for r = 1, 13 do id = id + 1; deck[#deck + 1] = { r = r, s = s, id = id } end end end
    for i = #deck, 2, -1 do local j = math.random(i); deck[i], deck[j] = deck[j], deck[i] end
    local G = { p = {}, build = {}, done = {}, turn = 1 }
    for p = 1, 2 do
        G.p[p] = { pay = {}, hand = {}, disc = {} }
        for _ = 1, payoff or R.PAYOFF do table.insert(G.p[p].pay, table.remove(deck)) end
        for k = 1, R.ND do G.p[p].disc[k] = {} end
    end
    for k = 1, R.NB do G.build[k] = {} end
    G.stock = deck
    return G
end
-- the value a building pile has reached (its card count: A = 1 ... Q = 12)
function R.height(pile) return #pile end
function R.fits(card, pile) return #pile < 12 and (card.r == 13 or card.r == #pile + 1) end
-- refill the hand to five, shuffling full building piles back when the stock runs out
function R.draw(G, p)
    local h = G.p[p].hand
    while #h < 5 do
        if #G.stock == 0 then
            if #G.done == 0 then break end
            G.stock = G.done
            G.done = {}
            for i = #G.stock, 2, -1 do local j = math.random(i); G.stock[i], G.stock[j] = G.stock[j], G.stock[i] end
        end
        table.insert(h, table.remove(G.stock))
    end
end
-- sources: { kind = "hand"|"pay"|"disc", i } → card
function R.cardAt(G, p, src)
    local P = G.p[p]
    if src.kind == "hand" then return P.hand[src.i] end
    if src.kind == "pay" then return P.pay[#P.pay] end
    local d = P.disc[src.i]
    return d and d[#d]
end
function R.take(G, p, src)
    local P = G.p[p]
    if src.kind == "hand" then return table.remove(P.hand, src.i) end
    if src.kind == "pay" then return table.remove(P.pay) end
    return table.remove(P.disc[src.i])
end
-- play onto building pile b; returns true when legal. A pile that reaches Q is cleared away.
function R.build(G, p, src, b)
    local c = R.cardAt(G, p, src)
    if not c or not R.fits(c, G.build[b]) then return false end
    R.take(G, p, src)
    table.insert(G.build[b], c)
    if #G.build[b] == 12 then
        for _, x in ipairs(G.build[b]) do G.done[#G.done + 1] = x end
        G.build[b] = {}
    end
    if src.kind == "hand" and #G.p[p].hand == 0 then R.draw(G, p) end
    return true
end
function R.discard(G, p, i, d)
    local c = table.remove(G.p[p].hand, i)
    table.insert(G.p[p].disc[d], c)
end
function R.won(G, p) return #G.p[p].pay == 0 end

-- ---------------------------------------------------------------- computer
-- the sources the player can play from
local function sources(G, p)
    local P = G.p[p]
    local out = {}
    if #P.pay > 0 then out[#out + 1] = { kind = "pay" } end
    for k = 1, R.ND do if #P.disc[k] > 0 then out[#out + 1] = { kind = "disc", i = k } end end
    for i = 1, #P.hand do out[#out + 1] = { kind = "hand", i = i } end
    return out
end
R.sources = sources
-- can the pay-off top be played after a chain of plays? depth-limited search; returns the first play {src, b} of a chain
local function chainTo(G, p, depth)
    local P = G.p[p]
    local top = P.pay[#P.pay]
    if not top then return nil end
    for b = 1, R.NB do if R.fits(top, G.build[b]) then return { { kind = "pay" }, b } end end
    if depth == 0 then return nil end
    -- try every non-wild play that raises a pile towards the pay-off card's rank (wilds kept for last)
    local need = top.r
    for b = 1, R.NB do
        local h = #G.build[b]
        if top.r ~= 13 and h < need - 1 then
            for _, src in ipairs(sources(G, p)) do
                if src.kind ~= "pay" then
                    local c = R.cardAt(G, p, src)
                    if c and c.r == h + 1 then
                        -- simulate
                        local saved = R.take(G, p, src)
                        table.insert(G.build[b], saved)
                        local ok = chainTo(G, p, depth - 1)
                        table.remove(G.build[b])
                        -- put it back where it came from
                        if src.kind == "hand" then table.insert(P.hand, src.i, saved) else table.insert(P.disc[src.i], saved) end
                        if ok then return { src, b } end
                    end
                end
            end
        end
    end
    -- a wild card bridges one step
    for b = 1, R.NB do
        local h = #G.build[b]
        if top.r ~= 13 and h < need - 1 then
            for _, src in ipairs(sources(G, p)) do
                if src.kind ~= "pay" then
                    local c = R.cardAt(G, p, src)
                    if c and c.r == 13 then
                        local saved = R.take(G, p, src)
                        table.insert(G.build[b], saved)
                        local ok = chainTo(G, p, depth - 1)
                        table.remove(G.build[b])
                        if src.kind == "hand" then table.insert(P.hand, src.i, saved) else table.insert(P.disc[src.i], saved) end
                        if ok then return { src, b } end
                    end
                end
            end
        end
    end
end
R.chainTo = chainTo
-- the next play the computer makes, or nil when it should discard
function R.nextPlay(G, p)
    local c = chainTo(G, p, 4)
    if c then return c[1], c[2] end
    local opp = G.p[3 - p]
    local oppTop = opp.pay[#opp.pay]
    -- otherwise empty the hand with natural cards that don't set up the opponent's pay-off card
    local function helpsOpp(h)
        return oppTop and (oppTop.r == 13 or oppTop.r == h + 2)
    end
    for _, src in ipairs(sources(G, p)) do
        if src.kind ~= "pay" then
            local card = R.cardAt(G, p, src)
            if card and card.r ~= 13 then
                for b = 1, R.NB do
                    if R.fits(card, G.build[b]) and not helpsOpp(#G.build[b]) then
                        -- discard tops are cheap to play; hand cards too (more draws)
                        return src, b
                    end
                end
            end
        end
    end
end
-- which hand card to discard and where: build falling runs on the discard piles; keep wilds
function R.chooseDiscard(G, p)
    local P = G.p[p]
    local bestI, bestD, bestV
    for i, c in ipairs(P.hand) do
        for d = 1, R.ND do
            local pile = P.disc[d]
            local top = pile[#pile]
            local v = c.r * 0.5
            if c.r == 13 then v = v - 30 end
            if not top then v = v + 3
            elseif top.r == c.r then v = v + 8
            elseif top.r == c.r + 1 then v = v + 10
            else v = v - (#pile) * 1.5 - math.max(0, c.r - top.r) end
            if not bestV or v > bestV then bestI, bestD, bestV = i, d, v end
        end
    end
    return bestI, bestD
end
return R
