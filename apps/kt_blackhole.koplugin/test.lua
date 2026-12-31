-- Black Hole rules: the deal (A♠ in the hole, 17 fans of 3), playing fan tops one rank up or down (K–A
-- wrapping or not), undo, and random play without losing a card.
-- Run: luajit apps/kt_blackhole.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local GAP = 10
local FW = math.floor((1012 - GAP * 5) / 4)
local ROWH = math.floor((1098 - GAP * 6) / 5)
local function tapFan(A, i) A.tap(GAP + ((i - 1) % 4) * (FW + GAP) + 20, GAP + math.floor((i - 1) / 4) * (ROWH + GAP) + 20) end
local function count(s) local D = H.deck() for i = 1, 17 do D.list(s.fans[i]) end D.list(s.hole) return D.ok(1) end

for seed = 1, 20 do
    local A = H.open("blackhole", { seed = seed })
    A.press("New")
    local s = A.saved()
    local ok = #s.hole == 1 and s.hole[1].r == 1 and s.hole[1].s == 1
    for i = 1, 17 do if #s.fans[i] ~= 3 then ok = false end end
    check(ok and count(s), "seed " .. seed .. ": A♠ in the hole, 17 fans of 3, 52 cards")
end
local function c(r, s) return { r = r, s = s } end
local function board(fans, hole, wrap)
    local t = {} for i = 1, 17 do t[i] = fans[i] or {} end
    return H.open("blackhole", { seed = 1, store = { ["blackhole/settings.lua"] = { wrap = wrap, game = { fans = t, hole = hole } } } })
end
do
    local A = board({ { c(5, 2), c(2, 3) }, { c(3, 1) }, { c(13, 4) }, { c(4, 1) } }, { c(1, 1) }, true)
    tapFan(A, 2)
    check(#A.saved().hole == 1, "a 3 can't follow an Ace")
    tapFan(A, 1)
    check(#A.saved().hole == 2 and A.saved().hole[2].r == 2, "the 2♦ follows the A♠")
    tapFan(A, 2)
    check(#A.saved().hole == 3, "then the 3♠")
    A.press("Undo"); A.press("Undo")
    check(#A.saved().hole == 1 and #A.saved().fans[1] == 2, "undo puts the cards back on their fans")
    local C = board({ { c(13, 4) }, { c(12, 1) } }, { c(1, 1) }, true)
    tapFan(C, 1)
    check(#C.saved().hole == 2, "a King follows an Ace when K–A wrap")
    local B = board({ { c(13, 4) }, { c(2, 1) } }, { c(1, 1) }, false)
    tapFan(B, 1)
    check(#B.saved().hole == 1 and #B.saved().fans[1] == 1, "no K on A when they don't wrap")
end
do
    local bad = 0
    for _, wrap in ipairs({ true, false }) do
        for seed = 1, 30 do
            local A = H.open("blackhole", { seed = 1000 + seed, store = { ["blackhole/settings.lua"] = { wrap = wrap } } })
            A.press("New")
            local prev = H.copy(A.saved())
            H.monkey(A, 400, function(A, what)
                local s = A.saved()
                if not s then return end
                local ok, why = count(s)
                if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
                if #s.hole == #prev.hole + 1 then
                    local d = math.abs(s.hole[#s.hole].r - prev.hole[#prev.hole].r)
                    if not (d == 1 or (wrap and d == 12)) then bad = bad + 1 check(false, "seed " .. seed .. ": a card fell in that isn't next to the hole's top") end
                end
                prev = H.copy(s)
            end, { skip = { "Stats", "K–A" } })
        end
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
