-- Cruel rules: the deal (aces home, twelve piles of four), building down in suit one card at a time,
-- empty piles stay empty, the redeal (gathered in order, dealt in fours, no shuffle), a damaged tally,
-- and random play without losing a card.
-- Run: luajit apps/kt_cruel.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local GAP, BW, BH = 12, 1012, 1098
local CW = math.floor((BW - GAP * 7) / 6)
local FCH = math.floor(math.floor(CW * 0.8) * 1.4)
local TOP = 10 + FCH + 16
local ROWH = math.floor((BH - TOP) / 2)
local function tapPile(A, i) A.tap(GAP + ((i - 1) % 6) * (CW + GAP) + 20, TOP + math.floor((i - 1) / 6) * ROWH + 20) end
local function tapFound(A) A.tap(BW / 2, 20) end
local function piles(s)
    local t = {}
    for i = 1, 12 do t["p" .. i] = s.piles[i] end
    for su = 1, 4 do t["f" .. su] = {} for r = 1, s.found[su] do t["f" .. su][r] = { r = r, s = su } end end
    return t
end
local function count(s)
    local D = H.deck()
    for i = 1, 12 do D.list(s.piles[i]) end
    for su = 1, 4 do D.run(su, 1, s.found[su]) end
    return D.ok(1)
end

for seed = 1, 10 do
    local A = H.open("cruel", { seed = seed })
    A.press("Redeal") -- nothing to change yet: no save; New (confirmed) saves
    A.press("New")
    local s = A.saved()
    local shape = s.found[1] == 1 and s.found[2] == 1 and s.found[3] == 1 and s.found[4] == 1
    for i = 1, 12 do if #s.piles[i] ~= 4 then shape = false end end
    check(shape, "seed " .. seed .. ": aces home, 12 piles of 4")
    check(count(s), "seed " .. seed .. ": 52 different cards")
end

local function c(r, s) return { r = r, s = s } end
local function board(p, found, store)
    local t = {}
    for i = 1, 12 do t[i] = p[i] or {} end
    store = store or {}
    store["cruel/settings.lua"] = store["cruel/settings.lua"] or {}
    store["cruel/settings.lua"].game = { piles = t, found = found or { 1, 1, 1, 1 }, moves = 0, redeals = 0 }
    return H.open("cruel", { seed = 1, store = store })
end
do
    local A = board({ { c(9, 2), c(5, 1) }, { c(6, 1) }, { c(6, 3) }, {}, { c(2, 2) } })
    tapPile(A, 1); tapPile(A, 3)
    check(#A.saved().piles[3] == 1, "5♠ may not go on 6♦")
    tapPile(A, 1); tapPile(A, 2)
    local s = A.saved()
    check(#s.piles[2] == 2 and #s.piles[1] == 1, "5♠ goes on 6♠")
    tapPile(A, 3); tapPile(A, 4)
    check(#A.saved().piles[4] == 0, "empty piles stay empty")
    tapPile(A, 5); tapFound(A)
    check(A.saved().found[2] == 2, "2♥ goes home on the A♥")
    -- redeal: in order, fours, no shuffle
    local B = board({ { c(9, 2), c(5, 1) }, { c(6, 1) }, { c(6, 3), c(7, 3), c(8, 3) } })
    B.press("Redeal")
    s = B.saved()
    check(#s.piles[1] == 4 and #s.piles[2] == 2 and #s.piles[3] == 0 and s.piles[1][3].r == 6 and s.piles[1][3].s == 1 and s.piles[2][2].r == 8 and s.redeals == 1,
        "a redeal gathers the piles in order and deals them in fours")
end
do
    -- a damaged tally doesn't stop the app from opening
    for _, bad in ipairs({ "x", { games = "x", wins = {} }, { games = -3 } }) do
        local store = { ["cruel/settings.lua"] = { stats = bad } }
        local ok, e = pcall(H.open, "cruel", { seed = 1, store = store })
        check(ok, "opens with a damaged tally: " .. tostring(e))
        if ok then
            local st = store["cruel/settings.lua"].stats
            check(type(st) == "table" and type(st.games) == "number" and st.games >= 1 and type(st.wins) == "number" and st.wins >= 0, "the tally restarts from what is readable")
        end
    end
end

do
    local bad = 0
    for seed = 1, 30 do
        local A = H.open("cruel", { seed = 500 + seed })
        A.press("New")
        local prev = H.copy(A.saved())
        H.monkey(A, 1500, function(A, what)
            local s = A.saved()
            if not s then prev = nil return end
            local ok, why = count(s)
            if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
            if prev and not what:find("press") then
                for _, m in ipairs(H.moved(piles, prev, s)) do
                    local legal = m.n == 1 and (m.to:sub(1, 1) == "f" or (m.below and m.below.s == m.first.s and m.below.r == m.first.r + 1))
                    if not legal then bad = bad + 1 check(false, ("seed %d %s: illegal move of %d/%d"):format(seed, what, m.first.r, m.first.s)) end
                end
            end
            prev = H.copy(s)
        end, { press = 10 })
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
