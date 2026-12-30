-- Ataxx rules: perft from the standard 7x7 start (16, 256, 6460, 155888, 4752668: the published
-- counts, a clone to a square counted once), cloning and jumping, flips, passes, game end, AI games.
-- Run: luajit apps/kt_ataxx.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_ataxx.koplugin/app.lua",
    { "D", "moves", "play", "pass", "over", "eval", "newState", "counts" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

local function perft(s, d)
    if E.over(s) then return 0 end
    local ms = E.moves(s)
    if #ms == 0 then if d == 1 then return 1 end return perft(E.pass(s), d - 1) end
    if d == 1 then return #ms end
    local t = 0
    for _, m in ipairs(ms) do t = t + perft(E.play(s, m), d - 1) end
    return t
end
local PERFT = { 16, 256, 6460, 155888, 4752668 }
for d = 1, 5 do
    local p = perft(E.newState({ layout = "open" }), d)
    check(p == PERFT[d], string.format("perft %d = %d (want %d)", d, p, PERFT[d]))
end
local function pos(list, turn)
    local b = E.D.grid(7, 7, 0)
    for _, x in ipairs(list) do b[x[1]][x[2]] = x[3] end
    return { b = b, turn = turn or 1, ply = 0, passes = 0, flipped = {} }
end
-- clone keeps the piece, jump moves it; all eight neighbours of the target flip
do
    local s = pos({ { 4, 4, 1 }, { 3, 6, 2 }, { 4, 6, 2 }, { 5, 6, 2 }, { 1, 1, 2 } })
    local clone, jump
    for _, m in ipairs(E.moves(s)) do
        if m[3] == 4 and m[4] == 5 then clone = m end
        if m[3] == 4 and m[4] == 2 then jump = m end
    end
    local t = E.play(s, clone)
    local c = E.counts(t.b)
    check(t.b[4][4] == 1 and c[1] == 5 and c[2] == 1, "clone next to three red pieces: 5 blue, 1 red")
    local u = E.play(s, jump)
    check(u.b[4][4] == 0 and u.b[4][2] == 1 and E.counts(u.b)[1] == 1, "jump leaves the old square empty")
end
-- pass when stuck; game ends on a full board, when one side is wiped out, or after two passes
do
    local s = pos({ { 1, 1, 1 }, { 7, 7, 2 } })
    for r = 1, 3 do for c = 1, 3 do if s.b[r][c] == 0 then s.b[r][c] = 9 end end end
    s.b[1][1] = 1
    for r = 1, 3 do for c = 1, 3 do if not (r == 1 and c == 1) then s.b[r][c] = 9 end end end
    -- blue is walled in by blocks, red can still move
    check(#E.moves(s) == 0 and E.over(s) == nil, "walled-in blue has no move, the game goes on")
    local t = E.pass(s)
    check(t.turn == 2 and t.passes == 1 and E.over(t) == nil, "blue passes")
    check(E.over(pos({ { 1, 1, 1 } })) == 1, "red wiped out: blue wins")
    local full = pos({})
    for r = 1, 7 do for c = 1, 7 do full.b[r][c] = (r + c) % 2 == 0 and 1 or 2 end end
    check(E.over(full) == 1, "full board: more pieces wins (25-24)")
    local twice = pos({ { 1, 1, 1 }, { 7, 7, 2 } }); twice.passes = 2
    check(E.over(twice) == 0, "two passes in a row with equal pieces: draw")
    -- 50 moves each with only jumps: draw; a clone resets the count
    local q = pos({ { 1, 1, 1 }, { 7, 7, 2 }, { 7, 6, 2 } }); q.quiet = 99
    local jmp, cln
    for _, m in ipairs(E.moves(q)) do if m.jump then jmp = jmp or m else cln = cln or m end end
    check(E.over(q) == nil and E.over(E.play(q, jmp)) == 0, "the 100th half-move without a clone draws")
    check(E.play(q, cln).quiet == 0, "a clone resets the 50-move count")
    check(E.pass(q).quiet == 100, "a pass counts towards it")
end
-- every layout is symmetric: both sides start with the same number of moves
for _, l in ipairs({ "open", "cross", "pillars", "wall" }) do
    local s = E.newState({ layout = l })
    local a = #E.moves(s); s.turn = 2
    check(a == #E.moves(s) and a > 0, l .. ": both sides have " .. a .. " first moves")
end
local function same(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4] and not a.jump == not b.jump end
math.randomseed(6)
local g = { moves = E.moves, play = E.play, pass = E.pass, over = E.over, eval = E.eval }
local ok, ended, longest = true, 0, 0
for gi = 1, 40 do
    local s = E.newState({ layout = ({ "open", "cross", "pillars", "wall" })[gi % 4 + 1] })
    for ply = 1, 2000 do
        if E.over(s) then ended = ended + 1; longest = math.max(longest, ply) break end
        local ms = E.moves(s)
        if #ms == 0 then s = E.pass(s)
        else
            local m
            if gi <= 4 then
                m = E.D.alphabeta(g, s, { time = 0.02, depth = 2 })
                local f = false
                for _, x in ipairs(ms) do if same(x, m) then f = true end end
                if not f then ok = false end
            else m = ms[math.random(#ms)] end
            s = E.play(s, m)
        end
        local c, e = E.counts(s.b)
        local blocks = 0
        for r = 1, 7 do for cc = 1, 7 do if s.b[r][cc] == 9 then blocks = blocks + 1 end end end
        if c[1] + c[2] + e + blocks ~= 49 then ok = false end
    end
end
check(ok and ended == 40, string.format("40 games (4 AI vs AI): legal moves only, all end (longest %d plies)", longest))
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
