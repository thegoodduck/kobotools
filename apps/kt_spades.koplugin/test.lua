-- Spades saved games: every game kept during random play opens again as it was, and a damaged save
-- (a bad card, a trick that isn't a list, a bid or score that isn't a number, a card lost or twice...)
-- is turned down by the restore, so the kit deals a fresh game that paints without an error.
-- Run: luajit apps/kt_spades.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check

-- open on a store; returns the app, whether it resumed, and whether painting and a few taps work
local function reopen(game, seed)
    local store = { ["spades/game.lua"] = { game = H.copy(game) } }
    local A = H.open("spades", { seed = seed or 7, store = store })
    local ok, e = pcall(function()
        A.paint()
        for k = 1, 30 do A.tap((k * 137) % A.bw, (k * 311) % A.bh); A.runTimers(50); A.paint() end
    end)
    return A, A.G.resumed == true, ok, e
end

-- random play: whatever the game keeps (only on your turn) must open again
local kept = {}
do
    for seed = 1, 6 do
        local A = H.open("spades", { seed = seed })
        H.monkey(A, 600, function(A, what, i)
            if i % 20 == 0 then
                local t = A.o.keep.get()
                if type(t) == "table" then kept[#kept + 1] = H.plain(t) end
            end
        end, { skip = { "Last hand", "Stats" }, press = 2 })
    end
    check(#kept >= 20, "random play kept " .. #kept .. " games")
    local phases = {}
    for i, g in ipairs(kept) do
        local _, resumed, ok, e = reopen(g, i)
        phases[g.phase] = true
        check(resumed, "kept game " .. i .. " (" .. tostring(g.phase) .. ") opens again")
        check(ok, "kept game " .. i .. " paints and plays after reopening: " .. tostring(e))
    end
    check(phases.play and phases.bid, "kept games include bidding and play")
end

-- damaged saves are turned down (not half restored), and the fresh game works
local base
for _, g in ipairs(kept) do
    if g.phase == "play" and #g.trick > 0 and #g.hands[1] > 1 and #g.hands[2] > 1 and #g.hands[3] > 1 and #g.hands[4] > 1 then base = g break end
end
check(base ~= nil, "found a kept game with a trick on the table")
if base then
    local cases = {
        { "a card rank of 14", function(g) g.hands[1][1].r = 14 end },
        { "a card rank that is text", function(g) g.hands[2][1].r = "x" end },
        { "a suit of 0", function(g) g.hands[3][1].s = 0 end },
        { "the trick is a number", function(g) g.trick = 3 end },
        { "the trick is text", function(g) g.trick = "x" end },
        { "a trick card that isn't a card", function(g) g.trick[1].c = true end },
        { "a trick seat of 9", function(g) g.trick[1].p = 9 end },
        { "a score that is text", function(g) g.scores[1] = "x" end },
        { "bags that are a number", function(g) g.bags = 5 end },
        { "tricks taken that aren't numbers", function(g) g.taken[3] = true end },
        { "a bid that is a table", function(g) g.bids[2] = {} end },
        { "a bid missing during play", function(g) g.bids[4] = nil end },
        { "dealer 7", function(g) g.dealer = 7 end },
        { "a card held twice", function(g) g.hands[3][1] = H.copy(g.hands[1][1]) end },
        { "a card lost", function(g) table.remove(g.hands[2]) end },
        { "a hand that is text", function(g) g.hands[4] = "" end },
    }
    for _, cs in ipairs(cases) do
        local g = H.copy(base)
        cs[2](g)
        local A, resumed, ok, e = reopen(g)
        check(not resumed, cs[1] .. ": the damaged save is not used")
        check(A.restoreError == nil, cs[1] .. ": turned down without an error: " .. tostring(A.restoreError))
        check(ok, cs[1] .. ": the fresh game paints and plays: " .. tostring(e))
    end
    local _, resumed = reopen(base)
    check(resumed, "the undamaged game still opens")
end

-- damaged stats read as 0 instead of breaking the end of a game
do
    local A = H.open("spades", { seed = 3, store = { ["spades/settings.lua"] = { stats = { games = "x", wins = {} } } } })
    local ok, e = pcall(A.press, "Stats")
    check(ok and A.info == "Games 0, won 0", "damaged stats read as 0: " .. tostring(A.info or e))
end
T.done()
