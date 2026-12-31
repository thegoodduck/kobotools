-- Shogi rules: perft from the start position against the published counts, drops (nifu, no
-- pawn-drop mate, dead squares), forced promotion, and AI / random games that only make legal moves.
-- Run: luajit apps/kt_shogi.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_shogi.koplugin/app.lua",
    { "D", "moves", "play", "newState", "over", "eval", "inCheck", "attacked", "emptyHand" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

local function perft(s, d)
    local ms = E.moves(s)
    if d == 1 then return #ms end
    local t = 0
    for _, m in ipairs(ms) do t = t + perft(E.play(s, m), d - 1) end
    return t
end
local PERFT = { 30, 900, 25470, 719731 }
local deep = 4
for d = 1, deep do
    local p = perft(E.newState(), d)
    check(p == PERFT[d], string.format("perft %d = %d (want %d)", d, p, PERFT[d]))
end

-- empty position helpers: piece = side * 20 + kind (1 K, 2 R, 3 B, 4 G, 5 S, 6 N, 7 L, 8 P)
local function pos(list, turn, hand1, hand2)
    local b = E.D.grid(9, 9, nil)
    for _, x in ipairs(list) do b[x[1]][x[2]] = x[3] end
    local h1, h2 = E.emptyHand(), E.emptyHand()
    for k, v in pairs(hand1 or {}) do h1[k] = v end
    for k, v in pairs(hand2 or {}) do h2[k] = v end
    return { b = b, hand = { h1, h2 }, turn = turn or 1, ply = 0 }
end
local function drops(s, k)
    local t = {}
    for _, m in ipairs(E.moves(s)) do if m.drop == k then t[m[3] * 10 + m[4]] = true end end
    return t
end
local function count(t) local c = 0 for _ in pairs(t) do c = c + 1 end return c end

-- nifu: no pawn drop in a file that already holds an unpromoted pawn of yours; a promoted one is fine
do
    local s = pos({ { 9, 5, 21 }, { 1, 5, 41 }, { 7, 3, 28 }, { 6, 4, 36 } }, 1, { [8] = 1 })
    local d = drops(s, 8)
    local inFile3, inFile4 = false, false
    for k in pairs(d) do if k % 10 == 3 then inFile3 = true end if k % 10 == 4 then inFile4 = true end end
    check(not inFile3, "no second pawn dropped in a file with an own pawn")
    check(inFile4, "a pawn can be dropped in a file whose only pawn is promoted")
    for k in pairs(d) do check(math.floor(k / 10) ~= 1, "no pawn dropped on the last row") end
end
-- knights can't be dropped on the last two rows, lances on the last
do
    local s = pos({ { 9, 5, 21 }, { 1, 1, 41 } }, 1, { [6] = 1, [7] = 1 })
    for k in pairs(drops(s, 6)) do check(math.floor(k / 10) >= 3, "knight drop on row " .. math.floor(k / 10)) end
    for k in pairs(drops(s, 7)) do check(math.floor(k / 10) >= 2, "lance drop on row " .. math.floor(k / 10)) end
    check(count(drops(s, 6)) == 62 and count(drops(s, 7)) == 71, "knight drops on rows 3-9 (62), lance on rows 2-9 (71)")
end
-- uchifuzume: a pawn drop that checkmates is not allowed, a pawn drop check that isn't mate is
do
    -- Gote king in the corner 1,1; Sente gold on 3,2 guards 2,1 and 2,2; pawn drop on 2,1 would mate
    local s = pos({ { 1, 1, 41 }, { 3, 2, 24 }, { 1, 2, 47 + 0 }, { 9, 9, 21 } }, 1, { [8] = 1 })
    -- 1,2 is Gote's own lance blocking the king's escape
    local d = drops(s, 8)
    check(not d[21], "no pawn-drop checkmate (uchifuzume)")
    -- if the king can take the pawn, the drop is fine
    local s2 = pos({ { 1, 1, 41 }, { 1, 2, 47 }, { 9, 9, 21 } }, 1, { [8] = 1 })
    check(drops(s2, 8)[21], "pawn-drop check that the king can answer is allowed")
    -- a checkmate by a moved pawn is fine
    local s3 = pos({ { 1, 1, 41 }, { 3, 2, 24 }, { 1, 2, 47 }, { 3, 1, 28 }, { 9, 9, 21 } }, 1)
    local mate = false
    for _, m in ipairs(E.moves(s3)) do
        if not m.drop and m[1] == 3 and m[2] == 1 and m[3] == 2 and not m.pro then
            mate = #E.moves(E.play(s3, m)) == 0
        end
    end
    check(mate, "pushing a pawn to give mate is allowed and ends the game")
end
-- forced promotion: a pawn reaching the last row must promote; a knight on row 1 or 2 too
do
    local s = pos({ { 2, 5, 28 }, { 4, 3, 26 }, { 9, 9, 21 }, { 1, 9, 41 } }, 1)
    local pawnStay, pawnPro, kn = false, false, {}
    for _, m in ipairs(E.moves(s)) do
        if m[1] == 2 and m[2] == 5 then if m.pro then pawnPro = true else pawnStay = true end end
        if m[1] == 4 and m[2] == 3 then kn[#kn + 1] = m end
    end
    check(pawnPro and not pawnStay, "a pawn reaching the last row must promote")
    check(#kn == 2, "a knight reaching row 2 must promote (2 moves, both promote), got " .. #kn)
    for _, m in ipairs(kn) do check(m.pro, "knight move into row 2 promotes") end
    -- optional promotion in row 3 for a silver: both choices
    local s2 = pos({ { 4, 5, 25 }, { 9, 9, 21 }, { 1, 1, 41 } }, 1)
    local pro, stay = 0, 0
    for _, m in ipairs(E.moves(s2)) do if m[1] == 4 and m[3] == 3 then if m.pro then pro = pro + 1 else stay = stay + 1 end end end
    check(pro == 3 and stay == 3, "silver entering the zone may promote or not (3 + 3)")
    -- moving out of the zone also allows promotion
    local s3 = pos({ { 3, 5, 25 }, { 9, 9, 21 }, { 1, 1, 41 } }, 1)
    local outPro = false
    for _, m in ipairs(E.moves(s3)) do if m[1] == 3 and m[3] == 4 and m.pro then outPro = true end end
    check(outPro, "a silver leaving the zone may promote")
end
-- a captured promoted piece goes to the hand unpromoted
do
    local s = pos({ { 5, 5, 22 }, { 5, 8, 50 }, { 9, 9, 21 }, { 1, 1, 41 } }, 1)
    for _, m in ipairs(E.moves(s)) do
        if m[1] == 5 and m[2] == 5 and m[3] == 5 and m[4] == 8 and not m.pro then
            local t = E.play(s, m)
            check(t.hand[1][2] == 1 and t.b[5][8] == 22, "taking a dragon puts a rook in the hand")
        end
    end
end
-- pinned piece can't move off the line; king can't step into check
do
    local s = pos({ { 9, 5, 21 }, { 7, 5, 24 }, { 1, 5, 42 }, { 1, 1, 41 } }, 1)
    for _, m in ipairs(E.moves(s)) do
        if m[1] == 7 and m[2] == 5 then check(m[4] == 5, "pinned gold stays on the rook's file") end
        local t = E.play(s, m)
        check(not E.inCheck(t.b, 1), "no move leaves Sente's king in check")
    end
end

-- random games and the AI: every move made comes from the legal list, nobody's own king in check after it
local function same(a, b)
    return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4] and a.drop == b.drop and not a.pro == not b.pro
end
math.randomseed(7)
local g = { moves = E.moves, play = E.play, over = E.over, eval = E.eval }
local okRand, games = true, 0
for gi = 1, 30 do
    local s = E.newState()
    for _ = 1, 400 do
        if E.over(s) then break end
        local ms = E.moves(s)
        if #ms == 0 then break end
        local m
        if gi <= 3 and s.turn == 2 then
            m = E.D.alphabeta(g, s, { time = 0.02, depth = 2 })
            local found = false
            for _, x in ipairs(ms) do if same(x, m) then found = true end end
            if not found then okRand = false end
        else m = ms[math.random(#ms)] end
        local p = s.turn
        s = E.play(s, m)
        if E.inCheck(s.b, p) then okRand = false end
        local tot = 0
        for r = 1, 9 do for c = 1, 9 do if s.b[r][c] then tot = tot + 1 end end end
        for q = 1, 2 do for k = 2, 8 do tot = tot + s.hand[q][k] end end
        if tot ~= 40 then okRand = false end
    end
    games = games + 1
end
check(okRand and games == 30, "30 games (3 against the AI): legal moves only, 40 pieces always")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
