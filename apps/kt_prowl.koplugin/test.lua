-- Tests for ktprowl.lua: luajit apps/kt_prowl.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local P = require("ktprowl")
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end
local I = P.idx

-- a hand-made heist: rows top to bottom, 7 wide, 9 tall
local function made(rows, guards, gems, start, range)
    local lv = { cells = table.concat(rows), guards = guards, gems = gems, start = start, range = range or 3, period = 1 }
    for k = 1, P.N do if lv.cells:sub(k, k) == "E" then lv.exit = k end end
    local function gcd(a, b) while b ~= 0 do a, b = b, a % b end return a end
    for _, g in ipairs(guards) do local p = P.period(g); lv.period = lv.period / gcd(lv.period, p) * p end
    local sol = P.solve(lv)
    lv.par = sol and #sol or -1
    return lv
end
local OPEN = { "...E...", ".......", ".......", ".......", ".......", ".......", ".......", ".......", "......." }

-- geometry
check(P.step(I(1, 1), 1) == nil and P.step(I(1, 1), 4) == nil and P.step(I(1, 1), 2) == I(2, 1) and P.step(I(1, 1), 3) == I(1, 2), "steps and edges")
check(P.dirTo(I(3, 3), I(3, 2)) == 1 and P.dirTo(I(3, 3), I(4, 3)) == 2 and P.dirTo(I(3, 3), I(3, 3)) == 0 and P.dirTo(I(3, 3), I(5, 3)) == nil, "dirTo")
check(P.step(I(7, 2), 2) == nil and P.step(I(1, 3), 4) == nil, "no wrapping round the sides")

check(not P.walkable({ cells = string.rep(".", P.N) }, 0) and not P.walkable({ cells = string.rep(".", P.N) }, P.N + 1)
    and not P.walkable({ cells = string.rep(".", P.N) }, 2.5) and P.walkable({ cells = string.rep(".", P.N) }, P.N), "walkable checks its square")

-- patrol: there and back, facing its next step
local pg = { kind = "patrol", path = { I(2, 5), I(3, 5), I(4, 5), I(5, 5) } }
check(P.period(pg) == 6, "patrol period 2L-2")
local seq, face = {}, {}
for t = 0, 7 do local p, f = P.guardAt(pg, t); seq[#seq + 1] = p; face[#face + 1] = f end
check(seq[1] == I(2, 5) and seq[4] == I(5, 5) and seq[5] == I(4, 5) and seq[6] == I(3, 5) and seq[7] == I(2, 5) and seq[8] == I(3, 5), "patrol walks to the end and back")
check(face[1] == 2 and face[3] == 2 and face[4] == 4 and face[6] == 4 and face[7] == 2, "patrol faces where it goes next")
-- loop
local lg = { kind = "loop", path = { I(2, 2), I(3, 2), I(3, 3), I(2, 3) } }
check(P.period(lg) == 4, "loop period")
local p4, f4 = P.guardAt(lg, 4)
local p3, f3 = P.guardAt(lg, 3)
check(p4 == I(2, 2) and p3 == I(2, 3) and f3 == 1, "loop wraps round")
-- sentry
local sg = { kind = "sentry", pos = I(4, 4), dirs = { 1, 2, 3, 4 } }
local _, s0 = P.guardAt(sg, 0)
local _, s5 = P.guardAt(sg, 5)
check(P.period(sg) == 4 and s0 == 1 and s5 == 2, "sentry turns")

-- light: range, walls stop it
local rows = { "...E...", ".......", ".......", ".......", ".#.....", ".......", ".......", ".......", "......." }
local lv = made(rows, { { kind = "sentry", pos = I(4, 5), dirs = { 4, 2 } } }, {}, I(1, 9), 3)
local L0 = P.lit(lv, 0)
check(L0.lit[I(4, 5)] and L0.lit[I(3, 5)] and not L0.lit[I(2, 5)] and not L0.lit[I(1, 5)], "a wall stops the light")
local L1 = P.lit(lv, 1)
check(L1.lit[I(5, 5)] and L1.lit[I(7, 5)] and not L1.lit[I(3, 5)], "light reaches 3 squares the other way")
local lv2 = made(OPEN, { { kind = "sentry", pos = I(1, 5), dirs = { 2 } } }, {}, I(1, 9), 3)
check(P.lit(lv2, 0).lit[I(4, 5)] and not P.lit(lv2, 0).lit[I(5, 5)], "range 3 means 3 squares")
lv2.range, lv2.litc = 2, nil
check(P.lit(lv2, 0).lit[I(3, 5)] and not P.lit(lv2, 0).lit[I(4, 5)], "range 2")

-- danger: lit now, lit next, bump, swap, hedge
local d1 = made(OPEN, { { kind = "sentry", pos = I(4, 4), dirs = { 3, 2 } } }, {}, I(4, 9), 3)
check(P.danger(d1, I(4, 6), 0) == "stepped into a lantern's light", "lit now")
check(P.danger(d1, I(6, 4), 0) == "a guard turned the lantern on you", "lit after the guards step")
check(P.danger(d1, I(4, 4), 0) == "walked into a guard", "walking into a guard")
check(P.danger(d1, I(3, 5), 0) == nil, "a dark square is safe")
local d2 = made(OPEN, { { kind = "patrol", path = { I(2, 2), I(3, 2), I(4, 2) } } }, {}, I(4, 9), 1)
check(P.danger(d2, I(3, 2), 0) ~= nil, "swapping squares with a guard is caught")
check(P.danger(d2, I(3, 3), 0) == nil, "beside a patrol is fine with range 1 facing away")
local hrows = { "...E...", ".......", ".......", ".......", ".......", "...h...", ".......", ".......", "......." }
local d3 = made(hrows, { { kind = "sentry", pos = I(4, 4), dirs = { 3 } } }, {}, I(4, 9), 3)
check(P.danger(d3, I(4, 6), 0) == nil, "a hedge hides you from the light")
local d4 = made(hrows, { { kind = "patrol", path = { I(4, 5), I(4, 6), I(4, 7) } } }, {}, I(1, 9), 1)
check(P.danger(d4, I(4, 6), 0) == "a guard walked into you", "a guard still bumps into you in a hedge")

-- moves: walls, gems, the door stays shut until every gem is taken
local mrows = { "E......", ".#.....", ".......", ".......", ".......", ".......", ".......", ".......", "......." }
local m = made(mrows, {}, { I(1, 3) }, I(1, 4))
local s = P.newGame(m)
check(P.move(m, s, 2) and s.pos == I(2, 4) and s.moves == 1 and s.t == 1, "a step")
local s2 = P.newGame(m)
check(not P.move(m, s2, 4) and s2.moves == 0, "can't walk off the board")
local s3 = P.newGame(m)
s3.pos = I(2, 3)
check(not P.move(m, s3, 1) and s3.pos == I(2, 3), "can't walk into a wall")
local s4 = P.newGame(m)
P.move(m, s4, 1)
check(s4.pos == I(1, 3) and P.gemsLeft(m, s4) == 0, "picked up the gem")
P.move(m, s4, 0)
check(s4.moves == 2 and s4.pos == I(1, 3) and s4.state == "play", "waiting takes a turn")
P.move(m, s4, 1); P.move(m, s4, 1)
check(s4.state == "won" and s4.moves == 4, "door with every gem wins")
local s5 = P.newGame(m)
s5.pos = I(1, 2)
P.move(m, s5, 1)
check(s5.state == "play" and s5.pos == m.exit, "the door is shut without the gems")
check(not P.move(m, s4, 3), "no moves after winning")
check(m.par == 3, "solver: shortest way is 3 moves (" .. m.par .. ")")

-- caught by moving
local c = made(OPEN, { { kind = "sentry", pos = I(4, 4), dirs = { 3 } } }, {}, I(4, 8), 3)
local cs = P.newGame(c)
P.move(c, cs, 0)
check(cs.state == "play", "waiting out of the light is fine")
P.move(c, cs, 1)
check(cs.state == "caught" and cs.by == 1 and cs.why and not P.move(c, cs, 0), "stepping into the light: caught")

-- stars
local st = { par = 20 }
check(P.stars(st, 20) == 3 and P.stars(st, 19) == 3 and P.stars(st, 25) == 2 and P.stars(st, 26) == 1 and P.stars(st, 20, 1) == 1, "stars")
check(P.stars({ par = 8 }, 11) == 2 and P.stars({ par = 8 }, 12) == 1, "stars: at least 3 moves of slack")

-- the solver's answer replays through the real rules, for the campaign, dailies and many seeds
local function replay(lv)
    local g = P.newGame(lv)
    for _, d in ipairs(lv.solution) do if not P.move(lv, g, d) then return false end end
    return g.state == "won" and g.moves == lv.par
end
local pars, guards = {}, {}
for n = 1, P.HEISTS do
    local h = P.heist(n)
    local dif = P.difficulty(n)
    check(replay(h), "heist " .. n .. " replays its solution")
    check(#h.guards == dif.guards and #h.gems == dif.gems and h.range == dif.range, "heist " .. n .. " has its guards and gems")
    check(h.detour >= dif.detour, "heist " .. n .. ": guards force a detour")
    check(not P.lit(h, 0).lit[h.start], "heist " .. n .. " starts in the dark")
    check(h.cells:sub(h.exit, h.exit) == "E" and h.exit <= P.W and h.start > P.N - P.W, "heist " .. n .. ": door on top, start at the bottom")
    check(select(2, h.cells:gsub("E", "")) == 1 and h.cells:sub(h.start, h.start) ~= "#", "heist " .. n .. ": one door, start on open ground")
    pars[#pars + 1] = h.par
    local h2 = P.heist(n)
    check(h2.cells == h.cells and h2.par == h.par and h2.start == h.start, "heist " .. n .. " is the same every time")
end
print("campaign pars: " .. table.concat(pars, " "))
local seen = {}
for k = 0, 59 do
    local ymd = os.date("!%Y-%m-%d", 1798675200 + k * 86400)
    local dl = P.daily(ymd)
    check(dl.daily == ymd and replay(dl), "daily " .. ymd)
    seen[dl.cells] = true
end
local nd = 0
for _ in pairs(seen) do nd = nd + 1 end
check(nd >= 58, "dailies differ from day to day (" .. nd .. " of 60)")
check(P.daily("2026-12-29").cells == P.daily("2026-12-29").cells, "same date, same heist")

-- bots over thousands of generated heists: no errors, sane win rates
local function randomBot(lv, r)
    local g = P.newGame(lv)
    for _ = 1, 200 do
        if g.state ~= "play" then break end
        r.v = r.v * 48271 % 2147483647
        P.move(lv, g, math.floor(r.v / 65536) % 5)
    end
    return g
end
-- careful bot: P.greedy, but when no safe step gets closer it picks any safe step at random
local function carefulBot(lv, r)
    return P.greedy(lv, 150, function(n) r.v = r.v * 48271 % 2147483647; return math.floor(r.v / 65536) % n + 1 end)
end
local GAMES = 2000
local rw, rc, cw, cc, sw, total, gw = 0, 0, 0, 0, 0, 0, 0
local byband = { 0, 0, 0 }
local r = { v = 99 }
local t0 = os.clock()
for k = 1, GAMES do
    local n = (k - 1) % P.HEISTS + 1
    local lv = P.generate(k * 2654435 + 17, n)
    total = total + lv.par
    if replay(lv) then sw = sw + 1 end
    check(select(2, lv.cells:gsub("E", "")) == 1 and lv.cells:sub(lv.exit, lv.exit) == "E", "one door (seed " .. k .. ")")
    for _, gi in ipairs(lv.gems) do check(P.walkable(lv, gi) and gi ~= lv.start and gi ~= lv.exit, "gems on open ground") end
    local a = randomBot(lv, r)
    if a.state == "won" then rw = rw + 1 elseif a.state == "caught" then rc = rc + 1 end
    local b = carefulBot(lv, r)
    if b.state == "won" then cw = cw + 1; byband[n <= 8 and 1 or (n <= 16 and 2 or 3)] = byband[n <= 8 and 1 or (n <= 16 and 2 or 3)] + 1
    elseif b.state == "caught" then cc = cc + 1 end
    local gd = P.greedy(lv)
    if gd.state == "won" then gw = gw + 1 end
    if n <= 2 then check(gd.state == "won", "the first heists need no planning (seed " .. k .. ")") end
    if n >= 9 then check(gd.state ~= "won", "later heists need planning (seed " .. k .. ")") end
    check(a.moves <= 200 and b.moves <= 150 and a.t == a.moves and b.t == b.moves, "time keeps step with moves")
end
print(string.format("%d heists (x3 bots) in %.1fs, average par %.1f. Solver won %d; random bot won %d (caught %d); greedy bot won %d; careful bot won %d (caught %d)",
    GAMES, os.clock() - t0, total / GAMES, sw, rw, rc, gw, cw, cc))
print(string.format("careful bot win rate by heist: 1-8 %d%%, 9-16 %d%%, 17-24 %d%%", math.floor(byband[1] * 300 / GAMES), math.floor(byband[2] * 300 / GAMES), math.floor(byband[3] * 300 / GAMES)))
check(sw == GAMES, "the solver clears every heist")
check(rw < GAMES * 0.05, "random wandering rarely wins")
check(cw > rw and cw < GAMES * 0.75, "careful play without planning wins sometimes, not always")
check(cw > GAMES * 0.05, "careful play can win")

-- the hint (solver from the middle of a heist) agrees with par
local h5 = P.heist(5)
local g5 = P.newGame(h5)
for k = 1, 4 do P.move(h5, g5, h5.solution[k]) end
local rest = P.solve(h5, g5.pos, g5.t, g5.mask)
check(rest and #rest == h5.par - 4, "solving from the middle of a heist")

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
