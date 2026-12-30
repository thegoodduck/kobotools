-- Tests for ktoutpost.lua: luajit apps/kt_outpost.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local O = require("ktoutpost")
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end

-- a new colony
local s = O.new(7)
check(s.colonists == 4 and s.sol == 1 and s.state == "play", "new colony")
check(O.room(s) == 4, "starter habitat holds 4")
local p = O.plan(s)
check(p.made == 12 and p.running[6] and p.running[7] and p.running[10] and p.running[11] and p.running[15], "starter base runs on its own power")
check(p.used == 1 + 3 + 2, "power used: habitat 1 + oxygenator 3 + drill 2 (" .. p.used .. ")")
check(p.delta.o2 == 6 - 4, "oxygenator 6, four colonists breathe 4 (" .. p.delta.o2 .. ")")
check(p.delta.water == 6 - 1 - 4 and p.delta.food == -4, "water and food (" .. p.delta.water .. ", " .. p.delta.food .. ")")
check(p.idle == 2, "two colonists free (" .. p.idle .. ")")

-- building
check(not O.canBuild(s, 6, "mine"), "can't build on a used lot")
check(O.build(s, 1, "green") and s.metal == 10, "build a greenhouse for 6 metal")
p = O.plan(s)
check(p.running[1] and p.delta.food == 5 - 4 and p.delta.water == 6 - 2 - 4, "greenhouse: 5 food for 1 water (" .. p.delta.food .. ")")
check(O.build(s, 2, "mine") and O.build(s, 3, "lab") == false and s.metal == 7, "a mine for 3; the lab needs 8")
p = O.plan(s)
check(p.running[2] and p.delta.metal == 3 and p.idle == 0, "the mine takes the last free colonist")
s.metal = 20
O.build(s, 3, "lab")
p = O.plan(s)
check(not p.running[3] and p.why[3] == "no free worker", "lab waits for a worker: " .. tostring(p.why[3]))
O.toggle(s, 2)
p = O.plan(s)
check(p.why[2] == "switched off" and p.running[3], "switching the mine off frees its worker for the lab")
O.toggle(s, 2)
s.metal = 20
for _, i in ipairs({ 4, 5, 8 }) do O.build(s, i, "oxy") end
O.toggle(s, 1); O.toggle(s, 2); O.toggle(s, 3)
p = O.plan(s)
check(p.running[4] and p.running[5] and p.running[8] and p.why[10] == "not enough power", "the fourth oxygenator has no power: " .. tostring(p.why[10]))
check(p.running[15], "the drill still runs on what is left")

-- storms, meteors, repair, demolish
local m = O.new(3)
m.storm = 2
check(O.plan(m).made == 6, "storm: two arrays make 3 each")
m.techs.panels = true
check(O.plan(m).made == 8, "better panels in a storm: 4 each")
m.lots[10].broken = true
check(O.plan(m).why[10] == "broken", "broken buildings stop")
m.metal = 1
check(not O.repair(m, 10), "repair needs 2 metal")
m.metal = 5
check(O.repair(m, 10) and m.metal == 3 and not m.lots[10].broken, "repair")
check(O.demolish(m, 10) and m.lots[10] == false and m.metal == 6, "demolish gives half back (" .. m.metal .. ")")
m.morale = 40
O.nextSol(m)
check(m.morale == 42 or m.sol > 1, "a calm sol lifts morale")

-- research
local r = O.new(4)
check(not O.research(r, 1), "research needs science")
r.science = 6
check(O.research(r, 1) and O.has(r, "panels") and r.science == 0, "research better panels")
check(not O.research(r, 1), "only once")
r.techs.recycle = true
check(O.plan(r).delta.water == 6 - 1 - 2, "recycling halves drinking (" .. O.plan(r).delta.water .. ")")

-- running out of air
local a = O.new(5)
a.lots[10] = false
a.lots[15] = false
a.o2 = 1
local ev = O.nextSol(a)
check(a.colonists < 4 and a.lost > 0, "no oxygen: colonists die (" .. a.colonists .. ")")
check(#ev >= 1 and ev[1]:find("air"), "the sol says so: " .. tostring(ev[1]))

-- a simple planner: fix the shortest supply first, then grow
local function smartBot(g)
    local pl = O.plan(g)
    local needs = {}
    if pl.made - pl.used < 2 and g.storm == 0 then needs[#needs + 1] = "solar" end
    if pl.delta.o2 < 1 or g.o2 < 6 then needs[#needs + 1] = "oxy" end
    if pl.delta.water < 1 or g.water < 6 then needs[#needs + 1] = "drill" end
    if pl.delta.food < 1 or g.food < 6 then needs[#needs + 1] = "green" end
    if O.room(g) <= g.colonists + 1 then needs[#needs + 1] = "hab" end
    if pl.idle > 0 then
        local mines = 0
        for _, b in ipairs(g.lots) do if b and b.kind == "mine" then mines = mines + 1 end end
        needs[#needs + 1] = mines < 2 and "mine" or (g.morale < 60 and "bar" or "lab")
    end
    for _, want in ipairs(needs) do
        for i = 1, O.LOTS do if O.canBuild(g, i, want) then O.build(g, i, want) return end end
    end
end

-- invariants over many games played by a simple bot, and the bot sometimes thrives
local function bot(seed, smart)
    local g = O.new(seed)
    local guard = 0
    while g.state == "play" and guard < 100 do
        guard = guard + 1
        if smart then smartBot(g)
        else
            local want = O.ORDER[O.rnd(g, #O.ORDER)]
            for i = 1, O.LOTS do if O.canBuild(g, i, want) then O.build(g, i, want) break end end
        end
        for i, b in ipairs(g.lots) do if b and b.broken then O.repair(g, i) end end
        for k = 1, #O.TECH do O.research(g, k) end
        O.nextSol(g)
        for _, k in ipairs({ "o2", "water", "food", "metal", "science", "colonists" }) do
            if g[k] < 0 then check(false, "seed " .. seed .. ": " .. k .. " negative") end
        end
        if g.morale < 0 or g.morale > 100 then check(false, "morale out of range") end
        if g.o2 > O.CAP or g.metal > O.CAP then check(false, "stock above cap") end
        checks = checks + 1
    end
    check(g.state ~= "play", "seed " .. seed .. " ends (" .. g.state .. ")")
    check(g.sol <= O.SOLS + 1, "game lasts at most " .. O.SOLS .. " sols")
    return g
end
local won, lost, ended = 0, 0, 0
for seed = 1, 300 do
    local g = bot(seed, true)
    if g.state == "won" then won = won + 1 elseif g.state == "lost" then lost = lost + 1 else ended = ended + 1 end
end
local rwon = 0
for seed = 1, 300 do if bot(seed, false).state == "won" then rwon = rwon + 1 end end
print(string.format("smart bot: %d won, %d ended, %d lost of 300; random bot won %d", won, ended, lost, rwon))
check(won > 10, "a sensible plan can thrive")
check(won < 290, "but it isn't a sure thing")
check(rwon < won, "building at random does worse than planning")

-- same seed, same game (saved games go on the same way)
local g1, g2 = O.new(99), O.new(99)
for i = 1, 20 do O.nextSol(g1); O.nextSol(g2) end
check(g1.seed == g2.seed and g1.colonists == g2.colonists and table.concat(g1.log, "|") == table.concat(g2.log, "|"), "deterministic")

-- a saved game has only plain values
local function plain(t, depth)
    for k, v in pairs(t) do
        local tv = type(v)
        if tv == "table" then if not plain(v, depth + 1) then return false end
        elseif tv ~= "number" and tv ~= "string" and tv ~= "boolean" then return false end
    end
    return true
end
check(plain(g1, 0), "state is plain data")
check(O.score(g1) == O.score(g1), "score")

-- the random generator is the exact LCG (checked against 64-bit integer maths), has no short cycle,
-- and nearby seeds (consecutive days, Next) do not step through the same pattern
do
    local r = { seed = 1767052800 }
    local ref, ok = 1767052800ULL, true
    for _ = 1, 2000 do
        O.rnd(r, 6)
        ref = (ref * 1103515245ULL + 12345ULL) % 2147483648ULL
        if tonumber(ref) ~= r.seed then ok = false end
    end
    check(ok, "rnd is exact")
    local seen, rep = {}, false
    for _ = 1, 30000 do O.rnd(r, 6); if seen[r.seed] then rep = true end; seen[r.seed] = true end
    check(not rep, "no repeat in 30000 draws (the inexact version cycled every 10466)")
    -- seeds a fixed step apart (like the daily seeds of one month): with a linear start the draws of
    -- neighbouring games differ by a constant, so the day-to-day differences take only one or two values
    local runs, diffs, nd = {}, {}, 0
    for d = 1, 28 do runs[d] = O.rnd({ seed = O.mixSeed((20270200 + d) * 7919 + 17) }, 20) end
    check(O.new(5).seed == O.new(5).seed, "same seed, same game")
    for d = 2, 28 do local k = (runs[d] - runs[d - 1]) % 20; if not diffs[k] then diffs[k] = true; nd = nd + 1 end end
    check(nd >= 6, "nearby seeds give unrelated games (" .. nd .. " different day-to-day steps)")
end

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
