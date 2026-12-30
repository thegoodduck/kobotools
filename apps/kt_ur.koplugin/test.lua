-- Royal Game of Ur (Finkel's rules): the 14-square paths on the 3x8 board, exact roll to bear off,
-- rosettes give another roll, the middle rosette is safe, knock-backs only in the shared lane,
-- roll odds of four coins; AI and random games all finish with 7 pieces off.
-- Run: luajit apps/kt_ur.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_ur.koplugin/app.lua",
    { "moves", "play", "pass", "over", "ai", "newState", "cell", "ROSETTE" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function st(p1, p2, turn, roll)
    local s = { pos = { {}, {} }, turn = turn or 1, roll = roll }
    for i = 1, 7 do s.pos[1][i] = p1[i] or 0; s.pos[2][i] = p2[i] or 0 end
    return s
end
local function find(ms, from) for _, m in ipairs(ms) do if m[2] == from then return m end end end

-- board: each path has 14 distinct cells; 1-4 and 13-14 on the own row, 5-12 shared in the middle;
-- the gap (columns 5 and 6 of the outer rows) is never used; rosettes at the corners and the middle
do
    local okc, used = true, {}
    for p = 1, 2 do
        local seen = {}
        for q = 1, 14 do
            local r, c = E.cell(p, q)
            local key = r * 10 + c
            if seen[key] then okc = false end
            seen[key] = true
            used[key] = true
            if (q <= 4 or q >= 13) and r ~= (p == 1 and 3 or 1) then okc = false end
            if q >= 5 and q <= 12 and r ~= 2 then okc = false end
            if r ~= 2 and (c == 5 or c == 6) then okc = false end
        end
    end
    local cnt = 0 for _ in pairs(used) do cnt = cnt + 1 end
    check(okc and cnt == 20, "two 14-square paths covering the 20 squares of the board")
    local r4, c4 = E.cell(1, 4); local r14, c14 = E.cell(1, 14); local r8, c8 = E.cell(1, 8)
    check(c4 == 1 and c14 == 7 and r8 == 2 and c8 == 4, "rosettes: outer corners, the 7th column, and the middle lane's 4th square")
end
-- moves
do
    -- exact bear-off: a piece on 13 bears off with 2, not with 3 or 4
    check(find(E.moves(st({ 13 }, {}, 1, 2)), 13), "13 + 2 bears off")
    check(not find(E.moves(st({ 13 }, {}, 1, 3)), 13), "13 + 3 overshoots: no move for that piece")
    check(#E.moves(st({ 0 }, {}, 1, 0)) == 0, "a roll of 0: no move")
    -- can't land on your own piece; pieces at the start count as one choice
    local s = st({ 0, 0, 3 }, {}, 1, 3)
    local ms = E.moves(s)
    check(#ms == 1 and ms[1][2] == 3, "own piece on 3 blocks entering with a 3")
    local s2 = st({ 0, 0, 5 }, {}, 1, 2)
    check(#E.moves(s2) == 2, "start pile is one choice, the piece on 5 another")
    -- knock-back in the shared lane, none on the safe middle rosette, none on the private rows
    local cap = E.moves(st({ 5 }, { 7 }, 1, 2))[1]
    check(cap.cap, "landing on an enemy on 7 knocks it off")
    local t = E.play(st({ 5 }, { 7 }, 1, 2), cap)
    check(t.pos[2][1] == 0 and t.pos[1][1] == 7 and t.turn == 2, "the enemy goes back to the start, turn passes")
    check(not find(E.moves(st({ 6 }, { 8 }, 1, 2)), 6), "no landing on an enemy on the middle rosette")
    local priv = E.moves(st({ 2 }, { 4 }, 1, 2))[1]
    check(priv and not priv.cap, "squares 1-4 are private: no knock-back")
    -- rosettes give another roll; others pass the turn
    local r4 = E.play(st({ 0 }, {}, 1, 4), E.moves(st({ 0 }, {}, 1, 4))[1])
    check(r4.turn == 1, "landing on rosette 4: roll again")
    local r14 = E.play(st({ 12 }, {}, 1, 2), E.moves(st({ 12 }, {}, 1, 2))[1])
    check(r14.turn == 1, "landing on rosette 14: roll again")
    local off = E.play(st({ 14 }, {}, 1, 1), E.moves(st({ 14 }, {}, 1, 1))[1])
    check(off.turn == 2 and off.pos[1][1] == 15, "bearing off passes the turn")
    check(E.over(st({ 15, 15, 15, 15, 15, 15, 15 }, {})) == 1, "all seven off: win")
end
-- four coins: 0..4 with 1, 4, 6, 4, 1 in 16
do
    math.randomseed(11)
    local h = { [0] = 0, 0, 0, 0, 0 }
    for _ = 1, 16000 do local s = E.pass(st({}, {}, 1, 0)); h[s.roll] = h[s.roll] + 1 end
    local exp = { [0] = 1000, 4000, 6000, 4000, 1000 }
    local okr = true
    for k = 0, 4 do if math.abs(h[k] - exp[k]) > exp[k] * 0.12 then okr = false end end
    check(okr, string.format("roll odds %d %d %d %d %d per 16000", h[0], h[1], h[2], h[3], h[4]))
end
-- games: AI (both levels) and random, all finish, pieces only move forward, nobody shares a square
do
    math.randomseed(12)
    local ok, ended = true, 0
    for gi = 1, 200 do
        local s = E.newState()
        for _ = 1, 3000 do
            if E.over(s) then ended = ended + 1 break end
            local ms = E.moves(s)
            if #ms == 0 then s = E.pass(s)
            else
                local m = gi % 2 == 0 and E.ai(s, (gi % 4 == 0) and 1 or 2) or ms[math.random(#ms)]
                local f = false
                for _, x in ipairs(ms) do if x[1] == m[1] and x[2] == m[2] and x[3] == m[3] then f = true end end
                if not f then ok = false end
                local p = s.turn
                local before = m[2]
                s = E.play(s, m)
                if s.pos[p][m[1]] <= before then ok = false end
            end
            for p = 1, 2 do
                local occ = {}
                for i = 1, 7 do
                    local q = s.pos[p][i]
                    if q > 0 and q < 15 then if occ[q] then ok = false end occ[q] = true end
                    if q >= 5 and q <= 12 then for j = 1, 7 do if s.pos[3 - p][j] == q then ok = false end end end
                end
            end
        end
    end
    check(ok and ended == 200, "200 games (100 with the AI): legal moves only, forward only, one piece a square, all finish")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
