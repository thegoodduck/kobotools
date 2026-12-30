-- Tablut rules: the 16 + 8 + king start, rook moves and the throne, custodial captures (the empty
-- throne is hostile, moving between two enemies is safe), king captures on / beside the throne and
-- elsewhere, king escape to the edge; AI / random games.
-- Run: luajit apps/kt_tablut.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_tablut.koplugin/app.lua",
    { "D", "moves", "play", "over", "eval", "newState" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local A, Df, Kg = 1, 2, 3
local function pos(list, turn)
    local b = E.D.grid(9, 9, nil)
    for _, x in ipairs(list) do b[x[1]][x[2]] = x[3] end
    return { b = b, turn = turn or 1, ply = 0 }
end
local function mv(s, r, c, tr, tc)
    for _, m in ipairs(E.moves(s)) do if m[1] == r and m[2] == c and m[3] == tr and m[4] == tc then return E.play(s, m) end end
end
do
    local s = E.newState()
    local cnt = { 0, 0, 0 }
    for r = 1, 9 do for c = 1, 9 do local v = s.b[r][c] if v then cnt[v] = cnt[v] + 1 end end end
    check(cnt[1] == 16 and cnt[2] == 8 and cnt[3] == 1 and s.b[5][5] == Kg and s.turn == 1, "16 Muscovites, 8 Swedes, king on the throne, Muscovites first")
    check(#E.moves(s) == 80, "Muscovites have 80 opening moves, got " .. #E.moves(s))
end
-- only the king may stop on the throne; others pass over it when empty
do
    local s = pos({ { 5, 2, A }, { 1, 1, Kg } })
    local stop, past = false, false
    for _, m in ipairs(E.moves(s)) do
        if m[3] == 5 and m[4] == 5 then stop = true end
        if m[3] == 5 and m[4] == 7 then past = true end
    end
    check(not stop and past, "an attacker can't stop on the throne but can slide past it")
end
-- custodial capture, against the empty throne, and moving between two enemies is safe
do
    local s = pos({ { 3, 3, A }, { 3, 4, Df }, { 1, 5, A }, { 9, 9, Kg } })
    local t = mv(s, 1, 5, 3, 5)
    check(t and not t.b[3][4], "defender sandwiched between two attackers is taken")
    local s2 = pos({ { 5, 4, Df }, { 4, 3, A }, { 1, 1, Kg } }, 1)
    s2.b[5][3] = nil
    local t2 = mv(s2, 4, 3, 5, 3)
    check(t2 and not t2.b[5][4], "defender next to the empty throne is taken against it")
    local s3 = pos({ { 3, 3, A }, { 3, 5, A }, { 1, 4, Df }, { 9, 9, Kg } }, 2)
    local t3 = mv(s3, 1, 4, 3, 4)
    check(t3 and t3.b[3][4] == Df, "moving between two attackers is safe")
end
-- the king: on the throne needs four, beside it three plus the throne, elsewhere two
do
    local s = pos({ { 5, 5, Kg }, { 4, 5, A }, { 6, 5, A }, { 5, 4, A }, { 5, 9, A } })
    check(E.over(mv(s, 5, 9, 5, 6)) == 1, "king on the throne surrounded on four sides: Muscovites win")
    local s2 = pos({ { 5, 5, Kg }, { 4, 5, A }, { 6, 5, A }, { 1, 1, A } })
    local t2 = mv(s2, 1, 1, 1, 4)
    check(t2 and t2.b[5][5] == Kg, "two attackers don't take the king on the throne")
    local s3 = pos({ { 4, 5, Kg }, { 3, 5, A }, { 4, 4, A }, { 4, 9, A } })
    check(E.over(mv(s3, 4, 9, 4, 6)) == 1, "king beside the throne: three attackers and the throne take him")
    local s4 = pos({ { 4, 5, Kg }, { 3, 5, A }, { 1, 6, A } })
    local t4 = mv(s4, 1, 6, 4, 6)
    check(t4 and t4.b[4][5] == Kg, "king beside the throne isn't taken by two")
    local s5 = pos({ { 3, 3, Kg }, { 3, 2, A }, { 1, 4, A } })
    check(E.over(mv(s5, 1, 4, 3, 4)) == 1, "king away from the throne: two attackers on opposite sides take him")
    local s6 = pos({ { 3, 3, Kg }, { 3, 2, Df }, { 1, 4, Df }, { 7, 7, A } }, 2)
    check(E.over(mv(s6, 3, 3, 3, 1) or s6) ~= 2, "king can't move through own pieces")
    local s7 = pos({ { 3, 3, Kg }, { 7, 7, A } }, 2)
    check(E.over(mv(s7, 3, 3, 1, 3)) == 2, "king reaching the edge: Swedes win")
end
local function same(a, b) return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4] end
math.randomseed(10)
local g = { moves = E.moves, play = E.play, over = E.over, eval = E.eval }
local ok, ended, res = true, 0, { 0, 0, 0 }
for gi = 1, 40 do
    local s = E.newState()
    for _ = 1, 301 do
        local r = E.over(s)
        local ms = E.moves(s)
        if r or #ms == 0 then ended = ended + 1; if r then res[r + 1] = res[r + 1] + 1 end break end
        local m
        if gi <= 2 then
            m = E.D.alphabeta(g, s, { time = 0.01, depth = 2 })
            local f = false
            for _, x in ipairs(ms) do if same(x, m) then f = true end end
            if not f then ok = false end
        else m = ms[math.random(#ms)] end
        s = E.play(s, m)
    end
end
check(ok and ended == 40, string.format("40 games (2 AI vs AI): legal moves only, all end (%d draws, %d Muscovite, %d Swede wins)", res[1], res[2], res[3]))
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
