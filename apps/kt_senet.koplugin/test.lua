-- Senet rules: the throw odds, the start, stopping on 26, the exits from 28-30, swaps, guarded pairs,
-- walls of three (and no wall made of pawns already borne off), the House of Water, and random games.
-- Run: luajit apps/kt_senet.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
-- open the app with stand-ins for ktkit and the duel engine's screen, and keep the game table it hands to D.run
local R = dofile("apps/kt_senet.koplugin/rules.lua")
local function S(white, red, roll, turn) return { pos = { white, red }, turn = turn or 1, roll = roll } end
local function has(ms, f, t)
    for _, m in ipairs(ms) do if m[2] == f and m[3] == t then return m end end
end

-- the four sticks: 1..4 white faces, none = 5; odds 4,6,4,1,1 out of 16
do
    local sum = 0
    for d = 1, 5 do sum = sum + R.P[d] end
    check(math.abs(sum - 1) < 1e-12, "throw odds add up to 1")
    math.randomseed(3)
    local cnt = { 0, 0, 0, 0, 0 }
    for _ = 1, 16000 do local _, d = R.throw() cnt[d] = cnt[d] + 1 end
    local okc = true
    for d = 1, 5 do if math.abs(cnt[d] / 16000 - R.P[d]) > 0.02 then okc = false end end
    check(okc, "the sticks fall with the stated odds")
end
-- start: pawns alternate on 1..10, Blue on the odd squares
do
    local s = R.new()
    local okp = true
    for i = 1, 5 do if s.pos[1][i] ~= 2 * i - 1 or s.pos[2][i] ~= 2 * i then okp = false end end
    check(okp and s.turn == 1 and s.roll >= 1 and s.roll <= 5, "start: Blue on 1,3,5,7,9 and Red on 2,4,6,8,10")
end
-- every pawn stops on 26 exactly
do
    local s = S({ 24, 1, 3, 5, 7 }, { 2, 4, 6, 8, 10 }, 3)
    check(not has(R.moves(s), 24, 27), "a pawn on 24 can't skip past 26 with a 3")
    s.roll = 2
    check(has(R.moves(s), 24, 26), "a pawn on 24 lands on 26 with a 2")
end
-- from 26: 5 bears off, 1 drowns in 27, 2..4 go on to 28..30
do
    local s = S({ 26, 1, 3, 5, 7 }, { 2, 4, 6, 8, 10 }, 5)
    check(has(R.moves(s), 26, R.OFF), "26 with a 5 bears off")
    for d = 1, 4 do s.roll = d check(has(R.moves(s), 26, 26 + d), "26 with a " .. d .. " goes to " .. (26 + d)) end
end
-- 28, 29, 30 leave only with exactly 3, 2, 1
do
    for q = 28, 30 do
        for d = 1, 5 do
            local s = S({ q, 1, 3, 5, 7 }, { 2, 4, 6, 8, 10 }, d)
            local can = has(R.moves(s), q, R.OFF) ~= nil
            check(can == (d == 31 - q), q .. " with a " .. d .. (can and " leaves" or " stays"))
        end
    end
end
-- landing on a lone enemy swaps; a guarded pair can't be hit; own pawns block the square
do
    local s = S({ 12, 1, 3, 5, 7 }, { 14, 20, 21, 8, 10 }, 2)
    local m = has(R.moves(s), 12, 14)
    check(m and m.swap, "a lone enemy pawn can be hit")
    local nx = R.play(s, m)
    check(nx.pos[1][1] == 14 and nx.pos[2][1] == 12, "the two pawns swap places")
    check(not has(R.moves(S({ 16, 1, 3, 5, 7 }, { 14, 20, 21, 8, 10 }, 4)), 16, 20), "a guarded pair (20, 21) can't be hit")
    check(not has(R.moves(S({ 12, 14, 3, 5, 7 }, { 2, 4, 6, 8, 10 }, 2)), 12, 14), "no landing on your own pawn")
    check(not has(R.moves(S({ 25, 1, 3, 5, 7 }, { 26, 4, 6, 8, 10 }, 1)), 25, 26), "a pawn on the safe square 26 can't be hit")
end
-- three enemy pawns in a row are a wall
do
    local s = S({ 10, 1, 3, 5, 7 }, { 12, 13, 14, 2, 4 }, 5)
    check(not has(R.moves(s), 10, 15), "a wall of three can't be jumped")
    local t = S({ 10, 1, 3, 5, 7 }, { 12, 13, 20, 2, 4 }, 5)
    check(has(R.moves(t), 10, 15), "a pair is no wall")
end
-- pawns already borne off are not on the path: two enemy pawns on 29 and 30 plus one off are no wall.
-- (Before the fix a pawn on 26 or 28 could not leave past them.)
do
    local s = S({ 28, 1, 2, 3, 4 }, { 29, 30, R.OFF, 10, 12 }, 3)
    check(not R.inBlock(s, 2, 29), "29, 30 and a borne-off pawn are not a wall of three")
    check(has(R.moves(s), 28, R.OFF), "28 leaves with a 3 past the pair on 29 and 30")
    s.pos[1][1] = 26; s.roll = 5
    check(has(R.moves(s), 26, R.OFF), "26 bears off with a 5 past the pair on 29 and 30")
    local w = S({ 26, 1, 2, 3, 4 }, { 28, 29, 30, R.OFF, 12 }, 5)
    check(not has(R.moves(w), 26, R.OFF), "a real wall on 28, 29, 30 still blocks bearing off from 26")
end
-- the House of Water sends the pawn to 15, or the nearest free square before it
do
    local s = S({ 26, 1, 3, 5, 7 }, { 2, 4, 6, 8, 10 }, 1)
    local w = R.play(s, has(R.moves(s), 26, 27))
    check(w.pos[1][1] == 15 and w.water, "a pawn landing on 27 drowns and comes back on 15")
    local t = S({ 26, 15, 14, 5, 7 }, { 13, 4, 6, 8, 10 }, 1)
    local m = R.play(t, has(R.moves(t), 26, 27))
    check(m.pos[1][1] == 12, "with 15, 14 and 13 taken it comes back on 12")
end
-- 1, 4 and 5 throw again; 2 and 3 end the turn
do
    for d = 1, 5 do
        local s = S({ 11, 1, 3, 5, 7 }, { 2, 4, 6, 8, 20 }, d)
        local m = R.moves(s)[1]
        local nx = R.play(s, m)
        check((nx.turn == 1) == (d == 1 or d == 4 or d == 5), "after a " .. d .. (nx.turn == 1 and " Blue throws again" or " it is Red's turn"))
    end
end
-- random games: pawns stay on distinct squares, the AI picks only legal moves, every game ends
do
    math.randomseed(11)
    local finished, okAll, aiOK = 0, true, true
    for gi = 1, 120 do
        local s = R.new()
        for _ = 1, 4000 do
            if R.over(s) then finished = finished + 1 break end
            local ms = R.moves(s)
            if #ms == 0 then s = R.pass(s) else
                local m
                if gi % 3 == 0 then
                    m = R.ai(s, (gi % 9 == 0) and 3 or 1)
                    local found = false
                    for _, x in ipairs(ms) do if x[1] == m[1] and x[2] == m[2] and x[3] == m[3] then found = true end end
                    if not found then aiOK = false end
                else m = ms[math.random(#ms)] end
                s = R.play(s, m)
            end
            local seen = {}
            for p = 1, 2 do for i = 1, R.NP do
                local q = s.pos[p][i]
                if q < 1 or q > R.OFF or q == 27 then okAll = false end
                if q < R.OFF then if seen[q] then okAll = false end seen[q] = true end
            end end
        end
    end
    check(finished == 120, "120 random games all end (" .. finished .. ")")
    check(okAll, "pawns always stand on different squares of 1..30, never on 27")
    check(aiOK, "the computer only plays legal moves")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
