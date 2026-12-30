-- Spider rules: the deal (54 + 50 cards, 104 in all), runs, completing a King-to-Ace run,
-- and random play of many games.
-- Run: luajit apps/kt_spider.koplugin/test.lua
Blitbuffer = { ColorRGB32 = function() return 0 end } -- the card kit's colours are not drawn here
local E = dofile("tools/lib/engine.lua")("apps/kt_spider.koplugin/app.lua",
    { "C", "newGameState", "spiderValidRun", "spiderReveal", "spiderComplete", "spiderCanDrop" })
Blitbuffer = nil
local C = E.C
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

-- the deal, for 1, 2 and 4 suits
for _, ns in ipairs({ 1, 2, 4 }) do
    math.randomseed(ns)
    local g = E.newGameState(ns)
    local total, count = #g.stock, {}
    check(#g.stock == 50, ns .. " suits: 50 cards in the stock (5 deals of 10)")
    for c = 1, 10 do
        local want = c <= 4 and 6 or 5
        check(#g.cols[c] == want and g.down[c] == want - 1, ns .. " suits: column " .. c .. " has " .. want .. " cards, top one face up")
        total = total + #g.cols[c]
        for _, id in ipairs(g.cols[c]) do count[id] = (count[id] or 0) + 1 end
    end
    for _, id in ipairs(g.stock) do count[id] = (count[id] or 0) + 1 end
    check(total == 104, ns .. " suits: 104 cards")
    local kinds, okc = 0, true
    for id, k in pairs(count) do
        kinds = kinds + 1
        if k ~= 8 / ns then okc = false end
        if C.rank(id) < 1 or C.rank(id) > 13 or C.suit(id) < 1 or C.suit(id) > ns then okc = false end
    end
    check(kinds == 13 * ns and okc, ns .. " suits: " .. 13 * ns .. " kinds of card, " .. 8 / ns .. " of each")
end

local function state(cols, down)
    return { suits = 1, cols = cols, down = down, stock = {}, done = 0, moves = 0, over = false }
end
local function run(s, hi, lo)
    local t = {}
    for r = hi, lo, -1 do t[#t + 1] = C.mk(s, r) end
    return t
end
local function cat(a, b) local t = {} for _, x in ipairs(a) do t[#t + 1] = x end for _, x in ipairs(b) do t[#t + 1] = x end return t end

-- runs: one suit, descending, face up only
do
    local g = state({ cat({ C.mk(1, 9) }, run(1, 7, 5)), cat(run(1, 7, 6), { C.mk(2, 5) }) }, { 1, 0 })
    check(spiderValidRun == nil, "engine names are not leaked")
    check(E.spiderValidRun(g, 1, 2), "7-6-5 of one suit is a run")
    check(not E.spiderValidRun(g, 1, 1), "a face-down card cannot start a run")
    check(not E.spiderValidRun(g, 2, 1), "a run of mixed suits cannot move")
    check(E.spiderValidRun(g, 2, 3), "the single top card always moves")
    check(E.spiderCanDrop(g, C.mk(3, 6), 1) == false and E.spiderCanDrop(g, C.mk(3, 4), 1), "any suit one rank lower may drop")
    g.cols[3] = {}; g.down[3] = 0
    check(E.spiderCanDrop(g, C.mk(1, 3), 3), "any card goes to an empty column")
end

-- completing a run: all 13 face up, removed, the card under it turns face up
do
    local g = state({ cat({ C.mk(1, 4), C.mk(1, 8) }, run(1, 13, 1)) }, { 1 })
    E.spiderComplete(g, 1)
    check(#g.cols[1] == 2 and g.done == 1 and g.down[1] == 1, "a face-up K..A run is removed and the next card is turned up")
    local g2 = state({ run(1, 13, 1) }, { 0 })
    E.spiderComplete(g2, 1)
    check(#g2.cols[1] == 0 and g2.done == 1 and g2.down[1] == 0, "a whole column K..A empties it")
    local g3 = state({ cat(run(1, 13, 7), run(2, 6, 1)) }, { 0 })
    E.spiderComplete(g3, 1)
    check(#g3.cols[1] == 13 and g3.done == 0, "a K..A run of two suits stays")
    -- a King that is still face down is not part of a finished run
    local g4 = state({ cat({ C.mk(1, 5) }, run(1, 13, 1)) }, { 2 }) -- 5 and K face down, Q..A face up
    E.spiderComplete(g4, 1)
    check(#g4.cols[1] == 14 and g4.done == 0 and g4.down[1] == 2, "a run whose King is face down is not removed")
end

-- random play: legal moves only, cards are never lost, finished runs are always all face up
do
    math.randomseed(99)
    local okAll, games, moves, done = true, 400, 0, 0
    for gi = 1, games do
        local g = E.newGameState(({ 1, 2, 4 })[gi % 3 + 1])
        for _ = 1, 600 do
            local opts = {}
            for c = 1, 10 do
                for i = g.down[c] + 1, #g.cols[c] do
                    if E.spiderValidRun(g, c, i) then
                        for d = 1, 10 do
                            if d ~= c and E.spiderCanDrop(g, g.cols[c][i], d) then opts[#opts + 1] = { c, i, d } end
                        end
                    end
                end
            end
            local canDeal = #g.stock > 0
            for c = 1, 10 do if #g.cols[c] == 0 then canDeal = false end end
            if #opts == 0 and not canDeal then break end
            if canDeal and (#opts == 0 or math.random(8) == 1) then
                for c = 1, 10 do g.cols[c][#g.cols[c] + 1] = table.remove(g.stock) end
                for c = 1, 10 do E.spiderComplete(g, c) end
            else
                local m = opts[math.random(#opts)]
                local col, dest = g.cols[m[1]], g.cols[m[3]]
                local ids = {}
                for i = m[2], #col do ids[#ids + 1] = col[i] end
                for i = #col, m[2], -1 do col[i] = nil end
                E.spiderReveal(g, m[1])
                for _, id in ipairs(ids) do dest[#dest + 1] = id end
                E.spiderComplete(g, m[3])
            end
            moves = moves + 1
            local total = #g.stock + 13 * g.done
            for c = 1, 10 do
                total = total + #g.cols[c]
                if #g.cols[c] > 0 and g.down[c] >= #g.cols[c] then okAll = false end
                if #g.cols[c] == 0 and g.down[c] ~= 0 then okAll = false end
            end
            if total ~= 104 then okAll = false end
        end
        done = done + g.done
    end
    check(okAll, string.format("%d random games, %d moves: 104 cards kept, a face-up card on every column", games, moves))
    check(done > 0, "random play finishes some runs (" .. done .. ")")
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
