-- Capture Five (Pente-style) rules: pair captures in all 8 directions (only by the placed stone),
-- five or more in a row wins, five captures win, a draw only on a full board; AI and random games.
-- Run: luajit apps/kt_capturefive.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_capturefive.koplugin/app.lua", { "D", "moves", "play", "over", "ai", "newState" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function pos(N, list, turn)
    local s = E.newState({ n = N })
    for _, x in ipairs(list) do s.b[x[1]][x[2]] = x[3]; s.ply = s.ply + 1 end
    s.turn = turn or 1
    return s
end
for _, N in ipairs({ 13, 15, 19 }) do check(#E.moves(E.newState({ n = N })) == N * N, N .. "x" .. N .. ": every point free") end
-- captures: X O O X takes the pair, in each of the 8 directions; three in between, or one, doesn't
do
    for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 }, { 0, -1 }, { -1, 0 }, { -1, -1 }, { -1, 1 } }) do
        local r, c = 7, 7
        local s = pos(13, { { r + d[1], c + d[2], 2 }, { r + 2 * d[1], c + 2 * d[2], 2 }, { r + 3 * d[1], c + 3 * d[2], 1 } })
        local t = E.play(s, { r, c })
        check(not t.b[r + d[1]][c + d[2]] and not t.b[r + 2 * d[1]][c + 2 * d[2]] and t.caps[1] == 1, "pair captured towards " .. d[1] .. "," .. d[2])
    end
    local s3 = pos(13, { { 7, 8, 2 }, { 7, 9, 2 }, { 7, 10, 2 }, { 7, 11, 1 } })
    check(E.play(s3, { 7, 7 }).caps[1] == 0, "three in between: no capture")
    local s1 = pos(13, { { 7, 8, 2 }, { 7, 9, 1 } })
    check(E.play(s1, { 7, 7 }).caps[1] == 0, "a single stone in between: no capture")
    -- playing into the gap is safe
    local gap = pos(13, { { 7, 6, 1 }, { 7, 8, 2 }, { 7, 9, 1 } }, 2)
    local t = E.play(gap, { 7, 7 })
    check(t.b[7][7] == 2 and t.b[7][8] == 2 and t.caps[1] == 0, "placing into X _ O X is safe")
    -- two pairs at once
    local two = pos(13, { { 7, 8, 2 }, { 7, 9, 2 }, { 7, 10, 1 }, { 8, 7, 2 }, { 9, 7, 2 }, { 10, 7, 1 } })
    check(E.play(two, { 7, 7 }).caps[1] == 2, "two captures with one stone")
end
-- winning
do
    local s = pos(13, { { 1, 1, 1 }, { 1, 2, 1 }, { 1, 3, 1 }, { 1, 4, 1 } })
    check(E.over(E.play(s, { 1, 5 })) == 1, "five in a row wins")
    local s6 = pos(13, { { 2, 1, 1 }, { 2, 2, 1 }, { 2, 4, 1 }, { 2, 5, 1 }, { 2, 6, 1 } })
    check(E.over(E.play(s6, { 2, 3 })) == 1, "six in a row also wins")
    local d = pos(13, { { 3, 3, 2 }, { 4, 4, 2 }, { 5, 5, 2 }, { 6, 6, 2 } }, 2)
    check(E.over(E.play(d, { 7, 7 })) == 2, "five on a diagonal wins")
    local four = pos(13, { { 1, 1, 1 }, { 1, 2, 1 }, { 1, 3, 1 } })
    check(E.over(E.play(four, { 1, 4 })) == nil, "four doesn't")
    local c = pos(13, { { 7, 8, 2 }, { 7, 9, 2 }, { 7, 10, 1 } })
    c.caps = { 4, 0 }
    check(E.over(E.play(c, { 7, 7 })) == 1, "the fifth capture wins")
    -- a draw only when no point is free: captures give points back
    local full = E.newState({ n = 13 })
    full.ply = 169
    full.caps = { 1, 0 }
    check(E.over(full) == nil, "169 stones placed but one pair captured: two points free, play on")
    full.ply = 171
    check(E.over(full) == 0, "board full: draw")
end
-- games: the AI (all levels) and random play only use free points; every game ends
math.randomseed(19)
local ok, ended = true, 0
for gi = 1, 30 do
    local s = E.newState({ n = 13 })
    for _ = 1, 400 do
        if E.over(s) then ended = ended + 1 break end
        local ms = E.moves(s)
        if #ms == 0 then ok = false break end
        local m = (gi <= 15) and E.ai(s, gi % 3 + 1) or ms[math.random(#ms)]
        if s.b[m[1]][m[2]] then ok = false end
        s = E.play(s, m)
        local stones = 0
        for r = 1, 13 do for c = 1, 13 do if s.b[r][c] then stones = stones + 1 end end end
        if stones ~= s.ply - 2 * (s.caps[1] + s.caps[2]) then ok = false end
    end
end
check(ok and ended == 30, "30 games (15 AI vs AI): free points only, stones = moves - 2 x captures, all end")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
