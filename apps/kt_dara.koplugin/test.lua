-- Dara rules: 5x6 board, 12 drops each with no three while dropping, steps, exactly three takes any
-- enemy piece, four or more can't be made, two pieces left loses; AI and random games.
-- Run: luajit apps/kt_dara.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local R = dofile("apps/kt_dara.koplugin/rules.lua")
local D = require("ktduel")
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function pos(list, turn, hand)
    local s = R.new()
    s.hand = hand or { 0, 0 }
    s.n = { 0, 0 }
    for _, x in ipairs(list) do s.b[x[1]][x[2]] = x[3]; s.n[x[3]] = s.n[x[3]] + 1 end
    s.turn = turn or 1
    return s
end
do
    local s = R.new()
    check(#R.moves(s) == 30 and s.hand[1] == 12 and s.hand[2] == 12, "30 empty squares, 12 in hand each")
    -- no three while dropping
    local d = pos({ { 1, 1, 1 }, { 1, 2, 1 }, { 3, 1, 1 }, { 4, 1, 1 } }, 1, { 8, 8 })
    for _, m in ipairs(R.moves(d)) do
        check(not (m[1] == 1 and m[2] == 3) and not (m[1] == 2 and m[2] == 1) and not (m[1] == 5 and m[2] == 1), "no drop making three")
        check(m.drop and not m.take, "drops never take")
    end
end
-- moving: exactly three takes, a choice of any enemy piece
do
    local s = pos({ { 1, 1, 1 }, { 1, 2, 1 }, { 2, 3, 1 }, { 5, 5, 2 }, { 5, 6, 2 }, { 4, 6, 2 } })
    local takes, plain = 0, 0
    for _, m in ipairs(R.moves(s)) do
        if m[1] == 2 and m[2] == 3 and m[3] == 1 and m[4] == 3 then
            if m.take then takes = takes + 1 else plain = plain + 1 end
        end
    end
    check(takes == 3 and plain == 0, "stepping into a three: one move per enemy piece to take")
    -- four can't be made
    local s4 = pos({ { 1, 1, 1 }, { 1, 2, 1 }, { 1, 3, 1 }, { 2, 4, 1 }, { 5, 5, 2 }, { 5, 6, 2 }, { 4, 4, 2 } })
    for _, m in ipairs(R.moves(s4)) do check(not (m[1] == 2 and m[3] == 1 and m[4] == 4), "no move making four in a row") end
    -- diagonals don't count
    local sd = pos({ { 1, 1, 1 }, { 2, 2, 1 }, { 4, 3, 1 }, { 5, 5, 2 }, { 5, 6, 2 }, { 4, 6, 2 } })
    for _, m in ipairs(R.moves(sd)) do if m[3] == 3 and m[4] == 3 then check(not m.take, "a diagonal line takes nothing") end end
    -- the take really removes the piece, and two left loses
    local s3 = pos({ { 1, 1, 1 }, { 1, 2, 1 }, { 2, 3, 1 }, { 5, 5, 2 }, { 5, 6, 2 }, { 4, 6, 2 } })
    for _, m in ipairs(R.moves(s3)) do
        if m.take and m.take[1] == 5 and m.take[2] == 5 then
            local t = R.play(s3, m)
            check(t.b[5][5] == 0 and t.n[2] == 2 and R.over(t) == 1, "taking down to two pieces wins")
        end
    end
    -- stuck: no moves loses (D's default rule); not over while dropping
    check(R.over(pos({ { 1, 1, 1 } }, 1, { 3, 3 })) == nil, "nothing ends during the drop phase")
end
-- games
math.randomseed(16)
local g = { moves = R.moves, play = R.play, over = R.over, eval = R.eval }
local function same(a, b)
    if (a.take == nil) ~= (b.take == nil) then return false end
    if a.take and (a.take[1] ~= b.take[1] or a.take[2] ~= b.take[2]) then return false end
    return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4] and not a.drop == not b.drop
end
local ok, ended = true, 0
for gi = 1, 100 do
    local s = R.new()
    for _ = 1, 1000 do
        local r = R.over(s)
        local ms = R.moves(s)
        if r or #ms == 0 then ended = ended + 1 break end
        local m
        if gi <= 6 then m = D.alphabeta(g, s, { time = 0.02, depth = 2 }) else m = ms[math.random(#ms)] end
        local f = false
        for _, x in ipairs(ms) do if same(x, m) then f = true end end
        if not f then ok = false end
        s = R.play(s, m)
        local c = { [0] = 0, 0, 0 }
        for rr = 1, 5 do for cc = 1, 6 do c[s.b[rr][cc]] = c[s.b[rr][cc]] + 1 end end
        if c[1] ~= s.n[1] - s.hand[1] or c[2] ~= s.n[2] - s.hand[2] then ok = false end
        for rr = 1, 5 do for cc = 1, 6 do
            -- no line of four or more ever stands on the board
            local v = s.b[rr][cc]
            if v ~= 0 and cc <= 3 and s.b[rr][cc + 1] == v and s.b[rr][cc + 2] == v and s.b[rr][cc + 3] == v then ok = false end
            if v ~= 0 and rr <= 2 and s.b[rr + 1][cc] == v and s.b[rr + 2][cc] == v and s.b[rr + 3][cc] == v then ok = false end
        end end
    end
end
check(ok and ended == 100, "100 games (6 AI vs AI): legal moves, counts right, never four in a row, all end")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
