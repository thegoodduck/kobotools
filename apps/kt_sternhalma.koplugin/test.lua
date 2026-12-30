-- Chinese Checkers (Sternhalma) rules: the 121-hole star, ten pegs in each point, steps, single jumps
-- and chains of jumps (over any peg, never landing twice), the win rule, AI and random games.
-- Run: luajit apps/kt_sternhalma.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_sternhalma.koplugin/app.lua",
    { "D", "HOLES", "AT", "NH", "ADJ", "moves", "play", "over", "eval", "newState", "dests", "won", "home", "target" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function at(x, z) return E.AT[x * 100 + z] end

check(E.NH == 121, "121 holes, got " .. E.NH)
do
    local s = E.newState()
    local c = { [0] = 0, 0, 0 }
    for i = 1, E.NH do c[s.b[i]] = c[s.b[i]] + 1 end
    check(c[1] == 10 and c[2] == 10 and c[0] == 101, "ten pegs in each of the two points")
    -- the six points of the star are triangles of ten
    local pts = 0
    for i = 1, E.NH do local h = E.HOLES[i] if math.max(h[1], h[2], h[3]) > 4 or math.min(h[1], h[2], h[3]) < -4 then pts = pts + 1 end end
    check(pts == 60, "six points of ten holes around a 61-hole hexagon")
    -- first moves: the four front pegs step forward two ways each, the three pegs behind jump over them
    local ms = E.moves(s)
    local steps, jumps = 0, 0
    for _, m in ipairs(ms) do
        local adj = false
        for d = 1, 6 do if E.ADJ[m[1]][d] == m[2] then adj = true end end
        if adj then steps = steps + 1 else jumps = jumps + 1 end
    end
    check(steps == 8 and jumps == 6 and #ms == 14, string.format("14 opening moves: 8 steps and 6 jumps (got %d + %d)", steps, jumps))
end
local function empty()
    local b = {}
    for i = 1, E.NH do b[i] = 0 end
    return b
end
-- jumps: over one peg of either colour into the hole right behind, chains go on, no double landing
do
    local b = empty()
    local o = at(0, 0)
    b[o] = 1
    b[at(1, 0)] = 2         -- neighbour in the (1, -1, 0) direction (x + 1, z same)
    b[at(3, 0)] = 1         -- second jump over this one, to (4, 0)
    b[at(0, 1)] = 1         -- neighbour towards z + 1
    local d = E.dests(b, o)
    local set = {}
    for _, x in ipairs(d) do set[x[1]] = x[2] end
    check(set[at(2, 0)] == true, "jump over an enemy peg")
    check(set[at(4, 0)] == true, "chain: a second jump from the landing hole")
    check(set[at(0, 2)] == true, "jump over an own peg")
    check(set[at(1, 0)] == nil and set[at(3, 0)] == nil, "no landing on a peg")
    check(set[at(-1, 0)] == false, "plain step to an empty neighbour")
    check(set[at(-2, 0)] == nil, "no jump over an empty hole")
    -- a jump needs the hole just behind; two pegs in a row can't be jumped
    local b2 = empty()
    b2[o] = 1; b2[at(1, 0)] = 2; b2[at(2, 0)] = 2
    local s2 = {}
    for _, x in ipairs(E.dests(b2, o)) do s2[x[1]] = x[2] end
    check(s2[at(3, 0)] == nil, "can't jump two pegs at once")
end
-- winning: the goal full with at least one own peg; pegs in the goal don't leave
do
    local s = { b = empty(), turn = 1, ply = 0 }
    for i = 1, E.NH do if E.target(1, i) then s.b[i] = 1 end end
    check(E.won(s, 1) and E.over(s) == 1, "blue fills the top point: blue wins")
    local s2 = { b = empty(), turn = 1, ply = 0 }
    local first = true
    for i = 1, E.NH do if E.target(1, i) then s2.b[i] = first and 2 or 1; first = false end end
    check(E.won(s2, 1), "a red peg left in blue's goal doesn't stop blue winning")
    local s3 = { b = empty(), turn = 1, ply = 0 }
    for i = 1, E.NH do if E.target(1, i) then s3.b[i] = 2 end end
    check(not E.won(s3, 1), "a goal filled only by red pegs isn't blue's win")
    local s4 = { b = empty(), turn = 1, ply = 0 }
    local g, out = nil, 0
    for i = 1, E.NH do if E.target(1, i) and E.HOLES[i][3] == -5 then g = g or i end end
    s4.b[g] = 1
    s4.b[at(0, 4)] = 2
    for _, m in ipairs(E.moves(s4)) do if m[1] == g and not E.target(1, m[2]) then out = out + 1 end end
    check(out == 0, "a peg in the goal never moves out of it")
end
local function same(a, b) return a[1] == b[1] and a[2] == b[2] end
math.randomseed(14)
local g = { moves = E.moves, play = E.play, over = E.over, eval = E.eval }
local ok, ended, wins = true, 0, 0
for gi = 1, 30 do
    local s = E.newState()
    for _ = 1, 401 do
        local r = E.over(s)
        if r then ended = ended + 1; if r ~= 0 then wins = wins + 1 end break end
        local ms = E.moves(s)
        local m
        if gi <= 6 then
            m = E.D.alphabeta(g, s, { time = 0.03, depth = 1 })
        else m = ms[math.random(#ms)] end
        local f = false
        for _, x in ipairs(ms) do if same(x, m) then f = true end end
        if not f then ok = false end
        s = E.play(s, m)
        local c = { [0] = 0, 0, 0 }
        for i = 1, E.NH do c[s.b[i]] = c[s.b[i]] + 1 end
        if c[1] ~= 10 or c[2] ~= 10 then ok = false end
    end
end
check(ok and ended == 30, string.format("30 games (6 AI vs AI): legal moves only, 10 pegs each, all end (%d with a winner)", wins))
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
