-- Jungle (Dou Shou Qi) rules: the start and its 24 moves, ranks (and the rat that eats the elephant),
-- the river (only the rat swims, no attacks between water and land), lion and tiger leaps and the rat
-- that blocks them, traps, dens, and random and computer games.
-- Run: luajit apps/kt_jungle.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
-- open the app with stand-ins for ktkit and the duel engine's screen, and keep the game table it hands to D.run
local function duel(app, optOver)
    local D = dofile("apps/kt_kit.koplugin/ktduel.lua")
    local g
    local any
    any = setmetatable({}, { __index = function() return any end, __call = function() return any end })
    local function settings()
        return { readSetting = function(_, _, d) return d end, saveSetting = function() end, delSetting = function() end, flush = function() end }
    end
    local K = setmetatable({ settings = settings, seed = function() end }, { __index = function() return any end })
    local oldK, oldD = package.loaded.ktkit, package.loaded.ktduel
    package.loaded.ktkit = K
    package.loaded.ktduel = setmetatable({ run = function(t) g = t end }, { __index = D })
    assert(loadfile("apps/kt_" .. app .. ".koplugin/app.lua"))()(function() end)
    package.loaded.ktkit, package.loaded.ktduel = oldK, oldD
    local opt = {}
    for _, o in ipairs(g.options or {}) do opt[o.key] = o.values[o.default or 1] end
    for k, v in pairs(optOver or {}) do opt[k] = v end
    return g, D, opt
end
local g, D, opt = duel("jungle")
local R, C = 9, 7
local RAT, CAT, DOG, WOLF, LEOP, TIGER, LION, ELE = 1, 2, 3, 4, 5, 6, 7, 8
-- pieces: { r, c, side, rank }
local function pos(list, turn)
    local b = {}
    for r = 1, R do b[r] = {} end
    for _, p in ipairs(list) do b[p[1]][p[2]] = p[3] * 10 + p[4] end
    return { b = b, turn = turn or 1, ply = 0 }
end
local function find(s, r1, c1, r2, c2)
    for _, m in ipairs(g.moves(s)) do if m[1] == r1 and m[2] == c1 and m[3] == r2 and m[4] == c2 then return m end end
end
-- a far-away piece for the other side, so a position is not already won
local FAR2, FAR1 = { 1, 1, 2, DOG }, { 9, 7, 1, DOG }

local s0 = g.new(opt, {})
do
    local okp = true
    for r = 1, R do for c = 1, C do
        local v, w = s0.b[r][c], s0.b[R + 1 - r][C + 1 - c]
        if (v == nil) ~= (w == nil) or (v and (v % 10 ~= w % 10 or math.floor(v / 10) == math.floor(w / 10))) then okp = false end
    end end
    check(okp, "the two armies mirror each other (turned half round)")
    check(s0.b[9][1] == 10 + TIGER and s0.b[9][7] == 10 + LION and s0.b[7][1] == 10 + ELE and s0.b[7][7] == 10 + RAT, "Blue: tiger and lion in the back corners, elephant and rat in front")
    check(s0.b[1][1] == 20 + LION and s0.b[3][7] == 20 + ELE and s0.b[3][1] == 20 + RAT, "Red: lion top left, rat and elephant on row 3")
    check(#g.moves(s0) == 24, "24 moves from the start (got " .. #g.moves(s0) .. ")")
end
-- ranks
do
    local s = pos({ { 5, 1, 1, CAT }, { 4, 1, 2, RAT }, FAR2 })
    check(find(s, 5, 1, 4, 1), "a cat eats a rat")
    local t = pos({ { 5, 1, 1, DOG }, { 4, 1, 2, DOG }, FAR2 })
    check(find(t, 5, 1, 4, 1), "equal ranks may eat each other")
    local u = pos({ { 5, 1, 1, CAT }, { 4, 1, 2, DOG }, FAR2 })
    check(not find(u, 5, 1, 4, 1), "a cat can't eat a dog")
    local v = pos({ { 3, 2, 1, RAT }, { 2, 2, 2, ELE }, FAR2 })
    check(find(v, 3, 2, 2, 2), "the rat eats the elephant")
    local w = pos({ { 3, 2, 1, ELE }, { 2, 2, 2, RAT }, FAR2 })
    check(not find(w, 3, 2, 2, 2), "the elephant can't eat the rat")
end
-- the river: only the rat swims; no attacks between water and land
do
    local s = pos({ { 7, 2, 1, DOG }, { 7, 4, 1, RAT }, FAR2 })
    check(not find(s, 7, 2, 6, 2), "a dog can't enter the river")
    local r = pos({ { 7, 2, 1, RAT }, FAR2 })
    check(find(r, 7, 2, 6, 2), "the rat swims")
    local wl = pos({ { 6, 2, 1, RAT }, { 7, 2, 2, ELE }, FAR2 })
    check(not find(wl, 6, 2, 7, 2), "a rat in the water can't eat the elephant on the bank")
    local lw = pos({ { 7, 2, 1, RAT }, { 6, 2, 2, RAT }, FAR2 })
    check(not find(lw, 7, 2, 6, 2), "a rat on land can't eat a rat in the water")
    local ww = pos({ { 6, 2, 1, RAT }, { 5, 2, 2, RAT }, FAR2 })
    check(find(ww, 6, 2, 5, 2), "two rats in the water may fight")
end
-- leaps: over the river lengthways (3 rows) and across (2 columns); a rat in the way blocks
do
    local s = pos({ { 7, 2, 1, LION }, FAR2 })
    check(find(s, 7, 2, 3, 2), "the lion leaps from row 7 to row 3")
    local t = pos({ { 5, 1, 1, TIGER }, FAR2 })
    check(find(t, 5, 1, 5, 4), "the tiger leaps across from column 1 to column 4")
    check(not find(pos({ { 5, 1, 1, LEOP }, FAR2 }), 5, 1, 5, 4), "a leopard can't leap")
    local b1 = pos({ { 7, 2, 1, LION }, { 5, 2, 2, RAT }, FAR2 })
    check(not find(b1, 7, 2, 3, 2), "an enemy rat in the water blocks the leap")
    local b2 = pos({ { 5, 1, 1, TIGER }, { 5, 3, 1, RAT }, FAR2 })
    check(not find(b2, 5, 1, 5, 4), "an own rat blocks it too")
    local c1 = pos({ { 7, 2, 1, LION }, { 3, 2, 2, TIGER }, FAR2 })
    check(find(c1, 7, 2, 3, 2), "a leap may end by eating a smaller animal")
    local c2 = pos({ { 7, 2, 1, TIGER }, { 3, 2, 2, LION }, FAR2 })
    check(not find(c2, 7, 2, 3, 2), "but not a bigger one")
end
-- traps and dens
do
    local s = pos({ { 8, 3, 1, RAT }, { 9, 3, 2, LION }, FAR1 }, 1)
    check(find(s, 8, 3, 9, 3), "an enemy lion in Blue's trap can be eaten even by a rat")
    local t = pos({ { 2, 4, 1, LION }, { 2, 5, 2, RAT }, FAR1 }, 2)
    check(find(t, 2, 5, 2, 4), "a Blue lion standing in Red's trap is eaten by Red's rat")
    local u = pos({ { 2, 4, 2, LION }, { 2, 5, 1, RAT }, FAR2 }, 1)
    check(not find(u, 2, 5, 2, 4), "a Red lion in its own trap keeps its strength")
    local own = pos({ { 8, 4, 1, DOG }, FAR2 })
    check(not find(own, 8, 4, 9, 4), "you can't enter your own den")
    local den = pos({ { 2, 4, 1, CAT }, FAR2 })
    local nx = g.play(den, find(den, 2, 4, 1, 4))
    check(g.over(nx) == 1, "an animal in the enemy den wins")
    local all = pos({ { 5, 1, 1, CAT }, { 4, 1, 2, RAT } })
    check(g.over(g.play(all, find(all, 5, 1, 4, 1))) == 1, "eating the last enemy animal wins")
end
-- random games; the computer plays legal moves
do
    math.randomseed(29)
    local ended, aiOK, okc = 0, true, true
    for gi = 1, 60 do
        local s = g.new(opt, {})
        for ply = 1, 500 do
            local ms = g.moves(s)
            local r = g.over(s)
            if not r and #ms == 0 then r = 3 - s.turn end
            if r then ended = ended + 1 break end
            local m
            if gi % 10 == 0 and ply % 5 == 0 then
                m = D.alphabeta(g, s, { time = 0.03, depth = 2 })
                if not find(s, m[1], m[2], m[3], m[4]) then aiOK = false end
            else m = ms[math.random(#ms)] end
            local v = s.b[m[1]][m[2]]
            local tr, tc = m[3], m[4]
            local inWater = tr >= 4 and tr <= 6 and (tc == 2 or tc == 3 or tc == 5 or tc == 6)
            if inWater and v % 10 ~= RAT then okc = false end
            s = g.play(s, m)
        end
    end
    check(okc, "only rats ever stand in the water")
    check(ended == 60, "all 60 games end (" .. ended .. ")")
    check(aiOK, "the computer only plays legal moves")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
