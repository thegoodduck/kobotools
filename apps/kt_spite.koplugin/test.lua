-- Spite and Malice rules (rules.lua): the deal (two decks, 20-card pay-offs), building A..Q with wild Kings,
-- full piles cleared and shuffled back when the stock runs out, the hand refilled to five, the computer's
-- plays always legal, and many computer-vs-computer games with all 104 cards accounted for.
-- Run: luajit apps/kt_spite.koplugin/test.lua
local R = dofile("apps/kt_spite.koplugin/rules.lua")
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check

local function all(G)
    local D, ids = H.deck(), {}
    local function add(list) for _, c in ipairs(list) do D.add(c); ids[c.id] = (ids[c.id] or 0) + 1 end end
    for p = 1, 2 do
        local P = G.p[p]
        add(P.pay); add(P.hand)
        for k = 1, R.ND do add(P.disc[k]) end
    end
    for b = 1, R.NB do add(G.build[b]) end
    add(G.stock); add(G.done)
    local ok, why = D.ok(2)
    for id, k in pairs(ids) do if k ~= 1 then return false, "id " .. id .. " seen " .. k .. " times" end end
    return ok, why
end

for seed = 1, 10 do
    math.randomseed(seed)
    local G = R.new()
    check(#G.p[1].pay == 20 and #G.p[2].pay == 20 and #G.stock == 64 and all(G), "seed " .. seed .. ": 20 + 20 pay-off cards, 64 in the stock, 104 in all")
end

do
    local function pile(n) local t = {} for i = 1, n do t[i] = { r = i, s = 1, id = 900 + i } end return t end
    check(R.fits({ r = 1 }, {}) and not R.fits({ r = 2 }, {}), "an empty pile takes an Ace only")
    check(R.fits({ r = 13 }, {}), "a King (wild) starts a pile")
    check(R.fits({ r = 6 }, pile(5)) and not R.fits({ r = 7 }, pile(5)) and not R.fits({ r = 5 }, pile(5)), "a pile of 5 takes a 6")
    check(R.fits({ r = 12 }, pile(11)) and R.fits({ r = 13 }, pile(11)), "Q or a wild King ends a pile")
    -- a pile reaching Q is cleared to done
    math.randomseed(3)
    local G = R.new()
    G.build[1] = pile(11)
    G.p[1].hand = { { r = 13, s = 2, id = 999 } }
    G.stock = {}
    R.build(G, 1, { kind = "hand", i = 1 }, 1)
    check(#G.build[1] == 0, "a pile finished with a wild King is cleared away")
    -- the hand ran out: five more are drawn, from the 12 cleared cards since the stock is empty
    check(#G.p[1].hand == 5 and #G.done == 0 and #G.stock == 7, "an emptied hand draws five again, the cleared cards becoming the stock")
end

-- computer vs computer: every play the rules allow, the 104 cards always there
do
    local games, finished, stalls = 300, 0, 0
    local okAll = true
    for gi = 1, games do
        math.randomseed(1000 + gi)
        local G = R.new()
        local p, turns = 1, 0
        while turns < 400 do
            turns = turns + 1
            R.draw(G, p)
            local plays = 0
            while plays < 200 do
                local src, b = R.nextPlay(G, p)
                if not src then break end
                local c = R.cardAt(G, p, src)
                local fits = c and R.fits(c, G.build[b])
                if not fits then okAll = false check(false, "game " .. gi .. ": the computer made an illegal play") break end
                R.build(G, p, src, b)
                plays = plays + 1
                if R.won(G, p) then break end
            end
            local ok, why = all(G)
            if not ok then okAll = false check(false, "game " .. gi .. " turn " .. turns .. ": " .. tostring(why)) break end
            if R.won(G, p) then finished = finished + 1 break end
            if #G.p[p].hand > 0 then
                local i, d = R.chooseDiscard(G, p)
                R.discard(G, p, i, d)
            else
                stalls = stalls + 1
            end
            p = 3 - p
        end
    end
    print(("  %d of %d games finished, %d turns with an empty hand and nothing to draw"):format(finished, games, stalls))
    check(okAll, "300 computer games: legal plays, 104 cards throughout")
    check(finished >= games * 0.9, "most games end with an empty pay-off pile (" .. finished .. " of " .. games .. ")")
end

-- the app: a damaged win/loss tally doesn't break the end of a game
do
    local store = { ["spite/settings.lua"] = { tally = "broken" } }
    local A = H.open("spite", { seed = 1, store = store })
    A.runTimers()
    local ok, e = pcall(function()
        -- a game where your last pay-off card (an Ace) goes onto an empty centre pile
        local g = R.new()
        g.p[1].pay = { { r = 1, s = 1, id = 1 } }
        g.build = { {}, {}, {}, {} }
        store["spite/game.lua"] = { game = H.plain({ g = g, turns = 3 }) }
        local B = H.open("spite", { seed = 1, store = store })
        B.tap(25, 488 + 20) -- your pay-off pile
        B.tap(160 + 20, 274 + 20) -- the first centre pile
        return B
    end)
    check(ok, "a damaged tally: the game still ends: " .. tostring(e))
    local t = store["spite/settings.lua"].tally
    check(type(t) == "table" and t.w == 1, "the win is counted on a fresh tally")
end
-- an empty hand with nothing to draw or play passes the turn; when neither side can move it's a draw
do
    local g = R.new()
    g.stock, g.done = {}, {}
    g.build = { {}, {}, {}, {} }
    g.p[1].hand, g.p[1].pay = {}, { { r = 5, s = 1, id = 1 } }
    g.p[2].hand, g.p[2].pay = {}, { { r = 7, s = 2, id = 2 } }
    for k = 1, 4 do g.p[1].disc[k] = {}; g.p[2].disc[k] = {} end
    local store = { ["spite/game.lua"] = { game = H.plain({ g = g, turns = 3 }) } }
    local A = H.open("spite", { seed = 1, store = store })
    A.runTimers()
    check((A.status or ""):find("Draw") ~= nil, "a game nobody can move in ends as a draw, not stuck: " .. tostring(A.status))
    -- with a card to play from the pay-off pile you still play it yourself
    local g2 = R.new()
    g2.stock, g2.done = {}, {}
    g2.build = { {}, {}, {}, {} }
    g2.p[1].hand, g2.p[1].pay = {}, { { r = 9, s = 1, id = 3 }, { r = 1, s = 1, id = 1 } }
    local store2 = { ["spite/game.lua"] = { game = H.plain({ g = g2, turns = 3 }) } }
    local B = H.open("spite", { seed = 1, store = store2 })
    check(not (B.status or ""):find("Draw") and #B.timers == 0, "a playable pay-off card keeps the turn yours")
    B.tap(25, 488 + 20); B.tap(160 + 20, 274 + 20)
    check(#B.timers > 0, "after playing it, with nothing else to do, the turn passes to the computer")
end
T.done()
