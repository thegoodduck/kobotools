-- Klondike rules: the deal (28 on the table in 7 columns, 24 in the stock), building down in
-- alternate colours, Kings on empty columns, draw 1 / draw 3 and turning the waste over.
-- Run: luajit apps/kt_klondike.koplugin/test.lua
Blitbuffer = { ColorRGB32 = function() return 0 end } -- the card kit's colours are not drawn here
local E = dofile("tools/lib/engine.lua")("apps/kt_klondike.koplugin/app.lua",
    { "C", "newGameState", "validState", "canPlace", "turnStock" })
Blitbuffer = nil
local C = E.C
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

-- the deal
for seed = 1, 50 do
    math.randomseed(seed)
    local g = E.newGameState(seed % 2 == 0)
    local seen, total, okd = {}, 0, true
    for c = 1, 7 do
        if #g.cols[c] ~= c or g.dn[c] ~= c - 1 then okd = false end
        for _, id in ipairs(g.cols[c]) do seen[id] = (seen[id] or 0) + 1; total = total + 1 end
    end
    for _, id in ipairs(g.stock) do seen[id] = (seen[id] or 0) + 1; total = total + 1 end
    if #g.stock ~= 24 or #g.waste ~= 0 or total ~= 52 then okd = false end
    for s = 1, 4 do for r = 1, 13 do if seen[C.mk(s, r)] ~= 1 then okd = false end end end
    if g.draw3 ~= (seed % 2 == 0) or not E.validState(g) then okd = false end
    if seed <= 3 or not okd then check(okd, "deal " .. seed .. ": 1..7 cards per column, top face up, 24 in stock, 52 different cards") end
end
check(not E.validState({ cols = {}, dn = {}, stock = {}, waste = {}, found = { 0, 0, 0, 0 } }), "an empty state is not valid")

local function card(r, s) return C.mk(s, r) end -- suits: 1 spade, 2 heart, 3 diamond, 4 club
check(E.canPlace(card(7, 2), { card(8, 1) }), "red 7 on black 8")
check(E.canPlace(card(7, 4), { card(8, 3) }), "black 7 on red 8")
check(not E.canPlace(card(7, 4), { card(8, 1) }), "not black on black")
check(not E.canPlace(card(7, 2), { card(8, 3) }), "not red on red")
check(not E.canPlace(card(6, 2), { card(8, 1) }), "not two ranks down")
check(not E.canPlace(card(9, 2), { card(8, 1) }), "not upwards")
check(E.canPlace(card(13, 2), {}), "a King goes on an empty column")
check(not E.canPlace(card(12, 1), {}), "a Queen does not go on an empty column")
check(not E.canPlace(card(1, 1), { card(13, 2) }), "an Ace does not go on a King")

-- turning the stock
do
    local g = { stock = {}, waste = {} }
    for i = 1, 7 do g.stock[i] = i end -- stock top is the last entry (7)
    E.turnStock(g, 3)
    check(#g.waste == 3 and g.waste[3] == 5 and g.waste[1] == 7 and #g.stock == 4, "draw 3: three cards, the third one turned is on top")
    E.turnStock(g, 3)
    E.turnStock(g, 3)
    check(#g.stock == 0 and #g.waste == 7 and g.waste[7] == 1, "the last draw takes what is left")
    E.turnStock(g, 3)
    check(#g.waste == 0 and #g.stock == 7, "an empty stock turns the waste over")
    local order = {}
    for i = #g.stock, 1, -1 do order[#order + 1] = g.stock[i] end
    check(table.concat(order, ",") == "7,6,5,4,3,2,1", "the new stock deals in the same order as the first time")
    E.turnStock(g, 1)
    check(#g.waste == 1 and g.waste[1] == 7, "draw 1: one card")
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
