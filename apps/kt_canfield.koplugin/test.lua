-- Canfield rules: the deal (13 reserve, one base card home, four tableau cards, 34 in the stock), building
-- down in alternate colours with K on A, foundations up in suit from the base rank (wrapping), empty tableau
-- piles refilled from the reserve, and random play without losing a card.
-- Run: luajit apps/kt_canfield.koplugin/test.lua
local H = dofile("apps/kt_yukon.koplugin/solitest.lua")
local T = H.checker()
local check = T.check
local function red(c) return c.s == 2 or c.s == 3 end
local function foundPile(f, base)
    local t = {}
    if f then for k = 0, (f.r - base) % 13 do t[#t + 1] = { r = (base - 1 + k) % 13 + 1, s = f.s } end end
    return t
end
local function piles(s)
    local t = { reserve = s.reserve, stock = s.stock, waste = s.waste }
    for i = 1, 4 do t["t" .. i] = s.tab[i]; t["f" .. i] = foundPile(s.found[i], s.base) end
    return t
end
local function count(s)
    local D = H.deck()
    for _, p in pairs(piles(s)) do D.list(p) end
    return D.ok(1)
end

for seed = 1, 10 do
    local A = H.open("canfield", { seed = seed })
    A.press("New deal")
    local s = A.saved()
    check(#s.reserve == 13 and #s.stock == 34 and #s.waste == 0 and s.found[1] and s.found[1].r == s.base and not s.found[2], "seed " .. seed .. ": 13 reserve, 34 stock, the base card home")
    local four = true
    for i = 1, 4 do if #s.tab[i] ~= 1 then four = false end end
    check(four and count(s), "seed " .. seed .. ": four tableau cards, 52 different cards")
end

-- the win counts once: Undo of the winning move takes it back, and winning again (now or after
-- reopening) adds it once more
do
    local game = { base = 1, reserve = {}, stock = {}, waste = {}, tab = { { { r = 13, s = 1 } }, {}, {}, {} },
        found = { { s = 1, r = 12 }, { s = 2, r = 13 }, { s = 3, r = 13 }, { s = 4, r = 13 } }, passes = 0 }
    local A = H.open("canfield", { seed = 1, store = { ["canfield/settings.lua"] = { game = game, stats = { games = 5, wins = 2 } } } })
    A.press("Home")
    check((A.status or ""):find("win") ~= nil and A.setting("stats").wins == 3, "the last King home wins and counts: " .. tostring(A.status))
    A.press("Undo")
    check(A.setting("stats").wins == 2 and A.saved() and #A.saved().tab[1] == 1, "Undo puts the King back and takes the win back")
    A.press("Home")
    check(A.setting("stats").wins == 3, "winning again after Undo counts the deal once (wins " .. A.setting("stats").wins .. ")")
    A.press("Undo")
    local B = H.open("canfield", { seed = 2, store = A.store })
    B.press("Home")
    check(B.setting("stats").wins == 3, "undo, reopen and win again: still counted once (wins " .. B.setting("stats").wins .. ")")
end
do
    local bad = 0
    for _, draw in ipairs({ 3, 1 }) do
        for seed = 1, 25 do
            local store = { ["canfield/settings.lua"] = { draw = draw } }
            local A = H.open("canfield", { seed = 600 + seed, store = store })
            A.press("New deal")
            local prev = H.copy(A.saved())
            H.monkey(A, 1500, function(A, what)
                local s = A.saved()
                if not s then prev = nil return end
                local ok, why = count(s)
                if not check(ok, "seed " .. seed .. " " .. what .. ": cards " .. tostring(why)) then return false end
                for i = 1, 4 do
                    if #s.tab[i] == 0 and #s.reserve > 0 then check(false, "an empty tableau pile with cards left in the reserve") return false end
                end
                if prev and not what:find("press") then
                    for _, m in ipairs(H.moved(piles, prev, s)) do
                        local legal
                        local kind = m.to:sub(1, 1)
                        if m.to == "stock" then legal = m.from == "waste"
                        elseif m.to == "waste" then legal = m.from == "stock" and m.n <= draw
                        elseif kind == "f" then legal = m.n == 1
                        elseif kind == "t" then
                            if m.below then legal = red(m.below) ~= red(m.first) and m.first.r == (m.below.r - 2) % 13 + 1
                            else legal = m.from == "reserve" or #prev.reserve == 0 end
                        end
                        if not legal then bad = bad + 1 check(false, ("draw %d seed %d %s: illegal move of %d/%d to %s"):format(draw, seed, what, m.first.r, m.first.s, m.to)) end
                    end
                end
                prev = H.copy(s)
            end, { skip = { "Draw" } })
        end
    end
    check(bad == 0, "random play made no illegal move")
end
T.done()
