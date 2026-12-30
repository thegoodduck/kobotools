-- FreeCell rules: the Microsoft deal for known game numbers, run building, the supermove limit,
-- random deals (1-32000 without the unsolvable #11982), and random play.
-- Run: luajit apps/kt_freecell.koplugin/test.lua
Blitbuffer = { ColorRGB32 = function() return 0 end } -- the card kit's colours are not drawn here
local E = dofile("tools/lib/engine.lua")("apps/kt_freecell.koplugin/app.lua",
    { "C", "msDeal", "sameRunStep", "validRun", "maxMove", "randomDeal" })
Blitbuffer = nil
local C = E.C
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

local RANK = { A = 1, T = 10, J = 11, Q = 12, K = 13 }
local SUIT = { S = 1, H = 2, D = 3, C = 4 }
local function card(t)
    local r = RANK[t:sub(1, 1)] or tonumber(t:sub(1, 1))
    return C.mk(SUIT[t:sub(2, 2)], r)
end
-- the deal as rows across the 8 columns (the published layout of Microsoft FreeCell)
local function checkDeal(num, rows)
    local cols = E.msDeal(num)
    local okd = true
    for ri, row in ipairs(rows) do
        local c = 0
        for t in row:gmatch("%S+") do
            c = c + 1
            if cols[c][ri] ~= card(t) then
                okd = false
                print(string.format("  game %d row %d col %d: got %s want %s", num, ri, c, cols[c][ri] and C.rank(cols[c][ri]) .. "/" .. C.suit(cols[c][ri]) or "nil", t))
            end
        end
    end
    for c = 1, 8 do if #cols[c] ~= (c <= 4 and 7 or 6) then okd = false end end
    check(okd, "Microsoft deal #" .. num)
end
checkDeal(1, {
    "JD 2D 9H JC 5D 7H 7C 5H",
    "KD KC 9S 5S AD QC KH 3H",
    "2S KS 9D QD JS AS AH 3C",
    "4C 5C TS QH 4H AC 4D 7S",
    "3S TD 4S TH 8H 2C JH 7D",
    "6D 8S 8D QS 6C 3D 8C TC",
    "6S 9C 2H 6H",
})
checkDeal(617, {
    "7D AD 5C 3S 5S 8C 2D AH",
    "TD 7S QD AC 6D 8H AS KH",
    "TH QC 3H 9D 6S 8D 3D TC",
    "KD 5H 9S 3C 8S 7H 4D JS",
    "4C QS 9C 9H 7C 6H 2C 2S",
    "4S TS 2H 5D JC 6C JH QH",
    "JD KS KC 4H",
})
-- every deal from 1 to 32000 (the classic range) and up to 1,000,000 has all 52 cards once
do
    local okall = true
    for _, num in ipairs({ 1, 2, 11982, 31999, 32000, 32001, 500000, 1000000 }) do
        local seen, total = {}, 0
        for _, col in ipairs(E.msDeal(num)) do
            for _, id in ipairs(col) do
                if seen[id] then okall = false end
                seen[id] = true; total = total + 1
            end
        end
        if total ~= 52 then okall = false end
    end
    check(okall, "deals have 52 different cards")
end

-- building down in alternate colours
check(E.sameRunStep(card("8S"), card("7H")), "red 7 on black 8")
check(E.sameRunStep(card("8D"), card("7C")), "black 7 on red 8")
check(not E.sameRunStep(card("8S"), card("7C")), "not black on black")
check(not E.sameRunStep(card("8H"), card("7D")), "not red on red")
check(not E.sameRunStep(card("8S"), card("6H")), "not a gap of two")
check(not E.sameRunStep(card("AS"), card("KH")), "King does not go on an Ace")
check(E.validRun({ card("KS"), card("QH"), card("JC"), card("TD") }, 1), "K Q J 10 alternating is a run")
check(not E.validRun({ card("KS"), card("QH"), card("JD") }, 1), "two reds in a row break the run")
check(E.validRun({ card("KS"), card("QH"), card("JD") }, 3), "the top card alone is a run")

-- supermove: (cells + 1) * 2^empty columns
check(E.maxMove(0, 0) == 1, "no free cells, no empty column: 1 card")
check(E.maxMove(4, 0) == 5, "4 free cells: 5 cards")
check(E.maxMove(1, 1) == 4, "1 cell + 1 empty column: 4 cards")
check(E.maxMove(4, 2) == 20, "4 cells + 2 empty columns: 20 cards")
check(E.maxMove(0, 3) == 8, "3 empty columns: 8 cards")

-- random deals: 1-32000, never #11982 (the one deal with no solution), every other number possible
do
    local lo, hi
    local function rec(v) return function(a, b) lo, hi = a, b return v end end
    check(E.randomDeal(rec(1)) == 1 and lo == 1 and hi == 31999, "random deal: the first of 31999 numbers is #1")
    check(E.randomDeal(rec(11981)) == 11981, "random deal: #11981 is kept")
    check(E.randomDeal(rec(11982)) == 11983, "random deal: the draw that would be #11982 gives #11983")
    check(E.randomDeal(rec(31999)) == 32000, "random deal: the last draw gives #32000")
    local seen, okr = {}, true
    math.randomseed(7)
    for _ = 1, 200000 do
        local d = E.randomDeal()
        if d == 11982 or d < 1 or d > 32000 or d % 1 ~= 0 then okr = false end
        seen[d] = true
    end
    check(okr, "200000 random deals: all in 1-32000, none is #11982")
    local cnt = 0 for _ in pairs(seen) do cnt = cnt + 1 end
    check(cnt > 31000, "200000 random deals cover most of the 31999 numbers (" .. cnt .. ")")
    check(#E.msDeal(11982) == 8, "deal #11982 can still be dealt by number")
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
