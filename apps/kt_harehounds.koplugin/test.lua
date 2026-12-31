-- Hare and Hounds rules: the 11-point board, hounds never step left, the hare escapes by getting past
-- every hound, 10 vertical hound moves in a row lose, a trapped hare loses; a full solve of the
-- start gives the known result (the hounds, moving first, win); AI and random games.
-- Run: luajit apps/kt_harehounds.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_harehounds.koplugin/app.lua",
    { "D", "moves", "play", "over", "eval", "newState", "P", "ADJ", "id" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local P, ADJ = E.P, E.ADJ

-- board: 11 points, 26 links counted from both ends (ends to 3 points each, 3x3 grid 12, centre diagonals 4)
do
    local links, sym = 0, true
    for i = 1, 11 do
        links = links + #ADJ[i]
        for _, j in ipairs(ADJ[i]) do
            local back = false
            for _, k in ipairs(ADJ[j]) do if k == i then back = true end end
            if not back then sym = false end
        end
    end
    check(#P == 11 and links == 2 * 22 and sym, "11 points, 22 two-way lines, got " .. links / 2)
    check(#ADJ[E.id(2, 1)] == 8 and #ADJ[E.id(1, 1)] == 4 and #ADJ[E.id(2, 0)] == 3, "centre 8 lines, left-middle 4, top-middle 3")
end
-- hounds never move left; the hare goes anywhere
do
    local s = E.newState()
    for _, m in ipairs(E.moves(s)) do check(P[m[3]][1] >= P[m[2]][1], "hound move doesn't go left") end
    local t = { hounds = { E.id(2, 0), E.id(2, 2), E.id(3, 1) }, hare = E.id(2, 1), turn = 2, ply = 0, stall = 0 }
    local left = false
    for _, m in ipairs(E.moves(t)) do if P[m[3]][1] < P[m[2]][1] then left = true end end
    check(left, "the hare may step left")
end
-- results
do
    local esc = { hounds = { E.id(2, 0), E.id(2, 1), E.id(2, 2) }, hare = E.id(1, 1), turn = 1, ply = 0, stall = 0 }
    check(E.over(esc) == 2, "hare further left than all hounds: hare wins")
    local level = { hounds = { E.id(1, 0), E.id(2, 1), E.id(2, 2) }, hare = E.id(1, 1), turn = 1, ply = 0, stall = 0 }
    check(E.over(level) == nil, "hare level with a hound hasn't escaped")
    local trap = { hounds = { E.id(3, 0), E.id(3, 1), E.id(3, 2) }, hare = 11, turn = 2, ply = 0, stall = 0 }
    check(#E.moves(trap) == 0 and E.over(trap) == nil, "hare on the right end with all three hounds in front: trapped (loses)")
    local st = { hounds = { E.id(1, 0), E.id(2, 0), E.id(3, 1) }, hare = 11, turn = 1, ply = 0, stall = 9 }
    local vert, fwd
    for _, m in ipairs(E.moves(st)) do
        if P[m[3]][1] == P[m[2]][1] then vert = vert or m else fwd = fwd or m end
    end
    check(E.over(E.play(st, vert)) == 2, "the 10th vertical hound move in a row: hare wins")
    check(E.play(st, fwd).stall == 0, "a forward hound move resets the count")
end
-- full solve (the game is finite: hounds only go right or stall): the hounds win from the start
do
    local memo = {}
    local function key(s)
        local h = { s.hounds[1], s.hounds[2], s.hounds[3] }
        table.sort(h)
        return table.concat(h, ",") .. "|" .. s.hare .. "|" .. s.turn .. "|" .. s.stall
    end
    local function solve(s)
        local k = key(s)
        if memo[k] then return memo[k] end
        local r = E.over({ hounds = s.hounds, hare = s.hare, turn = s.turn, ply = 0, stall = s.stall })
        if not r then
            local ms = E.moves(s)
            r = 3 - s.turn
            for _, m in ipairs(ms) do if solve(E.play(s, m)) == s.turn then r = s.turn break end end
        end
        memo[k] = r
        return r
    end
    check(solve(E.newState()) == 1, "with perfect play the hounds win (the known result)")
end
-- AI and random games
local function same(a, b) return a[2] == b[2] and a[3] == b[3] end
math.randomseed(17)
local g = { moves = E.moves, play = E.play, over = E.over, eval = E.eval }
local ok, ended, houndWins, aiWins = true, 0, 0, 0
for gi = 1, 60 do
    local s = E.newState()
    for _ = 1, 130 do
        local r = E.over(s)
        local ms = E.moves(s)
        if r or #ms == 0 then ended = ended + 1; if not r and s.turn == 2 then houndWins = houndWins + 1; if gi <= 20 then aiWins = aiWins + 1 end end break end
        local m
        if gi <= 20 and s.turn == 1 then m = E.D.alphabeta(g, s, { time = 0.05, depth = 40 }) else m = ms[math.random(#ms)] end
        local f = false
        for _, x in ipairs(ms) do if same(x, m) then f = true end end
        if not f then ok = false end
        s = E.play(s, m)
    end
end
check(ok and ended == 60, string.format("60 games (20 with AI hounds): legal moves only, all end (%d hound wins)", houndWins))
check(aiWins >= 18, "the AI hounds trap a random hare (" .. aiWins .. " of 20)")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
