-- Quoridor rules: the start (3 pawn steps and 128 wall places: 131 moves), walls blocking steps,
-- no overlapping or crossing walls, never cutting a player off, jumps straight and to the side,
-- running out of walls, the goal rows, and random and computer games.
-- Run: luajit apps/kt_quoridor.koplugin/test.lua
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
local Q = dofile("apps/kt_quoridor.koplugin/rules.lua")
local g, D, opt = duel("quoridor")
local function S(p1, p2, turn) return { pos = { p1, p2 }, walls = { 10, 10 }, h = {}, v = {}, turn = turn or 1, ply = 0 } end
local function allWalls(s)
    local k = 0
    for r = 1, 8 do for c = 1, 8 do
        if Q.wallOK(s, "h", r, c) then k = k + 1 end
        if Q.wallOK(s, "v", r, c) then k = k + 1 end
    end end
    return k
end
local function steps(s)
    local t = {}
    for _, m in ipairs(Q.steps(s)) do t[#t + 1] = m[1] * 10 + m[2] end
    table.sort(t)
    return table.concat(t, ",")
end

local s0 = Q.new()
check(s0.pos[1][1] == 9 and s0.pos[1][2] == 5 and s0.pos[2][1] == 1 and s0.pos[2][2] == 5 and s0.walls[1] == 10, "start: pawns mid-edge, ten walls each")
check(#Q.steps(s0) == 3 and allWalls(s0) == 128, "131 moves from the start: 3 steps and 128 walls")
check(Q.dist(s0, 1) == 8 and Q.dist(s0, 2) == 8, "8 steps to go for each pawn")
-- walls block steps
do
    local s = S({ 5, 5 }, { 1, 1 })
    s.h[Q.gk(4, 5)] = 1 -- between rows 4 and 5, columns 5 and 6
    check(not Q.open(s, 5, 5, -1, 0) and not Q.open(s, 5, 6, -1, 0) and Q.open(s, 5, 4, -1, 0), "a horizontal wall blocks the two columns under it")
    s.v[Q.gk(5, 5)] = 1 -- between columns 5 and 6, rows 5 and 6
    check(not Q.open(s, 5, 5, 0, 1) and not Q.open(s, 6, 5, 0, 1) and Q.open(s, 4, 5, 0, 1), "a vertical wall blocks the two rows beside it")
    check(steps(s) == "54,65", "the pawn boxed on two sides steps left or down")
end
-- walls may not overlap or cross
do
    local s = S({ 9, 5 }, { 1, 5 })
    s.h[Q.gk(4, 4)] = 1
    check(not Q.wallOK(s, "h", 4, 4) and not Q.wallOK(s, "h", 4, 3) and not Q.wallOK(s, "h", 4, 5), "no overlapping horizontal walls")
    check(Q.wallOK(s, "h", 4, 2) and Q.wallOK(s, "h", 4, 6), "touching end to end is fine")
    check(not Q.wallOK(s, "v", 4, 4) and Q.wallOK(s, "v", 3, 4) and Q.wallOK(s, "v", 5, 4), "no crossing at the same point; beside it is fine")
    s.walls[1] = 0
    check(not Q.wallOK(s, "h", 7, 7) and allWalls(s) == 0, "no walls left: none can be placed")
end
-- never cut a player off completely: shut the two squares (9,1), (9,2) with a wall above and one beside
do
    local p = S({ 9, 1 }, { 1, 9 })
    check(Q.wallOK(p, "v", 8, 2), "the side wall alone leaves a way out")
    p.h[Q.gk(8, 1)] = 1
    check(Q.wallOK(p, "h", 5, 5), "an unrelated wall is fine")
    check(not Q.wallOK(p, "v", 8, 2), "the wall that would shut Blue in the corner is refused")
    local r = S({ 5, 5 }, { 1, 1 })
    r.h[Q.gk(1, 1)] = 1
    check(not Q.wallOK(r, "v", 1, 1), "nor may Red's pawn be shut in its corner")
end
-- jumps
do
    local s = S({ 5, 5 }, { 4, 5 })
    check(steps(s) == "35,54,56,65", "straight jump over the pawn in front")
    s.h[Q.gk(3, 5)] = 1 -- wall behind the other pawn
    check(steps(s) == "44,46,54,56,65", "a wall behind it: step diagonally to either side instead")
    local e = S({ 2, 5 }, { 1, 5 })
    check(steps(e) == "14,16,24,26,35", "against the edge: diagonal steps beside the other pawn")
    local f = S({ 5, 5 }, { 4, 5 })
    f.h[Q.gk(3, 5)] = 1
    f.v[Q.gk(3, 4)] = 1 -- wall left of (4,5)
    check(steps(f) == "46,54,56,65", "a wall beside the other pawn blocks that diagonal")
end
-- winning
do
    local s = S({ 2, 3 }, { 7, 7 })
    local nx = Q.play(s, { 1, 3 })
    check(Q.over(nx) == 1, "Blue on row 1 wins")
    local t = S({ 5, 5 }, { 8, 1 }, 2)
    check(Q.over(Q.play(t, { 9, 1 })) == 2, "Red on row 9 wins")
    local w = Q.play(S({ 9, 5 }, { 1, 5 }), { 4, 4, wall = "h" })
    check(w.walls[1] == 9 and w.h[Q.gk(4, 4)] and w.turn == 2, "placing a wall uses one up and ends the turn")
end
-- random and computer games: walls never cut anyone off, never overlap; the computer's walls are legal
do
    math.randomseed(37)
    local ended, okc, aiOK = 0, true, true
    for gi = 1, 40 do
        local s = g.new(opt, {})
        for ply = 1, 400 do
            local ms = g.moves(s)
            local r = g.over(s)
            if r then ended = ended + 1 break end
            local m
            if gi % 6 == 0 and ply % 3 == 0 then
                m = D.alphabeta(g, s, { time = 0.03, depth = 2 })
            else
                -- every legal wall, not just the search's short list, half the time
                if math.random() < 0.3 and s.walls[s.turn] > 0 then
                    local all = {}
                    for r2 = 1, 8 do for c2 = 1, 8 do for _, k in ipairs({ "h", "v" }) do
                        if Q.wallOK(s, k, r2, c2) then all[#all + 1] = { r2, c2, wall = k } end
                    end end end
                    m = #all > 0 and all[math.random(#all)] or ms[1]
                else m = ms[math.random(#ms)] end
            end
            if m.wall then
                if not Q.wallOK(s, m.wall, m[1], m[2]) then aiOK = false end
            else
                local ok = false
                for _, x in ipairs(Q.steps(s)) do if x[1] == m[1] and x[2] == m[2] then ok = true end end
                if not ok then aiOK = false end
            end
            s = g.play(s, m)
            if not Q.dist(s, 1) or not Q.dist(s, 2) then okc = false end
            if s.pos[1][1] == s.pos[2][1] and s.pos[1][2] == s.pos[2][2] then okc = false end
            local used = 0
            for _ in pairs(s.h) do used = used + 1 end
            for _ in pairs(s.v) do used = used + 1 end
            if used ~= 20 - s.walls[1] - s.walls[2] then okc = false end
        end
    end
    check(okc, "both pawns always keep a way to their goal, never share a square, and walls add up")
    check(ended == 40, "all 40 games end (" .. ended .. ")")
    check(aiOK, "every move played is legal (the computer's too)")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
