-- Tests for ktvanguard.lua: luajit apps/kt_vanguard.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local V = require("ktvanguard")
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end

local function clearMap(s) s.map = string.rep(".", V.W * V.H) end
local function find(s, kind) for _, u in ipairs(s.units) do if u.kind == kind and u.hp > 0 then return u end end end

local s = V.new(3)
check(s.battle == 1 and s.state == "battle" and V.alive(s, "p") == 4 and V.alive(s, "e") == 3, "battle 1: 4 heroes, 3 foes")
check(#s.map == V.W * V.H, "map size")
for y = V.H - 0, V.H do for x = 1, V.W do check(V.terrain(s, x, y) == ".", "bottom row is clear") end end

-- movement
clearMap(s)
local k = find(s, "knight")
local r = V.reach(s, k)
local n = 0
for _ in pairs(r) do n = n + 1 end
check(r[V.idx(k.x, k.y - 3)] and not r[V.idx(k.x, k.y - 4)], "knight moves 3")
check(not r[V.idx(k.x + 1, k.y)], "can't stop on an ally")
check(r[V.idx(k.x + 2, k.y - 1)] ~= nil, "can pass through allies")
s.map = s.map:sub(1, V.idx(k.x, k.y - 1) - 1) .. "F" .. s.map:sub(V.idx(k.x, k.y - 1) + 1)
r = V.reach(s, k)
check(r[V.idx(k.x, k.y - 1)] == 2 and not r[V.idx(k.x, k.y - 3)] or r[V.idx(k.x, k.y - 3)] == 3, "forest costs 2")
clearMap(s)
check(V.move(s, k, k.x, k.y - 2) and k.moved, "move")
check(not V.move(s, k, k.x, k.y - 1), "only one move a turn")

-- attacks, ranges, forest defence
local t = V.new(5); clearMap(t)
for _, u in ipairs(t.units) do if u.side == "e" then u.hp = 0 end end
local g = { id = 999, kind = "goblin", side = "e", x = 4, y = 7, hp = 10, maxhp = 10, atk = 6, def = 1, xp = 0, lvl = 1 }
table.insert(t.units, g)
local kn, ar, mg, cl = find(t, "knight"), find(t, "archer"), find(t, "mage"), find(t, "cleric")
kn.x, kn.y = 4, 8
check(V.damage(t, kn, g) == 6, "knight 7 - goblin def 1 = 6")
t.map = t.map:sub(1, V.idx(4, 7) - 1) .. "F" .. t.map:sub(V.idx(4, 7) + 1)
check(V.damage(t, kn, g) == 5, "forest gives +1 defence")
clearMap(t)
ar.x, ar.y = 4, 9
check(not V.inRange(ar, 4, 8, g), "archer can't shoot adjacent")
check(V.inRange(ar, ar.x, ar.y, g), "archer shoots 2 away")
check(V.act(t, ar, g) and g.hp == 5 and ar.acted, "archer hits for 5")
check(not V.act(t, ar, g), "one action a turn")
-- splash
local g2 = { id = 1000, kind = "goblin", side = "e", x = 5, y = 7, hp = 10, maxhp = 10, atk = 6, def = 1, xp = 0, lvl = 1 }
table.insert(t.units, g2)
mg.x, mg.y = 4, 9
check(V.act(t, mg, g) and g.hp == 0 and g2.hp == 8, "mage splash: half to neighbours (" .. g2.hp .. ")")
check(mg.xp == 1, "kill gives xp")
-- heal
kn.hp = 10
cl.x, cl.y = 5, 8
local _, allies = V.targets(t, cl, cl.x, cl.y)
check(#allies == 1 and allies[1] == kn, "cleric sees the injured knight")
check(V.act(t, cl, kn) and kn.hp == 17, "heal 7")
check(not V.act(t, cl, kn), "cleric acted")

-- level up
local l = V.new(9); local lk = find(l, "knight")
lk.xp = 1
local foe = { id = 2000, kind = "wolf", side = "e", x = 1, y = 1, hp = 1, maxhp = 9, atk = 5, def = 0, xp = 0, lvl = 1 }
table.insert(l.units, foe); clearMap(l)
lk.x, lk.y = 1, 2
local maxhp, atk = lk.maxhp, lk.atk
V.act(l, lk, foe)
check(lk.lvl == 2 and lk.maxhp == maxhp + 3 and lk.atk == atk + 1, "level up after 2 kills")

-- walking cost goes around rock
local w = V.new(2); clearMap(w)
w.map = w.map:sub(1, V.idx(3, 5) - 1) .. "R" .. w.map:sub(V.idx(3, 5) + 1)
local cm = V.costTo(w, 4, 5)
check(cm[V.idx(2, 5)] == 4 and cm[V.idx(3, 5)] == nil, "around a rock: 4 steps (" .. tostring(cm[V.idx(2, 5)]) .. ")")

-- enemies act on their turn
local e = V.new(11); clearMap(e)
local hp0 = 0
for _, u in ipairs(e.units) do if u.side == "p" then hp0 = hp0 + u.hp end end
for _ = 1, 4 do V.endTurn(e) end
local hp1 = 0
for _, u in ipairs(e.units) do if u.side == "p" then hp1 = hp1 + u.hp end end
check(hp1 < hp0 and e.turn == 5, "foes advance and attack (" .. hp0 .. " -> " .. hp1 .. ")")

-- a simple player: each hero attacks the weakest foe it can reach, cleric heals, else advance
local function heroTurn(g)
    for _, u in ipairs(g.units) do
        if u.side == "p" and u.hp > 0 and g.state == "battle" then
            local kk = V.KINDS[u.kind]
            local r2 = V.reach(g, u)
            local best, bs
            for i in pairs(r2) do
                local x, y = (i - 1) % V.W + 1, math.floor((i - 1) / V.W) + 1
                local foes, allies = V.targets(g, u, x, y)
                for _, b in ipairs(allies) do
                    local sc = 50 + (b.maxhp - b.hp)
                    if b.maxhp - b.hp >= 5 and (not bs or sc > bs) then best, bs = { x, y, b }, sc end
                end
                for _, b in ipairs(foes) do
                    local dm = math.max(1, u.atk - b.def - V.TER[V.terrain(g, b.x, b.y)].def)
                    local sc = dm + (dm >= b.hp and 30 or 0) - b.hp * 0.1 + V.TER[V.terrain(g, x, y)].def
                    if not bs or sc > bs then best, bs = { x, y, b }, sc end
                end
            end
            if best then
                V.move(g, u, best[1], best[2])
                if not V.act(g, u, best[3]) then check(false, "planned action failed: " .. u.kind) end
            else
                -- advance toward the nearest foe by walking cost, ranged heroes a few squares behind
                local p = V.approach(g, u, r2, u.kind ~= "knight" and (kk.rmax + 2) or nil)
                local bx, by = p and p.x or u.x, p and p.y or u.y
                V.move(g, u, bx, by)
                V.wait(g, u)
            end
        end
    end
end

local function play(seed)
    local g = V.new(seed)
    local guard = 0
    while (g.state == "battle" or g.state == "won") and guard < 400 do
        guard = guard + 1
        if g.state == "won" then V.nextBattle(g) else
            heroTurn(g)
            V.endTurn(g)
        end
        for _, u in ipairs(g.units) do
            if u.hp < 0 or u.hp > u.maxhp then check(false, "hp out of range") end
            if u.hp > 0 and not V.terrain(g, u.x, u.y) then check(false, "unit off the map") end
            if u.hp > 0 then
                local t2 = V.terrain(g, u.x, u.y)
                if t2 == "W" or t2 == "R" then check(false, "unit on water or rock") end
                for _, o in ipairs(g.units) do if o ~= u and o.hp > 0 and o.x == u.x and o.y == u.y then check(false, "two units on one square") end end
            end
        end
        checks = checks + 1
    end
    check(guard < 400, "seed " .. seed .. " finishes")
    return g
end

local wins, reached = 0, 0
for seed = 1, 200 do
    local g = play(seed)
    if g.state == "victory" then wins = wins + 1 end
    reached = reached + g.battle
end
print(string.format("bot: %d campaign wins of 200, average battle reached %.1f", wins, reached / 200))
check(reached / 200 > 4, "a plain plan gets past the first battles")
check(wins > 5, "the whole campaign can be won")
check(wins < 180, "the campaign isn't a walkover")

-- determinism and plain data
local a, b = V.new(77), V.new(77)
check(a.map == b.map and #a.units == #b.units, "same seed, same battle")
for _ = 1, 5 do V.endTurn(a); V.endTurn(b) end
check(table.concat(a.log, "|") == table.concat(b.log, "|"), "same turns")
local function plain(t)
    for _, v in pairs(t) do
        local tv = type(v)
        if tv == "table" then if not plain(v) then return false end
        elseif tv ~= "number" and tv ~= "string" and tv ~= "boolean" then return false end
    end
    return true
end
check(plain(a), "state is plain data")

-- the random generator is the exact LCG (checked against 64-bit integer maths), has no short cycle,
-- and nearby seeds (consecutive days, Next) do not step through the same pattern
do
    local r = { seed = 1767052800 }
    local ref, ok = 1767052800ULL, true
    for _ = 1, 2000 do
        V.rnd(r, 6)
        ref = (ref * 1103515245ULL + 12345ULL) % 2147483648ULL
        if tonumber(ref) ~= r.seed then ok = false end
    end
    check(ok, "rnd is exact")
    local seen, rep = {}, false
    for _ = 1, 30000 do V.rnd(r, 6); if seen[r.seed] then rep = true end; seen[r.seed] = true end
    check(not rep, "no repeat in 30000 draws (the inexact version cycled every 10466)")
    -- seeds a fixed step apart (like the daily seeds of one month): with a linear start the draws of
    -- neighbouring games differ by a constant, so the day-to-day differences take only one or two values
    local runs, diffs, nd = {}, {}, 0
    for d = 1, 28 do runs[d] = V.rnd({ seed = V.mixSeed((20270200 + d) * 7919 + 17) }, 20) end
    check(V.new(5).seed == V.new(5).seed, "same seed, same game")
    for d = 2, 28 do local k = (runs[d] - runs[d - 1]) % 20; if not diffs[k] then diffs[k] = true; nd = nd + 1 end end
    check(nd >= 6, "nearby seeds give unrelated games (" .. nd .. " different day-to-day steps)")
end

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
