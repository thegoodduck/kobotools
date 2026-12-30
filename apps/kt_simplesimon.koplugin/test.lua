-- Simple Simon rules: the deal (ten columns of 8, 8, 8, 7, 6, 5, 4, 3, 2, 1, all face up), building down by
-- rank in any suit, moving only runs of one suit, any run to an empty column, K..A suits cleared, random play.
-- Run: luajit apps/kt_simplesimon.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local GAP = 6
local CW = math.floor((1012 - GAP * 11) / 10)
local CH = math.floor(CW * 1.4)
local function stepOf(n) local st = math.floor(CH * 0.36) if n > 1 then st = math.min(st, math.floor((1098 - 60 - CH - 6) / (n - 1))) end return st end
local function tapCard(A, i, k) local s = A.saved() A.tap(GAP + (i - 1) * (CW + GAP) + 20, 60 + (k - 1) * stepOf(#s.cols[i]) + 5) end
local function piles(s)
    local t = {}
    for i = 1, 10 do t["c" .. i] = s.cols[i] end
    for k, su in ipairs(s.done) do t["d" .. k] = {} for r = 13, 1, -1 do t["d" .. k][#t["d" .. k] + 1] = { r = r, s = su } end end
    return t
end
local function count(s) local D = H.deck() for _, p in pairs(piles(s)) do D.list(p) end return D.ok(1) end

for seed = 1, 20 do
    local A = H.open("simplesimon", { seed = seed })
    A.press("New")
    local s = A.saved()
    local want, ok = { 8, 8, 8, 7, 6, 5, 4, 3, 2, 1 }, true
    for i = 1, 10 do if #s.cols[i] ~= want[i] then ok = false end end
    check(ok and #s.done == 0 and count(s), "seed " .. seed .. ": columns of 8,8,8,7,6,5,4,3,2,1, 52 cards")
end
local function c(r, s) return { r = r, s = s } end
local function board(cols, done)
    local t = {} for i = 1, 10 do t[i] = cols[i] or {} end
    return H.open("simplesimon", { seed = 1, store = { ["simplesimon/settings.lua"] = { game = { cols = t, done = done or {}, moves = 0 } } } })
end
do
    local A = board({ { c(9, 2), c(6, 1), c(5, 1) }, { c(7, 3) }, { c(6, 3), c(5, 2) }, {} })
    tapCard(A, 1, 2); tapCard(A, 2, 1)
    check(#A.saved().cols[2] == 3 and #A.saved().cols[1] == 1, "the 6♠-5♠ run goes on 7♦ (any suit)")
    tapCard(A, 3, 1); tapCard(A, 4, 1)
    check(#A.saved().cols[4] == 1 and A.saved().cols[4][1].r == 5, "a 6♦-5♥ (two suits) is not a run: only the 5♥ moves")
    -- a whole K..A of one suit is cleared
    local run = {} for r = 13, 2, -1 do run[#run + 1] = c(r, 4) end
    local B = board({ run, { c(1, 4) }, { c(3, 2) } })
    tapCard(B, 2, 1); tapCard(B, 1, 1)
    check(#B.saved().done == 1 and #B.saved().cols[1] == 0, "K..A of clubs is cleared")
end
do
    local bad = 0
    for seed = 1, 30 do
        local A = H.open("simplesimon", { seed = 1200 + seed })
        A.press("New")
        local prev = H.copy(A.saved())
        H.monkey(A, 1500, function(A, what)
            local s = A.saved()
            if not s then prev = nil return end
            local ok, why = count(s)
            if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
            if prev and not what:find("press") then
                for _, m in ipairs(H.moved(piles, prev, s)) do
                    if m.to:sub(1, 1) == "c" then
                        local col = s.cols[tonumber(m.to:sub(2))]
                        local legal = not m.below or m.below.r == m.first.r + 1
                        for k = #col - m.n + 1, #col - 1 do if col[k + 1].s ~= col[k].s or col[k + 1].r ~= col[k].r - 1 then legal = false end end
                        if not legal then bad = bad + 1 check(false, ("seed %d %s: illegal move of %d cards from %d/%d"):format(seed, what, m.n, m.first.r, m.first.s)) end
                    end
                end
            end
            prev = H.copy(s)
        end, { skip = { "Stats" } })
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
