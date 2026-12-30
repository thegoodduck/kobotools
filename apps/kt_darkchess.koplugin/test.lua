-- Dark Chess (Banqi) rules: 32 face-down pieces (16 a side: 1 general, 2 each advisor, elephant,
-- chariot, horse, cannon, 5 soldiers), first flip sets colours, rank captures with the soldier/general
-- exception, cannons capture only by jumping one screen (face down or up), results; AI and random games.
-- Run: luajit apps/kt_darkchess.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_darkchess.koplugin/app.lua", { "D", "moves", "play", "over", "ai", "newState", "canEat" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
math.randomseed(21)
do
    local s = E.newState()
    local cnt, down = {}, 0
    for r = 1, 4 do for c = 1, 8 do
        local v = s.b[r][c]
        if v < 0 then down = down + 1 end
        cnt[-v] = (cnt[-v] or 0) + 1
    end end
    local want = { 5, 2, 2, 2, 2, 2, 1 }
    local okc = down == 32
    for p = 1, 2 do for k = 1, 7 do if cnt[p * 10 + k] ~= want[k] then okc = false end end end
    check(okc, "32 face-down pieces, 16 a side in the right ranks")
    local ms = E.moves(s)
    check(#ms == 32, "first move: flip any of the 32")
    local t = E.play(s, ms[1])
    check(t.col == math.floor(-s.b[ms[1][1]][ms[1][2]] / 10) and t.first == 1, "the first flip gives player 1 that colour")
end
-- ranks
do
    check(E.canEat(17, 26) and E.canEat(14, 24) and not E.canEat(13, 24), "higher or equal ranks capture, lower don't")
    check(E.canEat(11, 27) and not E.canEat(17, 21), "the soldier takes the general; the general can't take a soldier")
end
local function pos(list, turn)
    local b = E.D.grid(4, 8, nil)
    for _, x in ipairs(list) do b[x[1]][x[2]] = x[3] end
    return { b = b, turn = turn or 1, col = 1, first = 1, quiet = 0, ply = 10, lost = {} }
end
local function from(s, r, c)
    local t = {}
    for _, m in ipairs(E.moves(s)) do if m[1] == r and m[2] == c and not m.flip then t[m[3] * 10 + m[4]] = m end end
    return t
end
-- cannons: step one when not capturing, capture any face-up enemy over exactly one screen, never adjacent
do
    local s = pos({ { 1, 1, 12 }, { 1, 2, -25 }, { 1, 5, 27 }, { 2, 1, 21 }, { 4, 1, 26 } })
    local t = from(s, 1, 1)
    check(t[15] and t[15].cap == 27, "cannon jumps a face-down screen to take the general")
    check(not t[21], "cannon can't take the adjacent soldier by rank")
    check(t[41] and t[41].cap == 26, "cannon jumps the adjacent piece to take the one behind it")
    check(not t[12], "nothing steps onto a face-down piece")
    local s2 = pos({ { 1, 1, 12 }, { 1, 3, 27 }, { 4, 8, 21 } })
    check(not from(s2, 1, 1)[13], "no capture without a screen")
    local s3 = pos({ { 1, 1, 12 }, { 1, 2, 21 }, { 1, 3, -22 }, { 4, 8, 21 } })
    check(not from(s3, 1, 1)[13], "a cannon can't capture a face-down piece")
end
-- the general and soldiers on the board
do
    local s = pos({ { 2, 2, 17 }, { 2, 3, 21 }, { 2, 1, 26 }, { 3, 2, 11 }, { 1, 2, 27 } })
    local t = from(s, 2, 2)
    check(not t[23] and t[21] and t[12] and not t[32], "general takes the advisor and the general, not a soldier, not its own piece")
    local s2 = pos({ { 3, 3, 11 }, { 3, 4, 27 }, { 1, 1, 26 } })
    check(from(s2, 3, 3)[34], "the soldier takes the general")
end
-- results: a side with no pieces left loses; 50 quiet moves draw
do
    local s = pos({ { 1, 1, 11 } }, 2)
    check(E.over(s) == 1, "black has nothing left: player 1 (red) wins")
    local q = pos({ { 1, 1, 11 }, { 4, 8, 21 } }); q.quiet = 50
    check(E.over(q) == 0, "50 moves without a flip or capture: draw")
end
-- games
local ok, ended = true, 0
for gi = 1, 100 do
    local s = E.newState()
    for _ = 1, 600 do
        local r = E.over(s)
        local ms = E.moves(s)
        if r or #ms == 0 then ended = ended + 1 break end
        local m = (gi % 2 == 0) and E.ai(s, gi % 3 + 1) or ms[math.random(#ms)]
        local f = false
        for _, x in ipairs(ms) do if x == m or (x[1] == m[1] and x[2] == m[2] and x[3] == m[3] and x[4] == m[4] and not x.flip == not m.flip) then f = true end end
        if not f then ok = false end
        local before = 0
        for rr = 1, 4 do for c = 1, 8 do if s.b[rr][c] then before = before + 1 end end end
        s = E.play(s, m)
        local after = 0
        for rr = 1, 4 do for c = 1, 8 do if s.b[rr][c] then after = after + 1 end end end
        if after + #s.lost ~= 32 or (m.cap and after ~= before - 1) then ok = false end
    end
end
check(ok and ended == 100, "100 games (50 with the AI): legal moves only, 32 pieces counted always, all end")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
