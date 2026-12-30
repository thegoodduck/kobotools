-- Seega rules: 24 pieces placed two at a time leaving the middle empty, then steps; custodial captures
-- (several at once, the middle square is safe, moving between two enemies is safe), passes when
-- blocked, results; AI and random games.
-- Run: luajit apps/kt_seega.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_seega.koplugin/app.lua", { "D", "moves", "play", "pass", "over", "eval", "newState" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function pos(list, turn)
    local s = E.newState()
    s.placing, s.placed, s.n = false, 24, { 0, 0 }
    for _, x in ipairs(list) do s.b[x[1]][x[2]] = x[3]; s.n[x[3]] = s.n[x[3]] + 1 end
    s.turn = turn or 1
    return s
end
-- placement: two each in turn, never the middle, then the other player moves first
do
    local s = E.newState()
    local turns = {}
    for _ = 1, 24 do
        local ms = E.moves(s)
        for _, m in ipairs(ms) do if m[1] == 3 and m[2] == 3 then check(false, "no placing on the middle") end end
        turns[#turns + 1] = s.turn
        s = E.play(s, ms[1])
    end
    check(table.concat(turns) == "112211221122112211221122", "two placements each in turn: " .. table.concat(turns))
    check(not s.placing and s.b[3][3] == 0 and s.turn == 1, "board full but the middle; the player who didn't place last (Black) moves")
    local c = { [0] = 0, 0, 0 }
    for r = 1, 5 do for cc = 1, 5 do c[s.b[r][cc]] = c[s.b[r][cc]] + 1 end end
    check(c[1] == 12 and c[2] == 12 and c[0] == 1, "12 pieces each")
    for _, m in ipairs(E.moves(s)) do check(m[3] == 3 and m[4] == 3, "the first move goes into the middle") end
end
-- captures
do
    local s = pos({ { 1, 1, 1 }, { 1, 2, 2 }, { 1, 4, 1 }, { 2, 3, 2 }, { 3, 3, 1 }, { 5, 5, 2 } })
    -- black 1,4 -> 1,3 traps 1,2 against 1,1 and 2,3 against 3,3
    local m
    for _, x in ipairs(E.moves(s)) do if x[1] == 1 and x[2] == 4 and x[3] == 1 and x[4] == 3 then m = x end end
    check(m and m.cap and #m.cap == 2, "one step takes in two directions")
    local t = E.play(s, m)
    check(t.b[1][2] == 0 and t.b[2][3] == 0 and t.n[2] == 1, "both trapped pieces removed")
    local mid = pos({ { 3, 2, 1 }, { 3, 3, 2 }, { 2, 4, 1 }, { 5, 5, 2 } })
    for _, x in ipairs(E.moves(mid)) do if x[3] == 3 and x[4] == 4 then check(not x.cap, "a piece on the middle square can't be taken") end end
    local safe = pos({ { 1, 1, 2 }, { 1, 3, 2 }, { 2, 2, 1 }, { 5, 5, 2 } })
    local into
    for _, x in ipairs(E.moves(safe)) do if x[3] == 1 and x[4] == 2 then into = x end end
    local tt = E.play(safe, into)
    check(tt.b[1][2] == 1 and tt.n[1] == 1, "moving between two enemy pieces is safe")
end
-- blocked side passes; both blocked or 50 quiet moves: more pieces wins; none left loses
do
    local s = pos({ { 1, 1, 1 }, { 1, 2, 2 }, { 2, 1, 2 }, { 5, 5, 2 } })
    check(#E.moves(s) == 0 and E.over(s) == nil, "Black blocked, White can move: not over")
    local p = E.pass(s)
    check(p.turn == 2, "Black passes")
    check(E.over(pos({ { 1, 1, 1 } })) == 1, "White has no pieces: Black wins")
    local q = pos({ { 1, 1, 1 }, { 1, 2, 1 }, { 5, 5, 2 } }); q.quiet = 50
    check(E.over(q) == 1, "50 moves with no capture: more pieces wins")
end
local function same(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4] and not a.place == not b.place end
math.randomseed(20)
local g = { moves = E.moves, play = E.play, pass = E.pass, over = E.over, eval = E.eval }
local ok, ended = true, 0
for gi = 1, 80 do
    local s = E.newState()
    for _ = 1, 1500 do
        if E.over(s) then ended = ended + 1 break end
        local ms = E.moves(s)
        if #ms == 0 then s = E.pass(s)
        else
            local m
            if gi <= 6 then m = E.D.alphabeta(g, s, { time = 0.02, depth = 2 }) else m = ms[math.random(#ms)] end
            local f = false
            for _, x in ipairs(ms) do if same(x, m) then f = true end end
            if not f then ok = false end
            s = E.play(s, m)
        end
        local c = { [0] = 0, 0, 0 }
        for r = 1, 5 do for cc = 1, 5 do c[s.b[r][cc]] = c[s.b[r][cc]] + 1 end end
        if not s.placing and (c[1] ~= s.n[1] or c[2] ~= s.n[2]) then ok = false end
    end
end
check(ok and ended == 80, "80 games (6 AI vs AI): legal moves only, piece counts right, all end")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
