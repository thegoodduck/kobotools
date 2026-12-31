-- Lines of Action rules: the start and its 36 moves, moving exactly as far as the pieces on the line,
-- jumping own pieces but not enemy ones, captures, the connection win (also with one piece left,
-- and the mover winning a double connection), passing when blocked, and random and computer games.
-- Run: luajit apps/kt_loa.koplugin/test.lua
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
local g, D, opt = duel("loa")
local N = 8
local function pos(rows, turn)
    local b = {}
    for r = 1, N do
        b[r] = {}
        local row = rows[r] or "........"
        for c = 1, N do
            local ch = row:sub(c, c)
            if ch == "B" then b[r][c] = 1 elseif ch == "W" then b[r][c] = 2 end
        end
    end
    return { b = b, turn = turn or 1, ply = 0 }
end
local function find(s, r1, c1, r2, c2)
    for _, m in ipairs(g.moves(s)) do if m[1] == r1 and m[2] == c1 and m[3] == r2 and m[4] == c2 then return m end end
end
local function perft(s, d)
    if d == 0 then return 1 end
    local t = 0
    for _, m in ipairs(g.moves(s)) do t = t + perft(g.play(s, m), d - 1) end
    return t
end

local s0 = g.new(opt, {})
do
    local c = { 0, 0 }
    for r = 1, N do for cc = 1, N do local v = s0.b[r][cc] if v then c[v] = c[v] + 1 end end end
    check(c[1] == 12 and c[2] == 12 and not s0.b[1][1] and not s0.b[8][8], "start: 12 each, corners empty")
    check(s0.b[1][2] == 1 and s0.b[8][7] == 1 and s0.b[2][1] == 2 and s0.b[7][8] == 2 and s0.turn == 1, "Black on top and bottom rows, White on the sides, Black first")
    check(#g.moves(s0) == 36, "36 moves from the start (got " .. #g.moves(s0) .. ")")
    -- by symmetry White also has 36 moves from the start
    local w = { b = s0.b, turn = 2, ply = 0 }
    check(#g.moves(w) == 36, "White also has 36")
    -- a plain second move generator written from the rules: both must agree on every position 3 moves deep
    local function naive(b, p)
        local out = {}
        for r = 1, N do for c = 1, N do if b[r][c] == p then
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 }, { 0, -1 }, { -1, 0 }, { -1, -1 }, { -1, 1 } }) do
                local k = 0
                for t = -N, N do
                    local rr, cc = r + d[1] * t, c + d[2] * t
                    if rr >= 1 and rr <= N and cc >= 1 and cc <= N and b[rr][cc] then k = k + 1 end
                end
                local tr, tc = r + d[1] * k, c + d[2] * k
                local okm = tr >= 1 and tr <= N and tc >= 1 and tc <= N and b[tr][tc] ~= p
                for t = 1, k - 1 do if okm and b[r + d[1] * t][c + d[2] * t] == 3 - p then okm = false end end
                if okm then out[#out + 1] = r * 1000 + c * 100 + tr * 10 + tc end
            end
        end end end
        table.sort(out)
        return table.concat(out, ",")
    end
    local agree, nodes = true, 0
    local function walk(s, d)
        nodes = nodes + 1
        local mine = {}
        for _, m in ipairs(g.moves(s)) do mine[#mine + 1] = m[1] * 1000 + m[2] * 100 + m[3] * 10 + m[4] end
        table.sort(mine)
        if table.concat(mine, ",") ~= naive(s.b, s.turn) then agree = false end
        if d > 0 then for _, m in ipairs(g.moves(s)) do walk(g.play(s, m), d - 1) end end
    end
    walk(s0, 2)
    check(agree and nodes == 1 + 36 + perft(s0, 2), "the moves match a plain generator in all " .. nodes .. " positions two moves deep")
end
-- distance = pieces on the whole line, both colours, both sides of the piece
do
    local s = pos({ "........", "........", "........", "...B..W.", "........", "........", "........", "........" })
    check(find(s, 4, 4, 4, 2) and not find(s, 4, 4, 4, 3), "two pieces on the row: the piece moves exactly 2 along it")
    check(find(s, 4, 4, 3, 4) and find(s, 4, 4, 5, 4), "one piece on the column: 1 up or down")
    check(find(s, 4, 4, 4, 6) and not find(s, 4, 4, 4, 7), "2 to the right, not onto the White piece 3 away")
    local t = pos({ "........", "........", "........", ".BW.B...", "........", "........", "........", "........" })
    check(not find(t, 4, 2, 4, 5), "no jumping over an enemy piece")
    local u = pos({ "........", "........", "........", ".BB.W...", "........", "........", "........", "........" })
    local m = find(u, 4, 2, 4, 5)
    check(m and m.cap, "jumping your own piece is fine, and landing on an enemy captures (3 on the row)")
    check(not find(u, 4, 3, 4, 2), "no landing on your own piece")
    local v = pos({ "B.......", ".W......", "........", "........", "........", "........", "........", ".......B" })
    check(not find(v, 1, 1, 4, 4), "three on a diagonal, an enemy in the way: blocked")
    check(find(v, 8, 8, 5, 5), "the same line from the other end: the enemy is beyond the landing square, so it is free")
end
-- connection
do
    local s = pos({ "BB......", "...B....", "........", "........", "........", "........", "........", "WW.....W" }, 2)
    check(g.over(s) == nil, "two groups each: not over")
    local one = pos({ "BB......", ".B......", "........", "........", "........", "........", "........", "........" }, 2)
    one.b[5][5] = 2
    check(g.over(one) == 1, "the side that just moved is connected: it wins (diagonal contact counts)")
    local lone = pos({ "B.......", "........", "........", "........", "........", "....W...", "........", ".......B" }, 1)
    check(g.over(lone) == 2, "a single piece is a connected group")
    local both = pos({ "BB......", "........", "........", "........", "........", "........", "........", "......WW" }, 1)
    check(g.over(both) == 2, "both connected at once: the side that just moved wins")
end
-- no legal move: the player passes (standard rule) instead of losing
do
    local s = pos({ "BWW.....", "WW......", "W.W.....", "........", "........", ".....W.W", "......WW", ".....WWB" }, 1)
    check(#g.moves(s) == 0 and g.over(s) == nil, "blocked: Black has no move, and nobody has won")
    check(type(g.pass) == "function", "the game has a pass rule")
    local t = g.pass(s)
    check(t.turn == 2 and t.ply == 1 and #g.moves(t) > 0 and g.over(t) == nil, "after Black passes White moves on, the game is not over")
    local m = D.alphabeta(g, s, { time = 0.05, depth = 2 })
    check(type(m) == "table" and m.pass == true, "the computer passes when it has no move")
    -- if both sides are blocked, the second pass ends the game as a draw
    local u = g.pass(g.pass(s))
    u.turn = 1
    check(g.over(u) == 0, "two blocked sides in a row: a draw")
    -- the White pieces can still be blocked the same way, and pass too
    local w = pos({ "WBB.....", "BB......", "B.B.....", "........", "........", ".....B.B", "......BB", ".....BBW" }, 2)
    check(#g.moves(w) == 0 and g.over(w) == nil and g.pass(w).turn == 1, "White blocked: White passes")
end
-- random games; the computer plays legal moves
do
    math.randomseed(19)
    local ended, aiOK, okc = 0, true, true
    for gi = 1, 60 do
        local s = g.new(opt, {})
        for ply = 1, 400 do
            local ms = g.moves(s)
            local r = g.over(s)
            if not r and #ms == 0 then r = 3 - s.turn end
            if r then ended = ended + 1 break end
            local m
            if gi % 10 == 0 and ply % 5 == 0 then
                m = D.alphabeta(g, s, { time = 0.03, depth = 1 })
                if not find(s, m[1], m[2], m[3], m[4]) then aiOK = false end
            else m = ms[math.random(#ms)] end
            if s.b[m[3]][m[4]] == s.turn then okc = false end
            s = g.play(s, m)
        end
    end
    check(okc, "no move lands on an own piece")
    check(ended == 60, "all 60 games end (" .. ended .. ")")
    check(aiOK, "the computer only plays legal moves")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
