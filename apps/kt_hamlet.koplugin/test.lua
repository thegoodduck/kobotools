-- Tests for kthamlet.lua: luajit apps/kt_hamlet.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local H = require("kthamlet")
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end
local function put(s, x, y, k) s.grid[(y - 1) * H.N + x] = k end
local function blank() local s = H.new(1); return s end

local s = H.new(5)
check(s.turn == 1 and #s.offer == 2 and s.state == "play", "new village")
check(H.score(s) == 0, "empty village scores 0")

-- house
local h = blank()
put(h, 3, 3, "house"); put(h, 3, 2, "park"); put(h, 2, 3, "well")
check(H.points(h, 3, 3) == 2, "house: park + well")
put(h, 4, 3, "mill")
check(H.points(h, 3, 3) == 0, "house: a mill next door costs 2")
put(h, 5, 4, "shop") -- distance 3: too far
check(H.points(h, 3, 3) == 0, "shop 3 away doesn't count")
put(h, 3, 5, "shop") -- distance 2
check(H.points(h, 3, 3) == 1, "shop 2 away: +1")

-- parks
local p = blank()
put(p, 1, 1, "park"); put(p, 2, 1, "park")
check(H.points(p, 1, 1) == 1 and H.score(p) == 2, "two parks: 1 each")
put(p, 2, 2, "park")
check(H.points(p, 1, 1) == 2 and H.score(p) == 6, "group of three: 2 each")

-- shops
local sh = blank()
put(sh, 3, 3, "shop"); put(sh, 3, 2, "house"); put(sh, 3, 4, "house"); put(sh, 2, 3, "house"); put(sh, 4, 3, "house")
check(H.points(sh, 3, 3) == 4, "shop with 4 houses")
put(sh, 5, 5, "shop")
check(H.points(sh, 3, 3) == 4, "a shop 2 away is fine")
local sh2 = blank()
put(sh2, 1, 1, "shop"); put(sh2, 2, 1, "shop"); put(sh2, 1, 2, "house")
check(H.points(sh2, 1, 1) == 0, "shops side by side score 0")

-- mills
local m = blank()
put(m, 1, 3, "mill"); put(m, 2, 3, "mill")
check(H.points(m, 1, 3) == 3 and H.points(m, 2, 3) == 1, "mill: edge +2, neighbour +1")

-- wells
local w = blank()
put(w, 1, 1, "well")
check(H.points(w, 1, 1) == 2, "lone well")
put(w, 3, 1, "well")
check(H.points(w, 1, 1) == 0 and H.points(w, 3, 1) == 0, "wells 2 apart: 0")
put(w, 6, 6, "well")
check(H.points(w, 6, 6) == 2, "far well")

-- tower
local t = blank()
put(t, 3, 3, "tower"); put(t, 1, 3, "house"); put(t, 6, 3, "park"); put(t, 3, 1, "shop"); put(t, 3, 6, "house")
check(H.points(t, 3, 3) == 4, "tower counts kinds: tower, house, park, shop (" .. H.points(t, 3, 3) .. ")")

-- placing and the offer
local g = H.new(9)
local o1, o2 = g.offer[1], g.offer[2]
check(H.place(g, 1, 1, 1) and g.grid[1] == o1 and g.turn == 2, "place offered tile 1")
check(g.offer[1] == o2 and #g.offer == 2, "the other tile stays on offer")
check(not H.place(g, 1, 1, 1), "can't place on a used square")
check(not H.place(g, 3, 2, 2) and not H.place(g, 1, 0, 2) and not H.place(g, 1, 7, 2), "bad tile or square refused")
local before = H.score(g)
local gain = H.gain(g, 1, 2, 1)
H.place(g, 1, 2, 1)
check(H.score(g) - before == gain, "gain predicts the score change")

-- full games: always 36 placements; a greedy player beats a random one
local function play(seed, greedy)
    local v = H.new(seed)
    local guard = 0
    while v.state == "play" and guard < 100 do
        guard = guard + 1
        local bk, bx, by, bg
        for k = 1, 2 do for y = 1, H.N do for x = 1, H.N do
            local gn = H.gain(v, k, x, y)
            if gn and (not bg or gn > bg) then bk, bx, by, bg = k, x, y, gn end
        end end end
        if not greedy then
            repeat bx, by = math.random(H.N), math.random(H.N) until not v.grid[(by - 1) * H.N + bx]
            bk = math.random(2)
        end
        if not H.place(v, bk, bx, by) then check(false, "placement failed") break end
    end
    local filled = 0
    for i = 1, H.TURNS do if v.grid[i] then filled = filled + 1 end end
    check(v.state == "done" and filled == H.TURNS and guard == H.TURNS, "36 placements fill the village")
    return H.score(v)
end
math.randomseed(1)
local gs, rs = 0, 0
for seed = 1, 60 do gs = gs + play(seed, true); rs = rs + play(seed, false) end
print(string.format("greedy average %.1f, random average %.1f", gs / 60, rs / 60))
check(gs > rs * 1.3, "planning beats random placement")

-- the end-of-game breakdown adds up to the score
for seed = 1, 20 do
    local v = H.new(seed)
    while v.state == "play" do
        for i = 1, H.TURNS do if not v.grid[i] then H.place(v, 1, (i - 1) % H.N + 1, math.floor((i - 1) / H.N) + 1) break end end
    end
    local sum, n = 0, 0
    for _, e in ipairs(H.breakdown(v)) do sum = sum + e.points; n = n + e.n end
    check(sum == H.score(v) and n == H.TURNS, "breakdown adds up (seed " .. seed .. ")")
end

-- daily: same date, same village
local d1, d2 = H.daily("2026-12-29"), H.daily("2026-12-29")
check(d1.offer[1] == d2.offer[1] and d1.offer[2] == d2.offer[2] and d1.seed == d2.seed and d1.daily == "2026-12-29", "daily village")
check(H.daily("2026-12-30").seed ~= d1.seed, "another day, another village")

-- the random generator is the exact LCG (checked against 64-bit integer maths), has no short cycle,
-- and nearby seeds (consecutive days, Next) do not step through the same pattern
do
    local r = { seed = 1767052800 }
    local ref, ok = 1767052800ULL, true
    for _ = 1, 2000 do
        H.rnd(r, 6)
        ref = (ref * 1103515245ULL + 12345ULL) % 2147483648ULL
        if tonumber(ref) ~= r.seed then ok = false end
    end
    check(ok, "rnd is exact")
    local seen, rep = {}, false
    for _ = 1, 30000 do H.rnd(r, 6); if seen[r.seed] then rep = true end; seen[r.seed] = true end
    check(not rep, "no repeat in 30000 draws (the inexact version cycled every 10466)")
    -- seeds a fixed step apart (like the daily seeds of one month): with a linear start the draws of
    -- neighbouring games differ by a constant, so the day-to-day differences take only one or two values
    local runs, diffs, nd = {}, {}, 0
    for d = 1, 28 do runs[d] = H.rnd({ seed = H.mixSeed((20270200 + d) * 7919 + 17) }, 20) end
    check(H.new(5).seed == H.new(5).seed, "same seed, same game")
    for d = 2, 28 do local k = (runs[d] - runs[d - 1]) % 20; if not diffs[k] then diffs[k] = true; nd = nd + 1 end end
    check(nd >= 6, "nearby seeds give unrelated games (" .. nd .. " different day-to-day steps)")
end

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
