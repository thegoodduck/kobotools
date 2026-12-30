-- Pyramid rules: the deal (28 in the pyramid, 24 in the stock), pairs that make 13 (K alone), what is free,
-- two redeals, the win (the pyramid cleared, not 28 cards from anywhere), random play.
-- Run: luajit apps/kt_pyramid.koplugin/test.lua
local S = dofile("apps/kt_pyramid.koplugin/kostub.lua")
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; if bad < 30 then print("FAIL " .. what) end end return ok end
local function mk(s, r) return s * 16 + r end
-- geometry of app.lua on the 1072 x 1448 screen (one button row)
local Bw, Bh = 1072, 1448 - 78 - 64 - (104 + 12) - 16 - 12
local CW = 138
local CH = math.floor(CW * 1.4)
local vs = math.min(124, math.floor((Bh - 2 * CH - 60) / 6))
local rowY = 6 + 6 * vs + CH + 36
local function idx(r, i) return r * (r - 1) / 2 + i end
local function at(r, i) return math.floor(Bw / 2 + (i - (r + 1) / 2) * 148 - CW / 2) + 20, 6 + (r - 1) * vs + 20 end
local function tapCard(A, r, i) local x, y = at(r, i) A.tap(x, y) end
local function tapWaste(A) A.tap(208 + 20, rowY + 20) end
local function tapStock(A) A.tap(40 + 20, rowY + 20) end
local function left(g) local k = 0 for i = 1, 28 do if g.pyr[i] ~= 0 then k = k + 1 end end return k end
local function count(g)
    local seen, k = {}, 0
    local function add(id) k = k + 1; seen[id] = (seen[id] or 0) + 1 end
    for i = 1, 28 do if g.pyr[i] ~= 0 then add(g.pyr[i]) end end
    for _, id in ipairs(g.stock) do add(id) end
    for _, id in ipairs(g.waste) do add(id) end
    for id, c in pairs(seen) do if c > 1 then return false end end
    return true, k
end
local function open(g, seed)
    math.randomseed(seed or 1)
    local store = g and { ["/data/pyramid/state.lua"] = { game = g } } or nil
    local real = math.randomseed
    math.randomseed = function() end -- the app seeds from the clock; keep the test's seed
    local A = S.open("pyramid", store)
    math.randomseed = real
    return A
end

-- the deal
for seed = 1, 10 do
    local A = open(nil, seed)
    A.press("Draw") -- saves the game
    local g = A.game()
    local ok, k = count(g)
    check(ok and k == 52 and left(g) == 28 and #g.stock + #g.waste == 24 and g.recycles == 2, "seed " .. seed .. ": 28 in the pyramid, 24 to draw, 2 redeals")
end

-- a set-up pyramid: only the apex (5♠) and row 2 (8♥, Q♣) left
local function game(pyr, stock, waste, removed)
    local p = {}
    for i = 1, 28 do p[i] = pyr[i] or 0 end
    return { pyr = p, stock = stock or {}, waste = waste or {}, recycles = 2, removed = removed, moves = 5, over = false }
end
do
    local A = open(game({ [1] = mk(1, 5), [2] = mk(2, 8), [3] = mk(4, 12) }, { mk(3, 1) }, { mk(3, 13) }, 25))
    tapCard(A, 1, 1)
    check(A.status == "That card is covered", "the apex is covered by row 2: " .. tostring(A.status))
    -- the K from the waste is removed alone; that does not clear the pyramid
    tapWaste(A)
    local g = A.game()
    check(#g.waste == 0 and left(g) == 3, "a King on the waste is removed alone")
    check(not g.over, "removing waste cards doesn't count towards clearing the pyramid")
    -- Q♣ + A♦ (drawn) = 13
    tapStock(A); tapCard(A, 2, 2); tapWaste(A)
    g = A.game()
    check(g.pyr[3] == 0 and #g.waste == 0 and left(g) == 2, "Q + A make 13")
    -- 8♥ + 5♠: the 5 is still covered by the 8 itself, so not a pair
    tapCard(A, 2, 1); tapCard(A, 1, 1)
    g = A.game()
    check(g.pyr[1] ~= 0 and g.pyr[2] ~= 0, "a card can't pair with one that covers it")
end
do
    -- the last pyramid card goes: that is the win
    local A = open(game({ [1] = mk(1, 13) }, { mk(2, 3) }, {}, 27))
    tapCard(A, 1, 1)
    local g = A.game()
    check(g.over and left(g) == 0, "clearing the pyramid wins: " .. tostring(A.status))
    -- two Kings removed from the waste don't clear a pyramid that still holds two cards
    local B = open(game({ [1] = mk(1, 6), [2] = mk(2, 7) }, { mk(4, 13) }, { mk(3, 13) }, 26))
    tapWaste(B); tapStock(B); tapWaste(B)
    check(#B.game().waste == 0 and not B.game().over and not (B.status or ""):find("cleared"), "waste Kings don't count as pyramid cards: " .. tostring(B.status))
    -- a saved game whose count went wrong that way is read from the pyramid itself
    local C = open(game({ [1] = mk(1, 6), [2] = mk(2, 7) }, {}, { mk(3, 13) }, 27))
    tapWaste(C)
    check(not C.game().over and not (C.status or ""):find("cleared"), "a count saved wrong is read from the pyramid: " .. tostring(C.status))
end
do
    -- redeals: two, then no more
    local A = open(game({ [22] = mk(1, 2) }, { mk(2, 3) }, {}, 27))
    tapStock(A); tapStock(A)
    check(#A.game().stock == 1 and A.game().recycles == 1, "an empty stock turns the waste over (redeal 1)")
    tapStock(A); tapStock(A); tapStock(A)
    check(A.game().recycles == 0 and #A.game().stock == 0, "redeal 2")
    tapStock(A)
    check(A.status == "No more cards to draw", "no third redeal: " .. tostring(A.status))
end

-- random play: cards never lost, the pyramid cleared only when it is empty
do
    for seed = 1, 40 do
        local A = open(nil, 300 + seed)
        for step = 1, 600 do
            local p = math.random(100)
            if p <= 6 then A.press("Undo") elseif p <= 10 then A.press("Auto") elseif p <= 25 then tapStock(A)
            elseif p <= 40 then tapWaste(A)
            else local r = math.random(7) tapCard(A, r, math.random(r)) end
            local g = A.game()
            if g then
                local ok = count(g)
                if not check(ok, "seed " .. seed .. " step " .. step .. ": a card doubled") then break end
                if not check(not g.over or left(g) == 0, "seed " .. seed .. " step " .. step .. ": game over with " .. left(g) .. " pyramid cards left") then break end
                if g.over then break end
            end
        end
    end
end
print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
