-- Hasami Shogi rules: the start and its 63 rook moves, custodial captures (one piece, a whole row,
-- not along the edge into a corner, not by moving in between), corner captures, both win goals,
-- and random and computer games.
-- Run: luajit apps/kt_hasami.koplugin/test.lua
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
local g, D, opt = duel("hasami")
local N = 9
-- rows of "." "B" (Black, player 1) "R" (Red, player 2)
local function pos(rows, turn, goal)
    local b, cnt = {}, { 0, 0 }
    for r = 1, N do
        b[r] = {}
        local row = rows[r] or "........."
        for c = 1, N do
            local ch = row:sub(c, c)
            b[r][c] = ch == "B" and 1 or (ch == "R" and 2 or 0)
            if b[r][c] > 0 then cnt[b[r][c]] = cnt[b[r][c]] + 1 end
        end
    end
    return { b = b, turn = turn or 1, ply = 0, n = cnt, goal = goal or "all" }
end
local function find(s, r1, c1, r2, c2)
    for _, m in ipairs(g.moves(s)) do if m[1] == r1 and m[2] == c1 and m[3] == r2 and m[4] == c2 then return m end end
end
local function go(s, r1, c1, r2, c2) local m = find(s, r1, c1, r2, c2) assert(m, "no such move") return g.play(s, m) end

local s0 = g.new(opt, {})
check(s0.n[1] == 9 and s0.n[2] == 9 and s0.b[9][1] == 1 and s0.b[1][9] == 2, "start: nine pieces on each back row")
check(#g.moves(s0) == 63, "63 moves from the start (each piece 1 to 7 squares up)")
-- rook moves stop at any piece and never jump
do
    local s = pos({ ".........", ".........", ".........", "....R....", ".........", "..B.B....", ".........", ".........", "........." })
    check(find(s, 6, 3, 6, 4) and not find(s, 6, 3, 6, 5) and not find(s, 6, 3, 6, 6), "a piece stops in front of another and can't jump it")
    check(find(s, 6, 5, 5, 5) and not find(s, 6, 5, 4, 5) and not find(s, 6, 5, 3, 5), "nor jump an enemy piece")
end
-- sandwich one piece, and a whole row at once
do
    local s = pos({ [5] = "..B.R....", [8] = ".....B..." })
    local nx = go(s, 8, 6, 5, 6)
    check(nx.b[5][5] == 2 and nx.n[2] == 1, "a gap is no sandwich")
    local t = pos({ [5] = "..BRR....", [8] = ".....B..." })
    local tx = go(t, 8, 6, 5, 6)
    check(tx.b[5][4] == 0 and tx.b[5][5] == 0 and tx.n[2] == 0, "a row of two enemy pieces between two of yours is taken")
    local u = pos({ [3] = "....B....", [4] = "....R....", [5] = "....R....", [6] = "....R....", [9] = "B........" })
    local ux = go(u, 9, 1, 7, 1)
    check(ux.n[2] == 3, "moving elsewhere takes nothing")
    local v = pos({ [3] = "....B....", [4] = "....R....", [5] = "....R....", [6] = "....R....", [7] = "B........" })
    local vx = go(v, 7, 1, 7, 5)
    check(vx.n[2] == 0 and vx.b[4][5] == 0 and vx.b[6][5] == 0, "three in a column are taken at once")
    local w = pos({ [5] = "..BR.R...", [8] = "....B...." }, 1)
    local wx = go(w, 8, 5, 5, 5)
    check(wx.n[2] == 1 and wx.b[5][4] == 0 and wx.b[5][6] == 2, "one move can take on one side and not the other")
end
-- moving in between two enemy pieces is safe
do
    local s = pos({ [5] = "...B.B...", [8] = "....R...." }, 2)
    local nx = go(s, 8, 5, 5, 5)
    check(nx.b[5][5] == 2 and nx.n[2] == 1, "a piece moving between two enemies is not taken")
end
-- the edge is no partner: pieces against the edge are not taken, a corner piece is taken from both sides
do
    local s = pos({ "RB.......", ".........", "........B" })
    local nx = go(s, 3, 9, 3, 2)
    check(nx.b[1][1] == 2, "a corner piece is not taken by a single neighbour")
    local t = pos({ "RB.......", ".........", "B........" })
    local tx = go(t, 3, 1, 2, 1)
    check(tx.b[1][1] == 0 and tx.n[2] == 0, "a corner piece is taken by holding both squares next to it")
    local u = pos({ ".........", ".........", ".........", ".........", ".........", ".........", "B........", "R........", "RB......." })
    local ux = go(u, 9, 2, 9, 3)
    check(ux.b[9][1] == 2, "moving away from the corner takes nothing")
    local e = pos({ "RRB......", ".........", "......B.." })
    local ex = go(e, 3, 7, 2, 7)
    check(ex.b[1][1] == 2 and ex.b[1][2] == 2, "a row against the corner (edge behind it) is not sandwiched")
end
-- winning: the enemy down to one piece, or a lead of three with that option
do
    local s = pos({ [5] = "..BRR....", [8] = ".....B...", [1] = "R........" })
    local nx = go(s, 8, 6, 5, 6)
    check(g.over(nx) == 1, "Red left with one piece: Black wins")
    local l = pos({ [5] = "..BRR....", [8] = ".....B...", [1] = "RR.......", [9] = "BBB......" }, 1, "lead3")
    check(g.over(l) == nil, "a lead of one is not a win")
    local lx = go(l, 8, 6, 5, 6)
    check(lx.n[1] - lx.n[2] == 3 and g.over(lx) == 1, "a lead of three wins with Lead by three")
    local stuck = pos({ "RB.......", "B........" }, 2)
    stuck.n = { 2, 3 }
    check(g.over(stuck) == 1, "a side that can't move loses")
end
-- random games: the counts match the board, captures never hit your own pieces; the computer moves legally
do
    math.randomseed(9)
    local okc, ended, aiOK = true, 0, true
    for gi = 1, 80 do
        local s = g.new({ goal = gi % 2 == 0 and "lead3" or "all" }, {})
        for ply = 1, 400 do
            local r = g.over(s)
            if r then ended = ended + 1 break end
            local ms = g.moves(s)
            local m
            if gi % 10 == 0 and ply % 5 == 0 then
                m = D.alphabeta(g, s, { time = 0.03, depth = 2 })
                if not find(s, m[1], m[2], m[3], m[4]) then aiOK = false end
            else m = ms[math.random(#ms)] end
            for _, q in ipairs(m.cap or {}) do if s.b[q[1]][q[2]] ~= 3 - s.turn then okc = false end end
            s = g.play(s, m)
            local c = { 0, 0 }
            for r2 = 1, N do for c2 = 1, N do local v = s.b[r2][c2] if v > 0 then c[v] = c[v] + 1 end end end
            if c[1] ~= s.n[1] or c[2] ~= s.n[2] then okc = false end
        end
    end
    check(okc, "piece counts always match the board and only enemy pieces are taken")
    check(ended == 80, "all 80 games end (" .. ended .. ")")
    check(aiOK, "the computer only plays legal moves")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
