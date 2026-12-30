-- TriPeaks rules: the deal (28 cards in three peaks, rows 3/6/9/10, bottom row face up; 23 in the stock,
-- one on the waste), only uncovered cards play, one rank up or down with K–A wrapping, every card drawn on
-- the board, and random play without losing a card.
-- Run: luajit apps/kt_tripeaks.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local BW, BH = 1012, 1098
local CW = math.floor(BW / 10)
local CH = math.floor(CW * 1.4)
local DY = math.floor(CH * 0.55)
local ROWS = { 3, 6, 9, 10 }
local function pos(row, j)
    local x
    if row == 4 then x = (j - 1) * CW
    elseif row == 3 then x = (j - 0.5) * CW
    elseif row == 2 then local p, k = math.floor((j - 1) / 2), (j - 1) % 2; x = (3 * p + k + 1) * CW
    else x = (3 * (j - 1) + 1.5) * CW end
    return math.floor(x + (BW - 10 * CW) / 2)
end
local function tapCard(A, row, j) A.tap(pos(row, j) + 20, 20 + (row - 1) * DY + CH - 10) end
local function tapStock(A) A.tap(math.floor(BW * 0.25) + 20, BH - 40) end
local function count(s)
    local D = H.deck()
    for row = 1, 4 do for j = 1, ROWS[row] do if s.cards[row][j] then D.add(s.cards[row][j]) end end end
    D.list(s.stock); D.list(s.waste)
    return D.ok(1)
end
for seed = 1, 10 do
    local A = H.open("tripeaks", { seed = seed })
    local s = A.o.keep.get()
    local n = 0
    for row = 1, 4 do for j = 1, ROWS[row] do if s.cards[row][j] then n = n + 1 end end end
    check(n == 28 and #s.stock == 23 and #s.waste == 1 and count(s), "seed " .. seed .. ": 28 in the peaks, 23 in the stock, 1 on the waste")
    local drawn, inside, up = A.paint(), true, 0
    for _, d in ipairs(drawn) do
        if d[2] + d[4] > BH or d[1] + d[3] > BW or d[1] < 0 then inside = false end
        if d[7] then up = up + 1 end
    end
    check(inside, "seed " .. seed .. ": every card is drawn inside the board")
    check(up == 10 + 1, "seed " .. seed .. ": the bottom row of 10 and the waste card face up (" .. up .. ")")
end
local function c(r, s) return { r = r, s = s } end
local function board(cards, stock, waste)
    return H.open("tripeaks", { seed = 1, store = { ["tripeaks/game.lua"] = { game = { cards = cards, stock = stock, waste = waste, streak = 0, score = 0 } } } })
end
do
    local cards = { {}, {}, { [1] = c(8, 1) }, { [1] = c(5, 2), [2] = c(13, 3), [3] = c(2, 1) } }
    local A = board(cards, { c(9, 4) }, { c(1, 1) })
    tapCard(A, 3, 1)
    check(A.o.keep.get().cards[3][1] ~= nil, "a covered card doesn't play")
    tapCard(A, 4, 1)
    check(A.o.keep.get().cards[4][1] ~= nil and #A.o.keep.get().waste == 1, "5♥ doesn't go on an Ace")
    tapCard(A, 4, 2)
    check(A.o.keep.get().cards[4][2] == nil and #A.o.keep.get().waste == 2, "K♦ goes on an Ace (K–A wrap)")
    tapCard(A, 4, 3)
    check(A.o.keep.get().cards[4][3] ~= nil, "2♠ doesn't go on a King")
    tapStock(A)
    check(#A.o.keep.get().stock == 0 and A.o.keep.get().waste[3].r == 9, "the stock turns a card onto the waste")
end
-- the win counts once: Undo of the last card takes the win back, and winning again (now or after
-- reopening) adds it once more
do
    local A = board({ {}, {}, {}, { [1] = c(2, 2) } }, { c(9, 4) }, { c(1, 1) })
    local w0 = A.setting("stats").won
    tapCard(A, 4, 1)
    check((A.status or ""):find("cleared") ~= nil and A.setting("stats").won == w0 + 1, "the last card clears the peaks and counts: " .. tostring(A.status))
    A.press("Undo")
    check(A.setting("stats").won == w0 and A.o.keep.get().cards[4][1] ~= nil, "Undo puts the card back and takes the win back")
    tapCard(A, 4, 1)
    check(A.setting("stats").won == w0 + 1, "winning again after Undo counts the deal once (won " .. (A.setting("stats").won - w0) .. " times)")
    A.press("Undo")
    local B = H.open("tripeaks", { seed = 2, store = A.store })
    tapCard(B, 4, 1)
    check(B.setting("stats").won == w0 + 1, "undo, reopen and win again: still counted once (won " .. (B.setting("stats").won - w0) .. " times)")
end
do
    local bad = 0
    for seed = 1, 40 do
        local A = H.open("tripeaks", { seed = 1400 + seed })
        local prev = H.copy(A.o.keep.get())
        H.monkey(A, 600, function(A, what)
            local s = A.o.keep.get()
            if not s then prev = nil return end
            local ok, why = count(s)
            if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
            if prev and not what:find("press") and #s.waste == #prev.waste + 1 and #s.stock == #prev.stock then
                local d = math.abs(s.waste[#s.waste].r - prev.waste[#prev.waste].r)
                if d ~= 1 and d ~= 12 then bad = bad + 1 check(false, "seed " .. seed .. ": a card played that isn't next to the waste") end
            end
            prev = H.copy(s)
        end, { skip = { "Rules", "Stats" } })
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
