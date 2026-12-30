-- La Belle Lucie rules: the deal (17 fans of 3 and one of 1), building down in suit one card at a time,
-- empty fans stay empty, two redeals, one merci, and random play without losing a card.
-- Run: luajit apps/kt_bellelucie.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local BW = 1012
local FW = math.floor((BW - 20) / 4)
local CW = math.floor(FW * 0.44)
local CH = math.floor(CW * 1.4)
local OFF = math.floor((FW - CW - 12) / 2)
local function fanXY(i) return 10 + ((i - 1) % 4) * FW, 10 + math.floor((i - 1) / 4) * (CH + 18) end
local function tapCard(A, i, k) local x, y = fanXY(i) A.tap(x + (k - 1) * OFF + 5, y + 20) end
local function tapFound(A) A.tap(10 + 2 * FW + 20, 10 + 4 * (CH + 18) + 20) end
local function piles(s)
    local t = {}
    for i = 1, 18 do t["p" .. i] = s.fans[i] end
    for su = 1, 4 do t["f" .. su] = {} for r = 1, s.found[su] do t["f" .. su][r] = { r = r, s = su } end end
    return t
end
local function count(s)
    local D = H.deck()
    for i = 1, 18 do D.list(s.fans[i]) end
    for su = 1, 4 do D.run(su, 1, s.found[su]) end
    return D.ok(1)
end
local function state(A) return A.saved() end

for seed = 1, 10 do
    local A = H.open("bellelucie", { seed = seed })
    A.press("New") -- deals and saves
    local s = state(A)
    local shape = true
    for i = 1, 17 do if #s.fans[i] ~= 3 then shape = false end end
    check(shape and #s.fans[18] == 1 and s.redeals == 2 and s.merci == true, "seed " .. seed .. ": 17 fans of 3, one of 1, 2 redeals, merci unused")
    check(count(s), "seed " .. seed .. ": 52 different cards")
end

local function c(r, s) return { r = r, s = s } end
local function board(fans, found, redeals, merci)
    local f = {}
    for i = 1, 18 do f[i] = fans[i] or {} end
    local store = { ["bellelucie/settings.lua"] = { game = { fans = f, found = found or { 0, 0, 0, 0 }, redeals = redeals or 2, merci = merci ~= false } } }
    return H.open("bellelucie", { seed = 1, store = store })
end
do
    local A = board({ { c(9, 2), c(5, 1) }, { c(6, 1) }, { c(6, 3) }, {}, { c(1, 2) } })
    tapCard(A, 1, 2); tapCard(A, 3, 1)
    check(#A.saved().fans[3] == 1 and #A.saved().fans[1] == 2, "5♠ may not go on 6♦")
    tapCard(A, 1, 2); tapCard(A, 2, 1)
    local s = A.saved()
    check(#s.fans[2] == 2 and #s.fans[1] == 1, "5♠ goes on 6♠")
    tapCard(A, 3, 1); tapCard(A, 4, 1)
    s = A.saved()
    check(#s.fans[4] == 0 and #s.fans[3] == 1, "empty fans stay empty")
    tapCard(A, 5, 1); tapFound(A)
    s = A.saved()
    check(s.found[2] == 1 and #s.fans[5] == 0, "A♥ goes home")
end
do
    -- merci: a buried card comes to the top of its fan, once
    local A = board({ { c(9, 2), c(5, 1), c(3, 4) }, { c(6, 1) } })
    A.press("Merci"); tapCard(A, 1, 2)
    local s = A.saved()
    check(s.fans[1][3].r == 5 and s.merci == false and #s.fans[1] == 3, "merci brings the 5♠ to the top")
    A.press("Merci")
    check((A.status or ""):find("used") ~= nil, "only one merci: " .. tostring(A.status))
    -- a tap just left of a fan's first card, in merci mode, keeps every card
    local B = board({ { c(9, 2), c(5, 1), c(3, 4) }, { c(6, 1) } })
    B.press("Merci")
    local x, y = fanXY(1)
    B.tap(x - 3, y + 20)
    s = B.saved()
    local D = H.deck()
    for i = 1, 18 do D.list(s.fans[i]) end
    check(D.n == 4 and #s.fans[1] == 3, "merci tap at a fan's left edge loses no card (" .. D.n .. " cards, fan of " .. #s.fans[1] .. ")")
    check(s.merci or s.fans[1][3].r == 9, "a merci tap at a fan's left edge is not used up for nothing (it brings up the first card)")
end
do
    -- redeals: two, then none
    local A = board({ { c(9, 2), c(5, 1), c(3, 4) }, { c(6, 1) } })
    A.press("Redeal"); A.press("Redeal")
    local s = A.saved()
    check(s.redeals == 0 and #s.fans[1] == 3 and #s.fans[2] == 1, "two redeals, fans of three again")
    A.press("Redeal")
    check((A.status or ""):find("No redeals") ~= nil, "no third redeal")
end

do
    local bad = 0
    for seed = 1, 30 do
        local A = H.open("bellelucie", { seed = 400 + seed })
        A.press("New")
        local prev = H.copy(A.saved())
        H.monkey(A, 1500, function(A, what)
            local s = A.saved()
            if not s then prev = nil return end
            local ok, why = count(s)
            if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
            if prev and not what:find("press") and s.merci == prev.merci then
                for _, m in ipairs(H.moved(piles, prev, s)) do
                    local legal = m.n == 1 and (m.to:sub(1, 1) == "f" or (m.below and m.below.s == m.first.s and m.below.r == m.first.r + 1))
                    if not legal then bad = bad + 1 check(false, ("seed %d %s: illegal move of %d/%d"):format(seed, what, m.first.r, m.first.s)) end
                end
            end
            -- every fan stays inside its own slot (long fans close up)
            for _, d in ipairs(A.paint()) do
                if d[2] + d[4] > A.bh or d[1] + d[3] > A.bw then check(false, "seed " .. seed .. ": a card drawn off the board") return false end
            end
            for i = 1, 18 do
                local n = #s.fans[i]
                if n > 1 then
                    local fx = fanXY(i)
                    local last
                    for _, d in ipairs(A.drawn) do if d[1] >= fx and d[1] < fx + FW and d[2] == select(2, fanXY(i)) then last = math.max(last or 0, d[1] + d[3]) end end
                    if last and last > fx + FW - 5 then check(false, "seed " .. seed .. ": fan " .. i .. " of " .. n .. " runs into the next one") return false end
                end
            end
            prev = H.copy(s)
        end, { skip = { "Rules" } })
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
