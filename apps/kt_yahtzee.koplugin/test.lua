-- Yahtzee rules: every category over all 7776 rolls (counted against the known numbers of
-- straights, full houses and Yahtzees), the Yahtzee bonus and the official Joker rule.
-- Run: luajit apps/kt_yahtzee.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_yahtzee.koplugin/app.lua",
    { "TURNS", "compute", "canScore", "yahtzeeBonus", "isYahtzee", "UPPER", "LOWER" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function d(s) local t = {} for i = 1, 5 do t[i] = tonumber(s:sub(i, i)) end return t end
local function cs(key, s, sc) return E.compute(key, d(s), sc) end

check(E.TURNS == 13, "13 turns")
-- hand-worked cases
local CASES = {
    { "ones", "11234", 2 }, { "sixes", "66616", 24 }, { "threes", "12456", 0 },
    { "three", "33345", 18 }, { "three", "33335", 17 }, { "three", "12345", 0 },
    { "four", "44442", 18 }, { "four", "44422", 0 }, { "four", "55555", 25 },
    { "full", "22333", 25 }, { "full", "23232", 25 }, { "full", "22233", 25 }, { "full", "22334", 0 },
    { "full", "55555", 0 }, -- five of a kind is no full house (unless the Joker rule applies)
    { "small", "12345", 30 }, { "small", "34561", 30 }, { "small", "13246", 30 }, { "small", "11234", 30 },
    { "small", "12356", 0 }, { "small", "23456", 30 }, { "small", "33456", 30 },
    { "large", "12345", 40 }, { "large", "65432", 40 }, { "large", "12346", 0 }, { "large", "11234", 0 },
    { "yahtzee", "44444", 50 }, { "yahtzee", "44443", 0 },
    { "chance", "12345", 15 }, { "chance", "66666", 30 },
}
for _, t in ipairs(CASES) do
    local got = cs(t[1], t[2])
    check(got == t[3], t[1] .. " with " .. t[2] .. " = " .. t[3] .. " (got " .. got .. ")")
end

-- all 6^5 = 7776 ordered rolls: published counts
local count = { yahtzee = 0, large = 0, small = 0, full = 0, four = 0, three = 0 }
for a = 1, 6 do for b = 1, 6 do for c = 1, 6 do for e = 1, 6 do for f = 1, 6 do
    local v = { a, b, c, e, f }
    for k in pairs(count) do if E.compute(k, v) > 0 then count[k] = count[k] + 1 end end
end end end end end
check(count.yahtzee == 6, "6 Yahtzee rolls of 7776")
check(count.large == 240, "240 large straights (2 x 5!) (got " .. count.large .. ")")
check(count.small == 1200, "1200 rolls hold a small straight (got " .. count.small .. ")")
check(count.full == 300, "300 full houses, Yahtzees excluded (got " .. count.full .. ")")
check(count.four == 156, "156 rolls with four or five of a kind (got " .. count.four .. ")")
check(count.three == 1656, "1656 rolls with three or more of a kind (got " .. count.three .. ")")

-- the Yahtzee bonus
check(E.yahtzeeBonus(d("33333"), { yahtzee = 50 }) == 100, "a second Yahtzee earns 100 when the box holds 50")
check(E.yahtzeeBonus(d("33333"), { yahtzee = 0 }) == 0, "no bonus when the Yahtzee box was scratched")
check(E.yahtzeeBonus(d("33333"), {}) == 0, "no bonus for the first Yahtzee")
check(E.yahtzeeBonus(d("33334"), { yahtzee = 50 }) == 0, "no bonus without a Yahtzee")

-- the Joker rule (forced): matching upper box first, then any lower box (full value), then any upper box
do
    local sc = { yahtzee = 50 }
    check(E.canScore("threes", d("33333"), sc) and not E.canScore("full", d("33333"), sc) and not E.canScore("ones", d("33333"), sc),
        "Joker: the open Threes box must take 33333")
    sc.threes = 9
    check(E.canScore("full", d("33333"), sc) and E.canScore("chance", d("33333"), sc) and not E.canScore("ones", d("33333"), sc),
        "Joker: Threes filled, so any open lower box (not an upper one)")
    check(cs("full", "33333", sc) == 25 and cs("small", "33333", sc) == 30 and cs("large", "33333", sc) == 40,
        "Joker: full house 25, small straight 30, large straight 40")
    check(cs("three", "33333", sc) == 15 and cs("four", "33333", sc) == 15 and cs("chance", "33333", sc) == 15,
        "Joker: 3/4 of a kind and chance score the dice total")
    for _, k in ipairs(E.LOWER) do sc[k] = sc[k] or 0 end
    check(E.canScore("ones", d("33333"), sc) and E.canScore("sixes", d("33333"), sc), "Joker: lower full, so any open upper box (for 0 or its count)")
    check(cs("ones", "33333", sc) == 0, "Joker in Ones scores 0")
    -- a scratched Yahtzee box still turns on the Joker rule (but no bonus)
    local z = { yahtzee = 0, fives = 15 }
    check(E.canScore("large", d("55555"), z) and cs("large", "55555", z) == 40, "Joker applies after a scratched Yahtzee too")
    -- the Joker rule is off while the Yahtzee box is open: free choice, normal values
    local o = {}
    check(E.canScore("full", d("22222"), o) and cs("full", "22222", o) == 0, "first Yahtzee may go anywhere at its normal value")
    check(not E.canScore("ones", d("11111"), { ones = 3 }), "a filled box takes nothing")
end

-- random games with the Joker rule: 13 boxes always fillable, totals in range (max 1575)
do
    math.randomseed(13)
    local okAll, best = true, 0
    local ALL = {}
    for _, k in ipairs(E.UPPER) do ALL[#ALL + 1] = k end
    for _, k in ipairs(E.LOWER) do ALL[#ALL + 1] = k end
    for _ = 1, 3000 do
        local sc, bonus = {}, 0
        for _ = 1, 13 do
            local v = {}
            if math.random(20) == 1 then local f = math.random(6) v = { f, f, f, f, f }
            else for i = 1, 5 do v[i] = math.random(6) end end
            local opts = {}
            for _, k in ipairs(ALL) do if E.canScore(k, v, sc) then opts[#opts + 1] = k end end
            if #opts == 0 then okAll = false break end
            local k = opts[math.random(#opts)]
            bonus = bonus + E.yahtzeeBonus(v, sc)
            sc[k] = E.compute(k, v, sc)
        end
        local t, up = bonus, 0
        for _, k in ipairs(E.UPPER) do up = up + (sc[k] or 0) end
        t = t + up + (up >= 63 and 35 or 0)
        for _, k in ipairs(E.LOWER) do t = t + (sc[k] or 0) end
        if t < 0 or t > 1575 then okAll = false end
        if t > best then best = t end
    end
    check(okAll, "3000 random games: a legal box every turn, totals within 0..1575 (best " .. best .. ")")
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
