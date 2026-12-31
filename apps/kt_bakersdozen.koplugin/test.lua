-- Baker's Dozen rules: the deal (13 columns of 4, Kings moved under the others), building down by rank in
-- any suit one card at a time, empty columns stay empty, foundations up in suit, random play.
-- Run: luajit apps/kt_bakersdozen.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local GAP = 6
local CW = math.floor((1012 - GAP * 14) / 13)
local function tapCol(A, i) A.tap(GAP + (i - 1) * (CW + GAP) + 20, 300) end
local function tapFound(A) A.tap(500, 20) end
local function piles(s)
    local t = {}
    for i = 1, 13 do t["c" .. i] = s.cols[i] end
    for su = 1, 4 do t["f" .. su] = {} for r = 1, s.found[su] do t["f" .. su][r] = { r = r, s = su } end end
    return t
end
local function count(s) local D = H.deck() for _, p in pairs(piles(s)) do D.list(p) end return D.ok(1) end

for seed = 1, 20 do
    local A = H.open("bakersdozen", { seed = seed })
    A.press("New")
    local s = A.saved()
    local ok = true
    for i = 1, 13 do
        if #s.cols[i] ~= 4 then ok = false end
        local seenOther = false
        for _, c in ipairs(s.cols[i]) do if c.r ~= 13 then seenOther = true elseif seenOther then ok = false end end
    end
    check(ok and count(s), "seed " .. seed .. ": 13 columns of 4, every King under the other cards, 52 cards")
end
local function c(r, s) return { r = r, s = s } end
local function board(cols)
    local t = {} for i = 1, 13 do t[i] = cols[i] or {} end
    return H.open("bakersdozen", { seed = 1, store = { ["bakersdozen/settings.lua"] = { game = { cols = t, found = { 0, 0, 0, 0 }, moves = 0 } } } })
end
do
    local A = board({ { c(5, 1) }, { c(6, 2) }, { c(7, 3) }, {}, { c(1, 4) } })
    tapCol(A, 1); tapCol(A, 2)
    check(#A.saved().cols[2] == 2, "5♠ goes on 6♥ (any suit)")
    tapCol(A, 2); tapCol(A, 3)
    check(#A.saved().cols[3] == 1 and #A.saved().cols[2] == 2, "only the top card moves: 5♠ may not go on 7♦")
    tapCol(A, 3); tapCol(A, 4)
    check(#A.saved().cols[4] == 0, "empty columns stay empty")
    tapCol(A, 5); tapFound(A)
    check(A.saved().found[4] == 1, "A♣ goes home")
end
do
    local bad = 0
    for seed = 1, 30 do
        local A = H.open("bakersdozen", { seed = 800 + seed })
        A.press("New")
        local prev = H.copy(A.saved())
        H.monkey(A, 1500, function(A, what)
            local s = A.saved()
            if not s then return end -- won: nothing kept
            local ok, why = count(s)
            if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
            if not what:find("press") then
                for _, m in ipairs(H.moved(piles, prev, s)) do
                    local legal = m.n == 1 and (m.to:sub(1, 1) == "f" or (m.below and m.below.r == m.first.r + 1))
                    if not legal then bad = bad + 1 check(false, ("seed %d %s: illegal move of %d/%d"):format(seed, what, m.first.r, m.first.s)) end
                end
            end
            prev = H.copy(s)
        end)
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
