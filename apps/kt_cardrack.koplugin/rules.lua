-- Card Rack: cards numbered 1..N (N = 40 for two players). Each player holds a rack of ten slots, slot 1 at the
-- bottom. On your turn take the top discard, or draw from the deck (a drawn card may be thrown straight away);
-- a card you keep replaces one slot, and the old card goes on the discards. A rack in rising order (slot 1
-- lowest) wins the round. Scores: 5 per card in rising order from slot 1, +75 for the winner; 500 wins the game.
local R = {}
R.N, R.SLOTS, R.GOAL = 40, 10, 500
function R.deal()
    local d = {}
    for i = 1, R.N do d[i] = i end
    for i = #d, 2, -1 do local j = math.random(i); d[i], d[j] = d[j], d[i] end
    local racks = { {}, {} }
    -- cards go into slots from the top (10) down, alternating players
    for k = R.SLOTS, 1, -1 do for p = 1, 2 do racks[p][k] = table.remove(d) end end
    local disc = { table.remove(d) }
    return { racks = racks, deck = d, disc = disc }
end
function R.draw(H)
    if #H.deck == 0 then
        -- the discards (but the top one) are shuffled into a new deck
        local top = table.remove(H.disc)
        H.deck = H.disc
        for i = #H.deck, 2, -1 do local j = math.random(i); H.deck[i], H.deck[j] = H.deck[j], H.deck[i] end
        H.disc = { top }
    end
    return table.remove(H.deck)
end
function R.inOrder(rack)
    for k = 2, R.SLOTS do if rack[k] < rack[k - 1] then return false end end
    return true
end
-- the run in rising order from slot 1
function R.run(rack)
    local n = 1
    for k = 2, R.SLOTS do if rack[k] > rack[k - 1] then n = n + 1 else break end end
    return n
end
function R.score(rack, won) return R.run(rack) * 5 + (won and 75 or 0) end

-- ---------------------------------------------------------------- computer
-- the slot a card would ideally sit in
local function ideal(v) return (v - 0.5) / R.N * R.SLOTS + 0.5 end
-- is slot k "good" (fits the rising order with its settled neighbours and its ideal band)?
local function fit(rack, k)
    local v = rack[k]
    local d = math.abs(ideal(v) - k)
    local bad = d
    if k > 1 and rack[k - 1] > v then bad = bad + 1.5 end
    if k < R.SLOTS and rack[k + 1] < v then bad = bad + 1.5 end
    return bad
end
-- best slot to put card v in (or nil if it improves nothing): returns slot, gain
function R.bestSlot(rack, v)
    local best, bg
    for k = 1, R.SLOTS do
        local before = fit(rack, k) + (k > 1 and fit(rack, k - 1) or 0) + (k < R.SLOTS and fit(rack, k + 1) or 0)
        local old = rack[k]
        rack[k] = v
        local after = fit(rack, k) + (k > 1 and fit(rack, k - 1) or 0) + (k < R.SLOTS and fit(rack, k + 1) or 0)
        rack[k] = old
        local g = before - after
        if not bg or g > bg then best, bg = k, g end
    end
    return best, bg
end
-- the computer's turn: returns { took = "disc"|"deck", card, slot or nil }
function R.cpuTurn(H, p, skill)
    local rack = H.racks[p]
    local top = H.disc[#H.disc]
    local k, g = R.bestSlot(rack, top)
    local need = (skill == 1) and 1.2 or 0.6
    if g and g > need then
        table.remove(H.disc)
        local old = rack[k]; rack[k] = top
        table.insert(H.disc, old)
        return { took = "disc", card = top, slot = k }
    end
    local c = R.draw(H)
    k, g = R.bestSlot(rack, c)
    if g and g > ((skill == 1) and 0.6 or 0.1) then
        local old = rack[k]; rack[k] = c
        table.insert(H.disc, old)
        return { took = "deck", card = c, slot = k }
    end
    table.insert(H.disc, c)
    return { took = "deck", card = c }
end
return R
