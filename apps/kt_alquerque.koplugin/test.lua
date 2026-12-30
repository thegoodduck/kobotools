-- Alquerque rules: the start (12 each, centre empty, 4 opening moves), the drawn diagonals, no
-- backward steps, compulsory captures in any direction, chained jumps with the same piece, losing
-- when stuck, the 60-move rule, and random and computer games.
-- Run: luajit apps/kt_alquerque.koplugin/test.lua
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
local g, D, opt = duel("alquerque")
local N = 5
-- rows of "." "B" (Blue, player 1, moves up) "R" (Red, player 2)
local function pos(rows, turn)
    local b, cnt = {}, { 0, 0 }
    for r = 1, N do
        b[r] = {}
        local row = rows[r] or "....."
        for c = 1, N do
            local ch = row:sub(c, c)
            if ch == "B" then b[r][c] = 1; cnt[1] = cnt[1] + 1 elseif ch == "R" then b[r][c] = 2; cnt[2] = cnt[2] + 1 end
        end
    end
    return { b = b, turn = turn or 1, quiet = 0, n = cnt }
end
local function find(s, r1, c1, r2, c2)
    for _, m in ipairs(g.moves(s)) do if m[1] == r1 and m[2] == c1 and m[3] == r2 and m[4] == c2 then return m end end
end

local s0 = g.new(opt, {})
do
    local c = { 0, 0 }
    for r = 1, N do for cc = 1, N do local v = s0.b[r][cc] if v then c[v] = c[v] + 1 end end end
    check(c[1] == 12 and c[2] == 12 and not s0.b[3][3], "start: 12 pieces each, the centre empty")
    check(s0.b[3][4] == 1 and s0.b[3][5] == 1 and s0.b[3][1] == 2 and s0.b[3][2] == 2, "each side holds the two middle-row points on its right")
    local ms = g.moves(s0)
    check(#ms == 4, "4 moves from the start, all into the centre (got " .. #ms .. ")")
    local allC = true
    for _, m in ipairs(ms) do if m[3] ~= 3 or m[4] ~= 3 then allC = false end end
    check(allC, "every opening move goes to the centre")
    local s1 = g.play(s0, find(s0, 4, 3, 3, 3))
    local caps = g.moves(s1)
    check(#caps >= 1 and caps[1].cap, "after the first move Red must capture")
end
-- diagonals only on the drawn lines: points with r + c even
do
    local s = pos({ ".....", ".....", "..B..", ".....", "....." })
    check(#g.moves(s) == 5, "the centre has diagonals: up, 2 sideways and 2 forward diagonals")
    local t = pos({ ".....", ".....", ".B...", ".....", "....." })
    check(#g.moves(t) == 3 and not find(t, 3, 2, 2, 1) and not find(t, 3, 2, 2, 3), "a point with r + c odd has no diagonals")
    check(not find(s, 3, 3, 4, 3) and not find(s, 3, 3, 4, 4), "no step backwards (also not diagonally)")
    local r = pos({ ".....", ".....", "..R..", ".....", "....." }, 2)
    check(find(r, 3, 3, 4, 3) and not find(r, 3, 3, 2, 3), "Red steps down, not up")
end
-- captures: compulsory, in any direction (also backwards), along lines only
do
    local s = pos({ ".....", ".....", "..B..", "..R..", "....R" })
    local ms = g.moves(s)
    check(#ms == 1 and ms[1].cap and ms[1][3] == 5 and ms[1][4] == 3, "a backward capture is allowed and compulsory")
    local t = pos({ ".....", ".....", ".B...", "..R..", "....." })
    check(not find(t, 3, 2, 5, 4), "no diagonal jump from a point without diagonals")
    local nx = g.play(s, ms[1])
    check(not nx.b[4][3] and nx.b[5][3] == 1 and nx.n[2] == 1 and nx.turn == 2, "the jumped piece is removed and the turn passes")
end
-- chained jumps: the same piece must go on jumping
do
    local s = pos({ ".....", ".R...", ".....", ".R...", ".B..R" })
    local m = find(s, 5, 2, 3, 2)
    check(m and m.cap, "first jump")
    local nx = g.play(s, m)
    check(nx.turn == 1 and nx.chain and nx.chain[1] == 3 and nx.chain[2] == 2, "another jump is possible: Blue goes on with the same piece")
    local ms = g.moves(nx)
    local okc = #ms == 1 and ms[1][1] == 3 and ms[1][2] == 2 and ms[1][3] == 1 and ms[1][4] == 2
    check(okc, "only the jumping piece may move, and only by jumping")
    local fin = g.play(nx, ms[1])
    check(fin.turn == 2 and not fin.chain and fin.n[2] == 1, "the chain ends when no jump is left")
end
-- the end: no pieces, no moves, 60 quiet moves
do
    local s = pos({ "R....", ".....", ".....", ".....", "....B" })
    s.n = { 1, 1 }
    local nx = pos({ ".....", ".....", ".....", ".....", "B...." })
    nx.n = { 1, 0 }
    check(g.over(nx) == 1, "no Red pieces left: Blue wins")
    local stuck = pos({ "B....", ".....", ".....", ".....", "R...." }, 1)
    check(#g.moves(stuck) == 1, "a Blue piece on the top edge can still step sideways")
    local stuck2 = pos({ "BR...", ".....", ".....", ".....", "....R" }, 1)
    stuck2.b[1][3] = 2; stuck2.n[2] = 3
    check(#g.moves(stuck2) == 0, "a Blue piece in the top corner, blocked sideways, can't move (so Blue loses)")
    local q = pos({ "R....", ".....", ".....", ".....", "BB..." })
    q.quiet = 60
    check(g.over(q) == 1, "after 60 moves without a capture the side with more pieces wins")
    q.b[5][2] = nil; q.n = { 1, 1 }
    check(g.over(q) == 0, "an equal count then is a draw")
end
-- random games: counts match the board; the computer moves legally
do
    math.randomseed(13)
    local okc, ended, aiOK = true, 0, true
    for gi = 1, 150 do
        local s = g.new(opt, {})
        for ply = 1, 600 do
            local ms = g.moves(s)
            local r = g.over(s)
            if not r and #ms == 0 then r = 3 - s.turn end
            if r then ended = ended + 1 break end
            local m
            if gi % 15 == 0 and ply % 3 == 0 then
                m = D.alphabeta(g, s, { time = 0.03, depth = 3 })
                if not find(s, m[1], m[2], m[3], m[4]) then aiOK = false end
            else m = ms[math.random(#ms)] end
            s = g.play(s, m)
            local c = { 0, 0 }
            for r2 = 1, N do for c2 = 1, N do local v = s.b[r2][c2] if v then c[v] = c[v] + 1 end end end
            if c[1] ~= s.n[1] or c[2] ~= s.n[2] then okc = false end
        end
    end
    check(okc, "piece counts always match the board")
    check(ended == 150, "all 150 games end (" .. ended .. ")")
    check(aiOK, "the computer only plays legal moves")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
