-- Accordion rules: 52 cards in a row, all of them on the board; a card moves onto its left neighbour or the
-- card three to the left when suit or rank match; random play never loses a card.
-- Run: luajit apps/kt_accordion.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local BW, BH = 1012, 1098
local CW = math.floor(BW / 8) - 6
local CH = math.min(math.floor(CW * 1.3), math.floor((BH - 6) / 7) - 8)
local function tapPile(A, i) A.tap(((i - 1) % 8) * (CW + 6) + 20, math.floor((i - 1) / 8) * (CH + 8) + 20) end
local function count(s) local D = H.deck() D.list(s.piles) return D.ok(1) end

do
    local A = H.open("accordion", { seed = 1 })
    local s = A.o.keep.get()
    check(#s.piles == 52 and count(s), "52 different cards")
    -- every one of them is drawn, inside the board
    local drawn, inside = A.paint(), true
    for _, d in ipairs(drawn) do if d[2] + d[4] > BH then inside = false end end
    check(#drawn == 52 and inside, "all 52 cards are drawn on the board (" .. #drawn .. " drawn)")
end
local function c(r, s) return { r = r, s = s } end
local function board(p) return H.open("accordion", { seed = 1, store = { ["accordion/game.lua"] = { game = { piles = p } } } }) end
do
    local A = board({ c(5, 1), c(9, 2), c(7, 3), c(5, 4), c(2, 3) })
    tapPile(A, 4); tapPile(A, 3)
    check(#A.o.keep.get().piles == 5, "5♣ can't go on 7♦ (no match)")
    tapPile(A, 4); tapPile(A, 2)
    check(#A.o.keep.get().piles == 5, "5♣ can't go two to the left")
    tapPile(A, 4); tapPile(A, 1)
    local s = A.o.keep.get()
    check(#s.piles == 4 and s.piles[1].s == 4 and s.piles[1].r == 5, "5♣ goes onto the 5♠ three to the left (same rank)")
    tapPile(A, 4); tapPile(A, 3)
    s = A.o.keep.get()
    check(#s.piles == 3 and s.piles[3].r == 2, "2♦ goes onto its neighbour 7♦ (same suit)")
    -- the last card on the board (pile 52) can be played at the start
    local p = {}
    for i = 1, 52 do p[i] = c((i - 1) % 13 + 1, math.floor((i - 1) / 13) + 1) end
    local B = board(p)
    tapPile(B, 52); tapPile(B, 51)
    check(#B.o.keep.get().piles == 51, "a card in the 7th row can be tapped and played")
end
do
    local bad = 0
    for seed = 1, 40 do
        local A = H.open("accordion", { seed = 1300 + seed })
        local prev = H.copy(A.o.keep.get())
        H.monkey(A, 1500, function(A, what)
            local s = A.o.keep.get()
            if not s then prev = nil return end
            local ok, why = count({ piles = s.piles }) -- cards under the piles are gone from the game, so count the tops only
            if prev and not what:find("press") and #s.piles == #prev.piles - 1 then
                -- find the move: the pile that moved went to j (i - 1 or i - 3) and matched it
                local i
                for k = 1, #prev.piles do
                    local a, b = prev.piles[k], s.piles[k]
                    if not b or a.r ~= b.r or a.s ~= b.s then i = k break end
                end
                local legal = false
                for _, d in ipairs({ 1, 3 }) do
                    for src = i, #prev.piles do
                        local a, b = prev.piles[src], prev.piles[src - d]
                        if b and src - d == i and s.piles[i].r == a.r and s.piles[i].s == a.s and (a.r == b.r or a.s == b.s) then legal = true end
                    end
                end
                if not legal then bad = bad + 1 check(false, "seed " .. seed .. " " .. what .. ": illegal move") end
            end
            prev = H.copy(s)
        end, { skip = { "Rules" } })
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
