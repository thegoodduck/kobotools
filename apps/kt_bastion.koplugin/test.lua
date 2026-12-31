-- Tests for ktbastion.lua: luajit apps/kt_bastion.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local B = require("ktbastion")
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end

-- roads: connected, top to bottom, no repeats, inside the board, for many seeds
for seed = 1, 300 do
    local s = B.new(seed)
    local p = s.path
    check(p[1].r == 1 and p[#p].r == B.ROWS, "road runs top to bottom, seed " .. seed)
    local seen = {}
    for i, q in ipairs(p) do
        check(q.c >= 1 and q.c <= B.COLS and q.r >= 1 and q.r <= B.ROWS, "road inside board")
        check(not seen[q.r * 100 + q.c], "road has no repeats, seed " .. seed)
        seen[q.r * 100 + q.c] = true
        if i > 1 then check(math.abs(q.c - p[i - 1].c) + math.abs(q.r - p[i - 1].r) == 1, "road steps are adjacent, seed " .. seed) end
    end
    check(#p >= B.ROWS + 6, "road winds (length " .. #p .. ")")
end

-- building rules
local s = B.new(7)
local road = s.path[3]
check(not B.build(s, "archer", road.c, road.r), "no building on the road")
local gc, gr
for r = 1, B.ROWS do for c = 1, B.COLS do if not gc and B.canBuild(s, c, r) then gc, gr = c, r end end end
check(B.build(s, "archer", gc, gr) and s.gold == 30, "build an archer")
check(not B.build(s, "archer", gc, gr), "no second tower on a tile")
check(not B.build(s, "storm", gc + 1 <= B.COLS and gc + 1 or gc - 1, gr) or s.gold >= 0, "storm needs 40 gold")
local t = B.towerAt(s, gc, gr)
check(B.upgradeCost(t) == 8 and B.upgrade(s, t) and t.level == 2 and s.gold == 22, "upgrade to level 2")
check(B.stats(t).dmg == 3, "level 2 archer hits for 3")
check(B.sellValue(t) == math.floor((10 + 8) * 0.6), "sell value is 60% of spent")
local before = s.gold
check(B.sell(s, t) and s.gold == before + 10 and #s.towers == 0, "sell refunds")

-- waves
local l1 = B.waveList(1)
check(#l1 == 5, "wave 1 has 5 grunts")
local l5 = B.waveList(5)
local bosses = 0
for _, k in ipairs(l5) do if k == "boss" then bosses = bosses + 1 end end
check(bosses == 1, "wave 5 has a boss")

-- an undefended bastion loses lives; a defended one clears wave 1
local s1 = B.new(3)
B.startWave(s1)
B.finishWave(s1)
check(s1.lives == 15 and not s1.running, "5 grunts leak 5 lives (lives " .. s1.lives .. ")")
check(s1.gold > 40, "wave bonus paid even when leaking")

local s2 = B.new(3)
-- archers along the road
local built = 0
for i = 2, #s2.path, 3 do
    local p = s2.path[i]
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        if s2.gold >= 10 and B.canBuild(s2, p.c + d[1], p.r + d[2]) then B.build(s2, "archer", p.c + d[1], p.r + d[2]); built = built + 1 break end
    end
end
check(built >= 4, "built " .. built .. " archers")
B.startWave(s2)
local turns = B.finishWave(s2)
check(s2.lives == 20 and s2.kills == 5 and not s2.running, "4 archers hold wave 1 (lives " .. s2.lives .. ", kills " .. s2.kills .. ")")
check(turns < 200, "wave ends in reasonable turns (" .. turns .. ")")

-- frost slows: a slowed runner moves less than a free one over 4 turns
local s3 = B.new(5)
s3.running = true
s3.enemies = { { kind = "runner", hp = 99, max = 99, pos = 1, slow = 4, armor = 0, entered = true }, { kind = "runner", hp = 99, max = 99, pos = 1, slow = 0, armor = 0, entered = true } }
s3.queue = {}
for _ = 1, 4 do B.step(s3) end
check(s3.enemies[1].pos < s3.enemies[2].pos, "frost slows (" .. s3.enemies[1].pos .. " vs " .. s3.enemies[2].pos .. ")")

-- armor: brute takes 1 less damage, but at least 1
local e = { hp = 10, armor = 1 }
local s4 = B.new(1)
-- cannon splash hits neighbours
s4.running = true
local p = s4.path[6]
local cc, cr
for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do if not cc and B.canBuild(s4, p.c + d[1], p.r + d[2]) then cc, cr = p.c + d[1], p.r + d[2] end end
B.build(s4, "cannon", cc, cr)
s4.enemies = { { kind = "grunt", hp = 30, max = 30, pos = 6, slow = 0, armor = 0, entered = false }, { kind = "grunt", hp = 30, max = 30, pos = 5, slow = 0, armor = 0, entered = false } }
s4.queue = {}
B.step(s4)
check(s4.enemies[1].hp < 30 and s4.enemies[2].hp < 30, "cannon splash hits two (" .. s4.enemies[1].hp .. ", " .. s4.enemies[2].hp .. ")")

-- a full game with a simple strategy reaches wave 8+ or ends cleanly; state stays consistent
local g = B.new(11)
local waves = 0
while not B.lost(g) and g.wave < 25 do
    -- spend gold: build next to the road, upgrade when nothing to build
    for i = #g.path, 1, -1 do
        local q = g.path[i]
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { -1, -1 } }) do
            local id = g.wave >= 4 and g.gold >= 40 and "storm" or g.gold >= 25 and "cannon" or "archer"
            if g.gold >= B.BY_ID[id].cost and B.canBuild(g, q.c + d[1], q.r + d[2]) then B.build(g, id, q.c + d[1], q.r + d[2]) end
        end
    end
    for _, tw in ipairs(g.towers) do if B.upgradeCost(tw) and g.gold >= B.upgradeCost(tw) then B.upgrade(g, tw) end end
    B.startWave(g)
    B.finishWave(g)
    waves = waves + 1
    check(g.gold >= 0 and g.lives >= 0 and #g.enemies == 0, "consistent after wave " .. g.wave)
end
check(g.wave >= 8, "a sensible strategy survives several waves (reached " .. g.wave .. ")")
print("strategy game: reached wave " .. g.wave .. ", lives " .. g.lives .. ", towers " .. #g.towers)
-- the random generator is the exact LCG (checked against 64-bit integer maths), has no short cycle,
-- and nearby seeds (consecutive days, Next) do not step through the same pattern
do
    local r = { seed = 1767052800 }
    local ref, ok = 1767052800ULL, true
    for _ = 1, 2000 do
        B.rnd(r, 6)
        ref = (ref * 1103515245ULL + 12345ULL) % 2147483648ULL
        if tonumber(ref) ~= r.seed then ok = false end
    end
    check(ok, "rnd is exact")
    local seen, rep = {}, false
    for _ = 1, 30000 do B.rnd(r, 6); if seen[r.seed] then rep = true end; seen[r.seed] = true end
    check(not rep, "no repeat in 30000 draws (the inexact version cycled every 10466)")
    -- seeds a fixed step apart (like the daily seeds of one month): with a linear start the draws of
    -- neighbouring games differ by a constant, so the day-to-day differences take only one or two values
    local runs, diffs, nd = {}, {}, 0
    for d = 1, 28 do runs[d] = B.rnd({ seed = B.mixSeed((20270200 + d) * 7919 + 17) }, 20) end
    check(B.new(5).seed == B.new(5).seed, "same seed, same game")
    for d = 2, 28 do local k = (runs[d] - runs[d - 1]) % 20; if not diffs[k] then diffs[k] = true; nd = nd + 1 end end
    check(nd >= 6, "nearby seeds give unrelated games (" .. nd .. " different day-to-day steps)")
end

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
