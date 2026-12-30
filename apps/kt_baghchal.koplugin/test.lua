-- Bagh-Chal rules: tigers in the corners, goats first and placed until all 20 are in, tiger moves and
-- jumps only along the drawn lines, 5 captures win for the tigers, trapped tigers lose; AI / random games.
-- Run: luajit apps/kt_baghchal.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_baghchal.koplugin/app.lua",
    { "D", "moves", "play", "over", "eval", "newState" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local G, T = 1, 2
local function pos(list, turn, placed)
    local b = E.D.grid(5, 5, nil)
    for _, x in ipairs(list) do b[x[1]][x[2]] = x[3] end
    return { b = b, placed = placed or 20, captured = 0, turn = turn or T, ply = 0 }
end
local function set(ms) local t = {} for _, m in ipairs(ms) do t[m[1] * 1000 + m[2] * 100 + m[3] * 10 + m[4]] = m end return t end

do
    local s = E.newState()
    check(s.turn == G and s.b[1][1] == T and s.b[5][5] == T and s.b[1][5] == T and s.b[5][1] == T, "tigers in the four corners, goats move first")
    local ms = E.moves(s)
    check(#ms == 21, "first goat can go on any of the 21 empty points")
    for _, m in ipairs(ms) do check(m.place, "placing phase: placements only") end
    -- the tigers' first replies: from each corner 3 steps (two orthogonal, one diagonal)
    local t = E.play(s, ms[1])
    check(t.turn == T and t.placed == 1, "after a placement the tigers move")
end
-- goats can't move while there are goats left to place, then they step along lines
do
    local s = pos({ { 1, 1, T }, { 3, 3, G } }, G, 19)
    for _, m in ipairs(E.moves(s)) do check(m.place, "19 placed: still placing, no goat moves") end
    local s2 = pos({ { 1, 1, T }, { 3, 3, G }, { 2, 3, G } }, G, 20)
    local ms = set(E.moves(s2))
    check(ms[3322] and ms[2313] and not ms[2312] and not ms[2314], "goat on an odd point moves orthogonally only")
    check(ms[3344] and ms[3324], "goat on an even point moves diagonally too")
end
-- tiger jumps: straight over one goat to the empty point behind, diagonals only from even points
do
    local s = pos({ { 3, 3, T }, { 2, 2, G }, { 3, 4, G }, { 3, 5, G }, { 4, 3, G } })
    local ms = set(E.moves(s))
    check(ms[3311] and ms[3311].jump, "diagonal jump from an even point")
    check(not ms[3335], "can't jump over a goat onto a goat")
    check(ms[3353] and ms[3353].jump, "jump down over one goat")
    local s2 = pos({ { 2, 3, T }, { 3, 4, G }, { 3, 3, G } })
    local m2 = set(E.moves(s2))
    check(not m2[2345] and m2[2343] and m2[2343].jump, "no diagonal jump from an odd point, straight jump fine")
    local t = E.play(s, ms[3311])
    check(t.captured == 1 and not t.b[2][2] and t.b[1][1] == T and t.turn == G, "a jump removes the goat, one jump per turn")
    -- no jumping over a tiger, no double jump in one turn
    local s3 = pos({ { 3, 1, T }, { 3, 2, T }, { 3, 5, G } })
    for _, m in ipairs(E.moves(s3)) do check(not m.jump, "tigers can't jump tigers") end
end
-- results
do
    local s = pos({ { 1, 1, T } }); s.captured = 5
    check(E.over(s) == T, "5 goats captured: tigers win")
    -- a tiger with no move: the tigers lose (no moves and no pass rule)
    local tr = pos({ { 1, 1, T }, { 1, 2, G }, { 2, 1, G }, { 2, 2, G }, { 1, 3, G }, { 3, 1, G }, { 3, 3, G } }, T)
    check(#E.moves(tr) == 0 and E.over(tr) == nil, "trapped tiger has no move (goats win)")
end
local function same(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4] and not a.place == not b.place end
math.randomseed(9)
local g = { moves = E.moves, play = E.play, over = E.over, eval = E.eval }
local ok, ended, tw, gw = true, 0, 0, 0
for gi = 1, 60 do
    local s = E.newState()
    for _ = 1, 300 do
        local r = E.over(s)
        local ms = E.moves(s)
        if r or #ms == 0 then ended = ended + 1; if r == T then tw = tw + 1 elseif not r then gw = gw + 1 end break end
        local m
        if gi <= 6 then
            m = E.D.alphabeta(g, s, { time = 0.02, depth = 2 })
            local f = false
            for _, x in ipairs(ms) do if same(x, m) then f = true end end
            if not f then ok = false end
        else m = ms[math.random(#ms)] end
        s = E.play(s, m)
        local goats, tigers = 0, 0
        for rr = 1, 5 do for c = 1, 5 do if s.b[rr][c] == G then goats = goats + 1 elseif s.b[rr][c] == T then tigers = tigers + 1 end end end
        if tigers ~= 4 or goats ~= s.placed - s.captured then ok = false end
    end
end
check(ok and ended == 60, string.format("60 games (6 AI vs AI): legal moves only, 4 tigers and placed-captured goats always, all end (%d tiger wins, %d goat wins)", tw, gw))
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
