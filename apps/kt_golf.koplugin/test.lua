-- Golf rules: the deal (seven columns of five, one card on the waste, 16 in the stock), only front cards
-- play, one rank up or down (no K–A wrap), the game ends when nothing can play and the stock is empty,
-- and random play without losing a card.
-- Run: luajit apps/kt_golf.koplugin/test.lua
local S = dofile("apps/kt_pyramid.koplugin/kostub.lua")
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; if bad < 30 then print("FAIL " .. what) end end return ok end
local function mk(s, r) return s * 16 + r end
local Bw, Bh = 1072, 1448 - 78 - 64 - (104 + 12) - 16 - 12
local colw = math.floor(Bw / 7)
local CW = colw - 12
local CH = math.floor(CW * 1.4)
local off = math.min(120, math.floor((Bh - 2 * CH - 110) / 4))
local rowY = 10 + CH + 4 * off + 50
local function tapCol(A, c) local k = #A.game().cols[c] A.tap((c - 1) * colw + 30, 10 + math.max(0, k - 1) * off + 20) end
local function tapStock(A) A.tap(math.floor(Bw / 2) - CW - 20 + 20, rowY + 20) end
local function count(g)
    local seen, k = {}, 0
    local function add(id) k = k + 1; if seen[id] then return false end seen[id] = true return true end
    for c = 1, 7 do for _, id in ipairs(g.cols[c]) do if not add(id) then return false end end end
    for _, id in ipairs(g.stock) do if not add(id) then return false end end
    for _, id in ipairs(g.waste) do if not add(id) then return false end end
    return k == 52
end
local function open(g, seed)
    local real = math.randomseed
    real(seed or 1)
    math.randomseed = function() end -- the app seeds from the clock; keep the test's seed
    local A = S.open("golf", g and { ["/data/golf/state.lua"] = { game = g } } or nil)
    math.randomseed = real
    return A
end
for seed = 1, 10 do
    local A = open(nil, seed)
    tapStock(A)
    local g = A.game()
    local ok = #g.stock == 15 and #g.waste == 2
    for c = 1, 7 do if #g.cols[c] ~= 5 then ok = false end end
    check(ok and count(g), "seed " .. seed .. ": seven columns of five, 16 + 1 to draw from, 52 cards")
end
local function game(cols, stock, waste)
    local t = {} for c = 1, 7 do t[c] = cols[c] or {} end
    return { cols = t, stock = stock or {}, waste = waste, moves = 1, over = false }
end
do
    local A = open(game({ { mk(1, 9), mk(2, 5) }, { mk(1, 13) }, { mk(3, 7) } }, { mk(4, 2) }, { mk(1, 6) }))
    tapCol(A, 2)
    check(#A.game().cols[2] == 1, "a King doesn't go on a 6")
    tapCol(A, 1)
    check(#A.game().cols[1] == 1 and #A.game().waste == 2, "the 5♥ (front card) goes on the 6")
    tapCol(A, 3)
    check(#A.game().cols[3] == 1, "a 7 doesn't go on a 5")
    local B = open(game({ { mk(1, 1) }, { mk(2, 5) } }, { mk(4, 9) }, { mk(1, 13) }))
    tapCol(B, 1)
    check(#B.game().cols[1] == 1, "an Ace doesn't go on a King (no wrap)")
    tapStock(B)
    check(B.game().over and (B.status or ""):find("Stuck") ~= nil, "nothing to play and no stock: the game ends: " .. tostring(B.status))
end
do
    for seed = 1, 40 do
        local A = open(nil, 1500 + seed)
        tapStock(A) -- the first draw saves the game
        local prev = A.game().waste[#A.game().waste]
        for step = 1, 300 do
            local p = math.random(100)
            if p <= 5 then A.press("Undo") elseif p <= 9 then A.press("Auto") elseif p <= 30 then tapStock(A)
            else tapCol(A, math.random(7)) end
            local g = A.game()
            if g then
                if not check(count(g), "seed " .. seed .. " step " .. step .. ": cards lost or doubled") then break end
                if g.over then break end
            end
        end
    end
end
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
