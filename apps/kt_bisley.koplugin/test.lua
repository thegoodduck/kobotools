-- Bisley rules: the deal (aces home, four columns of 3 and nine of 4), building up or down in suit one card
-- at a time, empty columns stay empty, Ace piles up and King piles down until they meet, random play.
-- Run: luajit apps/kt_bisley.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local GAP = 8
local FW = math.floor((1012 - GAP * 9) / 8)
local FH = math.floor(FW * 1.4)
local CW = math.floor((1012 - GAP * 8) / 7)
local BAND = math.floor((1098 - FH - 30) / 2)
local function tapCol(A, i)
    if i <= 7 then A.tap(GAP + (i - 1) * (CW + GAP) + 20, FH + 24 + 10)
    else A.tap(GAP + (i - 8) * (CW + GAP) + math.floor((CW + GAP) / 2) + 20, FH + 24 + BAND + 10) end
end
local function tapFound(A, k) A.tap(GAP + (k - 1) * (FW + GAP) + 20, 20) end
local function piles(s)
    local t = {}
    for i = 1, 13 do t["c" .. i] = s.cols[i] end
    for su = 1, 4 do
        t["u" .. su] = {} for r = 1, s.up[su] do t["u" .. su][r] = { r = r, s = su } end
        t["d" .. su] = {} if s.down[su] > 0 then for r = 13, s.down[su], -1 do t["d" .. su][#t["d" .. su] + 1] = { r = r, s = su } end end
    end
    return t
end
local function count(s) local D = H.deck() for _, p in pairs(piles(s)) do D.list(p) end return D.ok(1) end

for seed = 1, 20 do
    local A = H.open("bisley", { seed = seed })
    A.press("New")
    local s = A.saved()
    if s then
        local ok = true
        for i = 1, 13 do if #s.cols[i] ~= (i <= 4 and 3 or 4) then ok = false end end
        check(ok and s.up[1] == 1 and s.up[4] == 1 and s.down[1] == 0 and count(s), "seed " .. seed .. ": aces home, 4 x 3 + 9 x 4, 52 cards")
    end
end
local function c(r, s) return { r = r, s = s } end
local function board(cols, up, down)
    local t = {} for i = 1, 13 do t[i] = cols[i] or {} end
    return H.open("bisley", { seed = 1, store = { ["bisley/settings.lua"] = { game = { cols = t, up = up or { 1, 1, 1, 1 }, down = down or { 0, 0, 0, 0 } } } } })
end
do
    local A = board({ { c(5, 1) }, { c(6, 1) }, { c(4, 1) }, { c(6, 2) }, { c(13, 3) }, { c(2, 4) }, {}, { c(9, 2) } })
    tapCol(A, 1); tapCol(A, 4)
    check(#A.saved().cols[4] == 1, "5♠ may not go on 6♥")
    tapCol(A, 1); tapCol(A, 2)
    check(#A.saved().cols[2] == 2, "5♠ goes on 6♠ (down)")
    tapCol(A, 2); tapCol(A, 3)
    check(#A.saved().cols[3] == 2, "5♠ goes on 4♠ (up)")
    tapCol(A, 8); tapCol(A, 7)
    check(#A.saved().cols[7] == 0, "empty columns stay empty")
    tapCol(A, 5); tapFound(A, 7)
    check(A.saved().down[3] == 13, "K♦ starts the ♦ King pile")
    tapCol(A, 6); tapFound(A, 4)
    check(A.saved().up[4] == 2, "2♣ goes on the A♣")
    -- the piles meet: with A..6♥ up and K..8♥ down, the 7♥ may go on either and the suit is done
    local B = board({ { c(7, 2) }, { c(3, 1) }, { c(2, 4) }, { c(3, 4) } }, { 1, 6, 1, 1 }, { 0, 8, 0, 0 })
    tapCol(B, 1); tapFound(B, 6)
    local s = B.saved()
    check(s and (s.up[2] == 7 or s.down[2] == 7), "the 7♥ closes the gap")
end
-- long columns close up inside their band: a top-band column of 12 to 15 cards ends above the lower band,
-- a lower-band one above the bottom of the board, and a tap on the last card still picks that column
do
    for n = 12, 15 do
        local long = { c(12, 2), c(11, 3), c(10, 4) }
        for r = 2, n - 2 do long[#long + 1] = c(r, 1) end
        local A = board({ long, {}, { c(2, 4) }, {}, {}, {}, {}, H.copy(long) }) -- the 2♣ can go home: not stuck
        local lowTop = FH + 24 + BAND
        local top, low = 0, 0
        for _, d in ipairs(A.paint()) do
            if d[1] == GAP and d[2] >= FH + 24 and d[2] < lowTop then top = math.max(top, d[2] + d[4]) end
            if d[2] >= lowTop then low = math.max(low, d[2] + d[4]) end
        end
        check(top > 0 and top <= lowTop, n .. " cards in column 1 end at y " .. top .. ", above the lower band at " .. lowTop)
        check(low > 0 and low <= 1098, n .. " cards in column 8 end at y " .. low .. ", on the board")
        -- tap the last (fully shown) card of column 1 and send it to column 2: refused (empty), still picked
        A.tap(GAP + 20, top - 20)
        check((A.status or ""):find("tap where it goes") ~= nil, n .. " cards: the last card of a long column can be picked")
    end
end
do
    local bad = 0
    for seed = 1, 30 do
        local A = H.open("bisley", { seed = 900 + seed })
        A.press("New")
        local prev = A.saved() and H.copy(A.saved())
        H.monkey(A, 1500, function(A, what)
            local s = A.saved()
            if not s then prev = nil return end
            local ok, why = count(s)
            if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
            for su = 1, 4 do if s.down[su] > 0 and s.up[su] >= s.down[su] then check(false, "the piles of a suit overlap") return false end end
            if prev and not what:find("press") then
                for _, m in ipairs(H.moved(piles, prev, s)) do
                    local k = m.to:sub(1, 1)
                    local legal = m.n == 1 and (k == "u" or k == "d" or (m.below and m.below.s == m.first.s and math.abs(m.below.r - m.first.r) == 1))
                    if not legal then bad = bad + 1 check(false, ("seed %d %s: illegal move of %d/%d"):format(seed, what, m.first.r, m.first.s)) end
                end
            end
            prev = H.copy(s)
        end)
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
