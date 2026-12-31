-- Amazons rules: the classic 10x10 start has 2176 first moves and 4307152 two-move sequences
-- (the published perft), arrows may fly back over the square just left, and AI / random games.
-- Run: luajit apps/kt_amazons.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_amazons.koplugin/app.lua", { "D", "moves", "play", "newState", "eval" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

local s = E.newState({ n = 10 })
-- white (1) on a4 d1 g1 j4, black (2) on a7 d10 g10 j7 (row 1 is the top)
check(s.b[10][4] == 1 and s.b[10][7] == 1 and s.b[7][1] == 1 and s.b[7][10] == 1, "white amazons on d1 g1 a4 j4")
check(s.b[1][4] == 2 and s.b[1][7] == 2 and s.b[4][1] == 2 and s.b[4][10] == 2, "black amazons on d10 g10 a7 j7")
local ms = E.moves(s)
check(#ms == 2176, "10x10: 2176 first moves, got " .. #ms)
local t = 0
for _, m in ipairs(ms) do t = t + #E.moves(E.play(s, m)) end
check(t == 4307152, "10x10 perft 2 = 4307152, got " .. t)
-- the arrow may go back to (or through) the square the amazon came from
do
    local b = E.D.grid(6, 6, nil)
    b[3][3] = 1; b[6][6] = 2
    local st = { b = b, n = 6, turn = 1 }
    local back, through = false, false
    for _, m in ipairs(E.moves(st)) do
        if m[3] == 3 and m[4] == 4 and m[5] == 3 and m[6] == 3 then back = true end
        if m[3] == 3 and m[4] == 4 and m[5] == 3 and m[6] == 1 then through = true end
    end
    check(back and through, "arrow can land on or fly over the square just left")
    -- a walled-in amazon has no move: the player to move loses (no moves, no pass rule)
    local w = E.D.grid(6, 6, nil)
    w[1][1] = 1; w[1][2] = 3; w[2][1] = 3; w[2][2] = 3; w[6][6] = 2
    check(#E.moves({ b = w, n = 6, turn = 1 }) == 0, "walled-in amazon has no move")
end
-- 6x6 and 8x8 starts are symmetric and every move keeps 4 + 4 amazons
for _, N in ipairs({ 6, 8 }) do
    local st = E.newState({ n = N })
    local c1, c2 = 0, 0
    for r = 1, N do for c = 1, N do if st.b[r][c] == 1 then c1 = c1 + 1 elseif st.b[r][c] == 2 then c2 = c2 + 1 end end end
    check(c1 == 4 and c2 == 4, N .. "x" .. N .. ": four amazons each")
    st.turn = 2
    local m2 = #E.moves(st)
    st.turn = 1
    check(#E.moves(st) == m2, N .. "x" .. N .. ": both sides start with the same number of moves")
end
local function same(a, b) for i = 1, 6 do if a[i] ~= b[i] then return false end end return true end
math.randomseed(4)
local g = { moves = E.moves, play = E.play, over = function() return nil end, eval = E.eval }
local ok, ended = true, 0
for gi = 1, 30 do
    local st = E.newState({ n = gi % 2 == 0 and 6 or 8 })
    local arrows = 0
    for _ = 1, 80 do
        local mv = E.moves(st)
        if #mv == 0 then ended = ended + 1 break end
        local m
        if gi <= 4 and st.turn == 2 then
            m = E.D.alphabeta(g, st, { time = 0.05, depth = 1 })
            local f = false
            for _, x in ipairs(mv) do if same(x, m) then f = true end end
            if not f then ok = false end
        else m = mv[math.random(#mv)] end
        st = E.play(st, m)
        arrows = arrows + 1
        local a = 0
        for r = 1, st.n do for c = 1, st.n do if st.b[r][c] == 3 then a = a + 1 end end end
        if a ~= arrows then ok = false end
    end
end
check(ok and ended == 30, "30 games (4 against the AI): legal moves only, one arrow per turn, every game ends")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
