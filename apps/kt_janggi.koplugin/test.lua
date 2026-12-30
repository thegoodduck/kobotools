-- Janggi rules: the start (31 moves plus a pass for Cho), the palace and its diagonals for general,
-- advisors, chariots, cannons and soldiers, blocked horses and elephants, the cannon's screen rules,
-- check, checkmate, passing, the points count, and random and computer games.
-- Run: luajit apps/kt_janggi.koplugin/test.lua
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
local E = dofile("apps/kt_janggi.koplugin/engine.lua")
local g, D, opt = duel("janggi")
local GEN, GUARD, ELE, HORSE, CHAR, CANNON, SOLD = E.GEN, E.GUARD, E.ELE, E.HORSE, E.CHAR, E.CANNON, E.SOLD
local function board(list)
    local b = {}
    for r = 1, E.R do b[r] = {} end
    for _, p in ipairs(list) do b[p[1]][p[2]] = p[3] * 10 + p[4] end
    return b
end
-- both generals always on the board, in their palace corners unless placed
local function withGens(list, g1, g2)
    list[#list + 1] = { g1 and g1[1] or 10, g1 and g1[2] or 4, 1, GEN }
    list[#list + 1] = { g2 and g2[1] or 1, g2 and g2[2] or 6, 2, GEN }
    return board(list)
end
local function targets(b, r, c)
    local t = {}
    for _, m in ipairs(E.legalFrom(b, r, c)) do t[#t + 1] = m[3] .. m[4] end
    table.sort(t)
    return table.concat(t, " ")
end
local function has(b, r1, c1, r2, c2)
    for _, m in ipairs(E.legalFrom(b, r1, c1)) do if m[3] == r2 and m[4] == c2 then return true end end
    return false
end

-- the start
do
    local b = E.setup()
    check(#E.allMoves(b, 1) == 31, "31 moves for Cho from the start (got " .. #E.allMoves(b, 1) .. ")")
    local s0 = g.new(opt, {})
    local ms = g.moves(s0)
    local passes = 0
    for _, m in ipairs(ms) do if m.pass then passes = passes + 1 end end
    check(#ms == 32 and passes == 1, "32 with the pass")
    local allSame = true
    for _, lay in ipairs({ "msms", "smsm", "mssm", "smms" }) do
        local bb = E.setup(lay, lay)
        local okL = true
        for c = 1, 9 do
            local top, bot = bb[1][c], bb[10][c]
            if (top == nil) ~= (bot == nil) or (top and top % 10 ~= bot % 10) then okL = false end
        end
        if not okL then allSame = false end
    end
    check(allSame, "both back rows follow the chosen layout, read from the left")
    local p = E.points(b)
    check(p[1] == 72 and p[2] == 73.5, "72 points each at the start, plus 1.5 for Han")
end
-- general and advisors: one step along the palace lines, never out of the palace
do
    local b = withGens({}, { 9, 5 })
    check(targets(b, 9, 5) == "104 105 106 84 85 86 94 96", "the general in the centre of its palace reaches all 8 points")
    local c = withGens({}, { 9, 4 })
    check(targets(c, 9, 4) == "104 84 95", "from the middle of a palace side: no diagonal (no line there)")
    local k = withGens({}, { 8, 4 })
    check(targets(k, 8, 4) == "85 94 95", "from the top corner: along the edge, down, and the diagonal to the centre")
    local a = withGens({ { 10, 6, 1, GUARD } }, { 10, 4 })
    check(targets(a, 10, 6) == "105 95 96", "an advisor stays in the palace and uses the corner diagonal")
end
-- horse and elephant are blocked by a piece on the way
do
    local b = withGens({ { 5, 5, 1, HORSE } })
    check(#E.legalFrom(b, 5, 5) == 8, "a free horse has 8 points")
    b[4][5] = 17
    check(not has(b, 5, 5, 3, 4) and not has(b, 5, 5, 3, 6) and #E.legalFrom(b, 5, 5) == 6, "a piece straight ahead blocks both forward points")
    local e = withGens({ { 5, 5, 1, ELE } })
    local okE = true
    for _, m in ipairs(E.legalFrom(e, 5, 5)) do
        local dr, dc = math.abs(m[3] - 5), math.abs(m[4] - 5)
        if not ((dr == 3 and dc == 2) or (dr == 2 and dc == 3)) then okE = false end
    end
    check(okE and #E.legalFrom(e, 5, 5) == 8, "a free elephant has 8 points, 3 + 2 away")
    e[4][5] = 17
    check(not has(e, 5, 5, 2, 3) and not has(e, 5, 5, 2, 7), "the first point blocked: both far points that way are blocked")
    e[4][5] = nil; e[3][4] = 17
    check(not has(e, 5, 5, 2, 3) and has(e, 5, 5, 2, 7), "the diagonal point blocked: only that one far point is blocked")
end
-- chariot along the palace diagonals
do
    local b = withGens({ { 8, 4, 1, CHAR } }, { 10, 5 }, { 1, 4 })
    check(has(b, 8, 4, 9, 5) and has(b, 8, 4, 10, 6), "a chariot in the palace corner runs down the diagonal")
    local t = withGens({ { 8, 5, 1, CHAR } }, { 10, 5 }, { 1, 4 })
    check(not has(t, 8, 5, 9, 4) and not has(t, 8, 5, 9, 6), "from the middle of a palace side there is no diagonal")
    local h = withGens({ { 3, 4, 1, CHAR } }, { 10, 5 }, { 1, 6 })
    check(has(h, 3, 4, 2, 5) and has(h, 3, 4, 1, 6), "in the enemy palace too: it can take the general on the diagonal")
end
-- cannon: must jump exactly one piece, never a cannon, never takes a cannon
do
    local b = withGens({ { 6, 1, 1, CANNON } }, { 10, 5 }, { 1, 5 })
    check(#E.legalFrom(b, 6, 1) == 0, "a cannon with nothing to jump can't move")
    b[6][3] = 17
    check(has(b, 6, 1, 6, 4) and has(b, 6, 1, 6, 9) and not has(b, 6, 1, 6, 2) and not has(b, 6, 1, 6, 3), "over a screen it moves to any point beyond")
    b[6][6] = 27
    check(has(b, 6, 1, 6, 6) and not has(b, 6, 1, 6, 7), "and takes the first piece beyond, then stops")
    b[6][3] = 16
    check(not has(b, 6, 1, 6, 4), "it can't jump over another cannon")
    b[6][3] = 17; b[6][6] = 26
    check(not has(b, 6, 1, 6, 6), "it can't take a cannon")
    local p = withGens({ { 8, 4, 1, CANNON }, { 9, 5, 1, SOLD } }, { 10, 5 }, { 1, 5 })
    check(has(p, 8, 4, 10, 6), "in the palace it jumps along the diagonal over the centre")
    local q = withGens({ { 8, 4, 1, CANNON } }, { 10, 5 }, { 1, 5 })
    check(not has(q, 8, 4, 10, 6) and not has(q, 8, 4, 9, 5), "with the centre empty there is no diagonal move")
end
-- soldiers: forward or sideways, never back; diagonally forward inside the enemy palace
do
    local b = withGens({ { 6, 3, 1, SOLD } })
    check(targets(b, 6, 3) == "53 62 64", "a soldier steps forward or sideways")
    local p = withGens({ { 2, 5, 1, SOLD } }, { 10, 5 }, { 1, 6 })
    check(has(p, 2, 5, 1, 4) and has(p, 2, 5, 1, 6) and not has(p, 2, 5, 3, 5), "from the enemy palace centre it may go diagonally forward (and take the general)")
    local h = withGens({ { 5, 3, 2, SOLD } })
    check(targets(h, 5, 3) == "52 54 63", "a Han soldier steps down")
end
-- check: a move that leaves your general attacked is illegal; checkmate means no move and no pass
do
    local b = withGens({ { 9, 4, 1, CHAR }, { 5, 4, 2, CHAR } }, { 10, 4 }, { 1, 6 })
    check(has(b, 9, 4, 8, 4) and not has(b, 9, 4, 9, 9), "a pinned chariot may only move along the pin")
    local s = { b = withGens({ { 5, 4, 2, CHAR }, { 6, 5, 2, CHAR } }, { 10, 4 }, { 1, 6 }), turn = 1, ply = 10 }
    check(E.inCheck(s.b, 1), "the general is in check")
    local ms = g.moves(s)
    local pass = false
    for _, m in ipairs(ms) do if m.pass then pass = true end end
    check(not pass, "no pass while in check")
    -- mate: chariots on files 4, 5 and 6 cover the general at (10,4) and every point it could step to
    local mate = { b = withGens({ { 5, 4, 2, CHAR }, { 5, 5, 2, CHAR }, { 5, 6, 2, CHAR } }, { 10, 4 }, { 1, 6 }), turn = 1, ply = 10 }
    check(#g.moves(mate) == 0, "checkmate: no legal move and no pass, so Cho loses")
    local pp = { b = E.setup(), turn = 2, ply = 1, passed = true }
    local pass2 = false
    for _, m in ipairs(g.moves(pp)) do if m.pass then pass2 = true end end
    check(not pass2, "no pass straight after the other side passed")
end
-- the move limit: points decide, Han's 1.5 means no tie
do
    local s = g.new(opt, {})
    s.ply = 200
    check(g.over(s) == 2, "equal material at the move limit: Han wins on the 1.5")
    s.b[10][1] = nil; s.b[1][1] = nil; s.b[1][9] = nil
    check(g.over(s) == 1, "two chariots up: Cho wins on points")
end
-- random and computer games: both generals stay in their palaces, nobody ever stays in check
do
    math.randomseed(41)
    local ended, okc, aiOK = 0, true, true
    for gi = 1, 30 do
        local s = g.new({ cho = ({ "msms", "smsm", "mssm", "smms" })[gi % 4 + 1], han = "mssm" }, {})
        for ply = 1, 220 do
            local ms = g.moves(s)
            local r = g.over(s)
            if not r and #ms == 0 then r = 3 - s.turn end
            if r then ended = ended + 1 break end
            local m
            if gi % 10 == 0 and ply % 10 == 0 then
                m = D.alphabeta(g, s, { time = 0.05, depth = 2 })
                local found = false
                for _, x in ipairs(ms) do if x == m or (not x.pass and not m.pass and x[1] == m[1] and x[2] == m[2] and x[3] == m[3] and x[4] == m[4]) then found = true end end
                if not found then aiOK = false end
            else m = ms[math.random(#ms)] end
            local mover = s.turn
            s = g.play(s, m)
            if E.inCheck(s.b, mover) then okc = false end
            for p = 1, 2 do if not E.genPos(s.b, p) then okc = false end end
        end
    end
    check(okc, "no move ever leaves the mover in check, and both generals stay in their palaces")
    check(ended == 30, "all 30 games end (" .. ended .. ")")
    check(aiOK, "the computer only plays legal moves")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
