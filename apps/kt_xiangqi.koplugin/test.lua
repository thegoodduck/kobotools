-- Xiangqi rules: perft from the start position against the published counts, flying general,
-- horse and elephant blocks, cannon screens, soldiers after the river, and AI / random games.
-- Run: luajit apps/kt_xiangqi.koplugin/test.lua   (KT_PERFT_DEEP=1 adds depth 4)
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_xiangqi.koplugin/app.lua",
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
local PERFT = { 44, 1920, 79666, 3290240 }
local deep = os.getenv("KT_PERFT_DEEP") == "1" and 4 or 3
for d = 1, deep do
    local p = perft(E.newState(), d)
    check(p == PERFT[d], string.format("perft %d = %d (want %d)", d, p, PERFT[d]))
end

-- piece = side * 10 + kind (1 K, 2 A, 3 E, 4 H, 5 R, 6 C, 7 P); Red = 1 at the bottom (rows 8-10 palace)
local function pos(list, turn)
    local b = E.D.grid(10, 9, nil)
    for _, x in ipairs(list) do b[x[1]][x[2]] = x[3] end
    return { b = b, turn = turn or 1, ply = 0 }
end
local function from(s, r, c)
    local t = {}
    for _, m in ipairs(E.moves(s)) do if m[1] == r and m[2] == c then t[m[3] * 10 + m[4]] = true end end
    return t
end
local function count(t) local k = 0 for _ in pairs(t) do k = k + 1 end return k end

-- flying general: a king may not step onto an open file facing the other king
do
    local s = pos({ { 10, 5, 11 }, { 1, 4, 21 } }, 1)
    local t = from(s, 10, 5)
    check(not t[104], "red general can't step onto the black general's open file")
    check(t[95] and t[106], "other general steps are fine")
    -- a piece between the generals is pinned to the file
    local s2 = pos({ { 10, 5, 11 }, { 1, 5, 21 }, { 5, 5, 15 } }, 1)
    for k in pairs(from(s2, 5, 5)) do check(k % 10 == 5, "rook between the generals stays on the file") end
end
-- horse leg and elephant eye
do
    local s = pos({ { 10, 5, 11 }, { 1, 4, 21 }, { 5, 5, 14 }, { 4, 5, 17 } }, 1)
    local t = from(s, 5, 5)
    check(count(t) == 6 and not t[34] and not t[36], "horse with a blocked leg upwards has 6 moves")
    local s2 = pos({ { 10, 5, 11 }, { 1, 4, 21 }, { 8, 3, 13 }, { 7, 4, 17 } }, 1)
    local t2 = from(s2, 8, 3)
    check(t2[61] and not t2[65] and t2[101] and count(t2) == 2, "elephant blocked only through its eye (own general on the fourth point)")
    local s3 = pos({ { 10, 5, 11 }, { 1, 4, 21 }, { 6, 3, 13 } }, 1)
    local t3 = from(s3, 6, 3)
    check(not t3[41] and not t3[45] and t3[81] and t3[85], "elephant can't cross the river")
end
-- cannon: moves like a rook, captures only over exactly one screen
do
    local s = pos({ { 10, 5, 11 }, { 1, 4, 21 }, { 8, 2, 16 }, { 5, 2, 17 }, { 3, 2, 27 }, { 2, 2, 24 } }, 1)
    local t = from(s, 8, 2)
    check(t[32] and not t[52] and not t[22] and not t[42] and t[62] and t[72], "cannon jumps one screen to capture, can't move past")
end
-- soldiers: forward only before the river, sideways too after, never back
do
    local s = pos({ { 10, 5, 11 }, { 1, 4, 21 }, { 7, 1, 17 }, { 5, 7, 17 } }, 1)
    local a, b = from(s, 7, 1), from(s, 5, 7)
    check(count(a) == 1 and a[61], "red soldier before the river: forward only")
    check(count(b) == 3 and b[47] and b[56] and b[58], "red soldier across the river: forward and sideways")
end
-- check by a cannon is real: the king must answer it
do
    local s = pos({ { 10, 5, 11 }, { 1, 4, 21 }, { 2, 5, 26 }, { 5, 5, 27 } }, 1)
    check(E.inCheck(s.b, 1), "cannon over one screen gives check")
    for _, m in ipairs(E.moves(s)) do check(not E.inCheck(E.play(s, m).b, 1), "every move answers the cannon check") end
end

local function same(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4] end
math.randomseed(5)
local g = { moves = E.moves, play = E.play, over = E.over, eval = E.eval }
local ok, games = true, 0
for gi = 1, 30 do
    local s = E.newState()
    for _ = 1, 300 do
        if E.over(s) then break end
        local ms = E.moves(s)
        if #ms == 0 then break end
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
check(ok and games == 30, "30 games (3 against the AI): legal moves only, never in check after own move")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
