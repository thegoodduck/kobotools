-- Makruk rules: perft from the start position (23, 529, 12012, 273026, the counts Fairy-Stockfish
-- gives for makruk), pawn promotion on the sixth row, Khon steps, draws, AI / random games.
-- Run: luajit apps/kt_makruk.koplugin/test.lua   (KT_PERFT_DEEP=1 adds depth 5 = 6223994)
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_makruk.koplugin/app.lua",
    { "D", "moves", "play", "newState", "over", "eval", "inCheck" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

local function perft(s, d)
    local ms = E.moves(s)
    if d == 1 then return #ms end
    local t = 0
    for _, m in ipairs(ms) do t = t + perft(E.play(s, m), d - 1) end
    return t
end
local PERFT = { 23, 529, 12012, 273026, 6223994 }
local deep = os.getenv("KT_PERFT_DEEP") == "1" and 5 or 4
for d = 1, deep do
    local p = perft(E.newState(), d)
    check(p == PERFT[d], string.format("perft %d = %d (want %d)", d, p, PERFT[d]))
end

-- piece = side * 10 + kind (1 Khun, 2 Met, 3 Khon, 4 Ma, 5 Ruea, 6 Bia, 7 promoted Met); row 1 is the top
local function pos(list, turn)
    local b = E.D.grid(8, 8, nil)
    for _, x in ipairs(list) do b[x[1]][x[2]] = x[3] end
    return { b = b, turn = turn or 1, ply = 0, quiet = 0 }
end
local function from(s, r, c)
    local t = {}
    for _, m in ipairs(E.moves(s)) do if m[1] == r and m[2] == c then t[#t + 1] = m end end
    return t
end
-- a white pawn reaching row 3 (the sixth rank) becomes a Met and then moves diagonally only
do
    local s = pos({ { 8, 4, 11 }, { 1, 5, 21 }, { 4, 3, 16 } }, 1)
    local ms = from(s, 4, 3)
    check(#ms == 1 and ms[1].promo and ms[1][3] == 3, "pawn stepping onto the sixth rank promotes")
    local t = E.play(s, ms[1])
    check(t.b[3][3] == 17, "it becomes a promoted Met")
    t.turn = 1
    local mm = from(t, 3, 3)
    check(#mm == 4, "promoted Met: four diagonal steps, got " .. #mm)
    local s2 = pos({ { 8, 4, 11 }, { 1, 5, 21 }, { 5, 3, 16 } }, 1)
    local m2 = from(s2, 5, 3)
    check(#m2 == 1 and not m2[1].promo, "pawn on the fifth rank does not promote yet")
end
-- pawns never double-step, capture diagonally forward only
do
    local s = E.newState()
    for _, m in ipairs(E.moves(s)) do
        if E.newState().b[m[1]][m[2]] == 16 then check(m[3] == 5 and m[4] == m[2], "pawn: single step straight from the start") end
    end
    local s2 = pos({ { 8, 4, 11 }, { 1, 5, 21 }, { 5, 3, 16 }, { 4, 3, 26 }, { 4, 4, 26 } }, 1)
    local ms = from(s2, 5, 3)
    check(#ms == 1 and ms[1][4] == 4, "blocked pawn may only capture diagonally forward")
end
-- Khon: four diagonals and straight forward (5 squares on an empty board)
do
    local s = pos({ { 8, 4, 11 }, { 1, 5, 21 }, { 5, 5, 13 } }, 1)
    local ms = from(s, 5, 5)
    local fw, back = false, false
    for _, m in ipairs(ms) do if m[3] == 4 and m[4] == 5 then fw = true end if m[3] == 6 and m[4] == 5 then back = true end end
    check(#ms == 5 and fw and not back, "Khon: 5 steps, forward yes, straight back no")
    -- black Khon moves down the board
    local s2 = pos({ { 8, 4, 11 }, { 1, 5, 21 }, { 5, 5, 23 } }, 2)
    local fw2 = false
    for _, m in ipairs(from(s2, 5, 5)) do if m[3] == 6 and m[4] == 5 then fw2 = true end end
    check(fw2, "black Khon steps forward towards row 8")
end
-- draws: bare kings, stalemate; a mate is a loss
do
    check(E.over(pos({ { 8, 4, 11 }, { 1, 5, 21 } }, 1)) == 0, "bare kings draw")
    -- black Khun a8, white Khun b6 and Met c7: black has no move and is not in check
    local st = pos({ { 1, 1, 21 }, { 3, 2, 11 }, { 2, 3, 12 } }, 2)
    check(#E.moves(st) == 0 and not E.inCheck(st.b, 2) and E.over(st) == 0, "stalemate is a draw")
    -- add a white Ruea on a1 giving check: now it is mate, not a draw
    local mt = pos({ { 1, 1, 21 }, { 3, 2, 11 }, { 2, 3, 12 }, { 8, 1, 15 } }, 2)
    check(#E.moves(mt) == 0 and E.inCheck(mt.b, 2) and E.over(mt) == nil, "checkmate is not a draw (the side to move loses)")
    local q = pos({ { 8, 4, 11 }, { 1, 5, 21 }, { 7, 1, 16 } }, 1)
    q.quiet = 128
    check(E.over(q) == 0, "64 moves each without a capture or pawn move: draw")
end
local function same(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4] end
math.randomseed(3)
local g = { moves = E.moves, play = E.play, over = E.over, eval = E.eval }
local ok, games, ended = true, 0, 0
for gi = 1, 40 do
    local s = E.newState()
    for _ = 1, 401 do
        if E.over(s) then ended = ended + 1 break end
        local ms = E.moves(s)
        if #ms == 0 then ended = ended + 1 break end
        local m
        if gi <= 3 and s.turn == 2 then
            m = E.D.alphabeta(g, s, { time = 0.02, depth = 2 })
            local f = false
            for _, x in ipairs(ms) do if same(x, m) then f = true end end
            if not f then ok = false end
        else m = ms[math.random(#ms)] end
        local p = s.turn
        s = E.play(s, m)
        if E.inCheck(s.b, p) then ok = false end
    end
    games = games + 1
end
check(ok and games == 40 and ended == 40, "40 games (3 against the AI): legal moves only, every game ends")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
