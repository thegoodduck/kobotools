-- Beleaguered Castle rules: the deal (aces home, eight rows of six), building down by rank in any suit one
-- card at a time, any card to an empty row, foundations up in suit, safe cards going home, random play.
-- Run: luajit apps/kt_castle.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local HALF = math.floor((1012 - 40) / 2)
local RH = math.floor(math.min(200, (1098 - 160) / 4))
local function tapRow(A, i) A.tap(i <= 4 and 40 or (20 + HALF + 40), 150 + ((i - 1) % 4) * RH + 20) end
local function tapFound(A, s) A.tap(20 + (s - 1) * (math.floor((1012 - 100) / 4) + 20) + 20, 40) end
local function piles(s)
    local t = {}
    for i = 1, 8 do t["r" .. i] = s.r[i] end
    for su = 1, 4 do t["f" .. su] = {} for r = 1, s.f[su] do t["f" .. su][r] = { r = r, s = su } end end
    return t
end
local function count(s) local D = H.deck() for _, p in pairs(piles(s)) do D.list(p) end return D.ok(1) end

for seed = 1, 20 do
    local A = H.open("castle", { seed = seed })
    local s = A.o.keep.get()
    local n, home = 0, s.f[1] + s.f[2] + s.f[3] + s.f[4]
    for i = 1, 8 do n = n + #s.r[i] end
    check(count(s) and n + home == 52 and math.min(s.f[1], s.f[2], s.f[3], s.f[4]) >= 1, "seed " .. seed .. ": aces home, 52 cards")
end
do
    -- the deal itself, before safe cards go home: eight rows of six
    math.randomseed(5)
    local A = H.open("castle", { seed = 5 })
    local s = A.o.keep.get()
    local n = 0 for i = 1, 8 do n = n + #s.r[i] end
    check(n >= 40, "most cards stay in the rows after the safe ones go home")
end
local function c(r, s) return { r = r, s = s } end
local function board(rows, f)
    local t = {} for i = 1, 8 do t[i] = rows[i] or {} end
    return H.open("castle", { seed = 1, store = { ["castle/game.lua"] = { game = { r = t, f = f or { 1, 1, 1, 1 }, m = 0 } } } })
end
do
    local A = board({ { c(9, 2), c(5, 1) }, { c(6, 3) }, { c(7, 1) }, {}, { c(13, 4) } }, { 3, 3, 3, 3 })
    tapRow(A, 1); tapRow(A, 3)
    check(#A.o.keep.get().r[3] == 1, "5♠ may not go on 7♠")
    tapRow(A, 1); tapRow(A, 2)
    check(#A.o.keep.get().r[2] == 2 and #A.o.keep.get().r[1] == 1, "5♠ goes on 6♦ (any suit)")
    tapRow(A, 5); tapRow(A, 4)
    check(#A.o.keep.get().r[4] == 1, "any card goes to an empty row")
    tapRow(A, 1); tapFound(A, 2)
    check(#A.o.keep.get().r[1] == 1, "9♥ can't go home on the 3♥")
end
-- the win counts once: Undo of the winning move takes it back, and winning again (now or after reopening)
-- adds it once more
do
    local A = board({ { c(13, 1) } }, { 12, 13, 13, 13 })
    local w0 = A.setting("wins") or 0
    local function win(X) tapRow(X, 1); tapFound(X, 1) end
    win(A)
    check((A.status or ""):find("Castle taken") ~= nil and A.setting("wins") == w0 + 1, "the last King home wins and counts: " .. tostring(A.status))
    A.press("Undo")
    check(A.setting("wins") == w0 and #A.o.keep.get().r[1] == 1, "Undo puts the King back and takes the win back")
    win(A)
    check(A.setting("wins") == w0 + 1, "winning again after Undo counts the deal once (won " .. (A.setting("wins") - w0) .. " times)")
    A.press("Undo")
    local B = H.open("castle", { seed = 2, store = A.store })
    win(B)
    check(B.setting("wins") == w0 + 1, "undo, reopen and win again: still counted once (won " .. (B.setting("wins") - w0) .. " times)")
end
do
    local bad = 0
    for seed = 1, 30 do
        local A = H.open("castle", { seed = 1100 + seed })
        local prev = H.copy(A.o.keep.get())
        H.monkey(A, 1500, function(A, what)
            local s = A.o.keep.get()
            if not s then prev = nil return end
            local ok, why = count(s)
            if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
            if prev and not what:find("press") then
                for _, m in ipairs(H.moved(piles, prev, s)) do
                    local legal = m.to:sub(1, 1) == "f" or (m.n == 1 and (not m.below or m.below.r == m.first.r + 1))
                    if not legal then bad = bad + 1 check(false, ("seed %d %s: illegal move of %d/%d"):format(seed, what, m.first.r, m.first.s)) end
                end
            end
            prev = H.copy(s)
        end, { skip = { "Rules" } })
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
