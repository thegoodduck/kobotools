-- Yavalath rules: 61-cell hexagon, four (or more) in a row wins, exactly three loses, four and three
-- at once wins, filling a gap counts, a full board draws; AI and random games make only legal moves.
-- Run: luajit apps/kt_yavalath.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local Y = dofile("apps/kt_yavalath.koplugin/rules.lua")
local D = require("ktduel")
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

check(#Y.cells == 61, "61 cells")
-- 6 corners with 3 neighbours, 18 other edge cells with 4, 37 inner cells with 6
do
    local hist = {}
    for _, c in ipairs(Y.cells) do
        local k = 0
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, -1 }, { -1, 1 } }) do
            if Y.at(c[1] + d[1], c[2] + d[2]) then k = k + 1 end
        end
        hist[k] = (hist[k] or 0) + 1
    end
    check(hist[3] == 6 and hist[4] == 18 and hist[6] == 37, string.format("corners 6, edges 18, inner 37 (got %s %s %s)", tostring(hist[3]), tostring(hist[4]), tostring(hist[6])))
end
local function board(list)
    local s = Y.new()
    for _, x in ipairs(list) do s.b[Y.at(x[1], x[2])] = x[3]; s.ply = s.ply + 1 end
    return s
end
local function playAt(s, q, r, p) s.turn = p; return Y.play(s, { Y.at(q, r) }) end
-- along each of the three axes
for _, d in ipairs({ { 1, 0 }, { 0, 1 }, { 1, -1 } }) do
    local s = board({ { 0, 0, 1 }, { d[1], d[2], 1 } })
    local t = playAt(s, 2 * d[1], 2 * d[2], 1)
    check(Y.over(t) == 2 and t.kind == 3, "three in a row loses (axis " .. d[1] .. "," .. d[2] .. ")")
    local s4 = board({ { 0, 0, 1 }, { d[1], d[2], 1 }, { 3 * d[1], 3 * d[2], 1 } })
    local t4 = playAt(s4, 2 * d[1], 2 * d[2], 1)
    check(Y.over(t4) == 1 and t4.kind == 4, "filling the gap X X _ X makes four and wins")
end
-- five in a row wins; four and three at once wins; three of the other colour in between doesn't count
do
    local s = board({ { -2, 0, 2 }, { -1, 0, 2 }, { 1, 0, 2 }, { 2, 0, 2 } })
    check(Y.over(playAt(s, 0, 0, 2)) == 2, "five in a row wins")
    local s2 = board({ { -3, 0, 1 }, { -2, 0, 1 }, { -1, 0, 1 }, { 0, 1, 1 }, { 0, 2, 1 } })
    local t2 = playAt(s2, 0, 0, 1)
    check(Y.over(t2) == 1 and t2.kind == 4, "four and three at the same time: the four wins")
    local s3 = board({ { -1, 0, 1 }, { 1, 0, 2 }, { 2, 0, 1 } })
    check(Y.over(playAt(s3, 0, 0, 1)) == nil, "a stone of the other colour breaks the line")
    -- lines don't wrap round the edge of the hexagon
    local s4 = board({ { 3, 0, 1 }, { 4, 0, 1 } })
    check(Y.makes(s4.b, Y.at(-4, 1), 1) == 0, "no line across the edge")
end
-- a full board without lines is a draw
do
    local s = Y.new(); s.ply = 61
    check(Y.over(s) == 0, "full board: draw")
end
-- moves: a winning move is always offered when one exists, and every empty cell otherwise
do
    local s = board({ { 0, 0, 1 }, { 1, 0, 1 }, { 3, 0, 1 } })
    local ms = Y.moves(s)
    check(#ms >= 1 and ms[1][1] == Y.at(2, 0), "the winning cell is offered")
    local e = Y.new()
    check(#Y.moves(e) == 61, "61 first moves")
end
-- games
math.randomseed(13)
local g = { moves = Y.moves, play = Y.play, over = Y.over, eval = Y.eval }
local ok, ended = true, 0
for gi = 1, 200 do
    local s = Y.new()
    for _ = 1, 62 do
        local r = Y.over(s)
        if r then ended = ended + 1 break end
        local ms = Y.moves(s)
        local m
        if gi <= 6 then m = D.alphabeta(g, s, { time = 0.02, depth = 2 }) else m = ms[math.random(#ms)] end
        if s.b[m[1]] ~= 0 then ok = false end
        local f = false
        for _, x in ipairs(ms) do if x[1] == m[1] then f = true end end
        if not f then ok = false end
        local before = Y.makes(s.b, m[1], s.turn)
        local p = s.turn
        s = Y.play(s, m)
        if before == 4 and s.res ~= p then ok = false end
        if before == 3 and s.res ~= 3 - p then ok = false end
    end
end
check(ok and ended == 200, "200 games (6 AI vs AI): only empty cells, wins and losses as made, all end")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
