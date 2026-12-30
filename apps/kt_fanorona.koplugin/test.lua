-- Fanorona rules: the opening (5 moves, all captures), approach and withdrawal captures of a whole
-- line, compulsory capture, capture chains (no same direction twice, no revisits), AI / random games.
-- Run: luajit apps/kt_fanorona.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_fanorona.koplugin/app.lua",
    { "D", "moves", "play", "over", "eval", "newState" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function pos(list, turn)
    local b = E.D.grid(5, 9, nil)
    local cnt = { 0, 0 }
    for _, x in ipairs(list) do b[x[1]][x[2]] = x[3]; cnt[x[3]] = cnt[x[3]] + 1 end
    return { b = b, turn = turn or 1, quiet = 0, n = cnt }
end
local function find(ms, r, c, tr, tc, k)
    for _, m in ipairs(ms) do if m[1] == r and m[2] == c and m[3] == tr and m[4] == tc and m.k == k then return m end end
end
local function total(s) local t = { 0, 0 } for r = 1, 5 do for c = 1, 9 do local v = s.b[r][c] if v then t[v] = t[v] + 1 end end end return t end

-- opening: 22 each, centre empty, white has 5 moves and all of them capture
do
    local s = E.newState()
    local t = total(s)
    check(t[1] == 22 and t[2] == 22 and not s.b[3][5], "22 pieces each, the centre point empty")
    local ms = E.moves(s)
    local allCap = true
    for _, m in ipairs(ms) do if not m.k then allCap = false end end
    check(#ms == 5 and allCap, "white has 5 opening moves, all captures (got " .. #ms .. ")")
end
-- approach captures the whole line until a gap; withdrawal captures the line behind
do
    local s = pos({ { 3, 2, 1 }, { 3, 4, 2 }, { 3, 5, 2 }, { 3, 6, 2 }, { 3, 8, 2 }, { 1, 1, 2 } })
    local m = find(E.moves(s), 3, 2, 3, 3, "A")
    check(m, "approach move exists")
    local t = E.play(s, m)
    check(not t.b[3][4] and not t.b[3][5] and not t.b[3][6] and t.b[3][8] == 2 and t.n[2] == 2, "approach takes 3 in a row and stops at the gap")
    local w = pos({ { 3, 5, 1 }, { 3, 4, 2 }, { 3, 3, 2 }, { 3, 2, 1 }, { 3, 1, 2 }, { 1, 9, 2 } })
    local mw = find(E.moves(w), 3, 5, 3, 6, "W")
    check(mw, "withdrawal move exists")
    local tw = E.play(w, mw)
    check(not tw.b[3][4] and not tw.b[3][3] and tw.b[3][1] == 2 and tw.b[3][2] == 1, "withdrawal takes the line behind up to an own piece")
end
-- diagonals only on points with (row + column) even
do
    local s = pos({ { 2, 3, 1 }, { 5, 9, 2 } }) -- 2+3 odd: no diagonal moves
    for _, m in ipairs(E.moves(s)) do check(m[1] == m[3] or m[2] == m[4], "no diagonal from an odd point") end
    local s2 = pos({ { 3, 3, 1 }, { 5, 9, 2 } })
    check(#E.moves(s2) == 8, "8 directions from an even point")
end
-- capture is compulsory: with a capture available, plain moves aren't offered
do
    local s = pos({ { 3, 2, 1 }, { 3, 4, 2 }, { 5, 9, 1 }, { 1, 9, 2 } })
    for _, m in ipairs(E.moves(s)) do check(m.k, "only captures when one exists") end
end
-- chains: the same piece goes on, not in the same direction, not onto a visited point; may stop
do
    -- white at 3,1 approaches 3,3 taking 3,4; then from 3,3 can go up to 2,3 approaching 1,3
    local s = pos({ { 3, 1, 1 }, { 3, 4, 2 }, { 1, 3, 2 }, { 5, 5, 2 }, { 3, 9, 2 } })
    local m = find(E.moves(s), 3, 1, 3, 2, "A")
    check(not m, "no approach from 3,1 to 3,2 (3,3 is empty)")
    s = pos({ { 3, 2, 1 }, { 3, 4, 2 }, { 1, 3, 2 }, { 5, 5, 2 }, { 3, 9, 2 } })
    m = find(E.moves(s), 3, 2, 3, 3, "A")
    local t = E.play(s, m)
    check(t.turn == 1 and t.chain, "after a capture with more to take, the same player goes on")
    local ms = E.moves(t)
    local up, stop, other = false, false, false
    for _, x in ipairs(ms) do
        if x.stop then stop = true
        elseif x[1] == 3 and x[2] == 3 and x[3] == 2 and x[4] == 3 and x.k == "A" then up = true
        elseif not (x[1] == 3 and x[2] == 3) then other = true end
    end
    check(up and stop and not other, "chain: only the capturing piece moves, may stop")
    for _, x in ipairs(ms) do
        if not x.stop then check(not (x[3] == 3 and x[4] == 4), "chain can't go on in the same direction") end
        if not x.stop then check(not (x[3] == 3 and x[4] == 2), "chain can't go back to a visited point") end
    end
    local st = E.play(t, { stop = true })
    check(st.turn == 2 and not st.chain, "stopping passes the turn")
end
-- 30 moves each without a capture: draw; no pieces left: lose
do
    local s = pos({ { 1, 1, 1 }, { 5, 9, 2 } }); s.quiet = 60
    check(E.over(s) == 0, "60 half-moves without a capture: draw")
    check(E.over(pos({ { 1, 1, 1 } })) == 1, "black has no pieces: white wins")
end
local function same(a, b) if a.stop or b.stop then return a.stop == b.stop end return a[1] == b[1] and a[2] == b[2] and a[3] == b[3] and a[4] == b[4] and a.k == b.k end
math.randomseed(8)
local g = { moves = E.moves, play = E.play, over = E.over, eval = E.eval }
local ok, ended = true, 0
for gi = 1, 60 do
    local s = E.newState()
    for _ = 1, 3000 do
        if E.over(s) then ended = ended + 1 break end
        local ms = E.moves(s)
        if #ms == 0 then ended = ended + 1 break end
        local m
        if gi <= 4 and s.turn == 2 then
            m = E.D.alphabeta(g, s, { time = 0.02, depth = 2 })
            local f = false
            for _, x in ipairs(ms) do if same(x, m) then f = true end end
            if not f then ok = false end
        else m = ms[math.random(#ms)] end
        s = E.play(s, m)
        local t = total(s)
        if t[1] ~= s.n[1] or t[2] ~= s.n[2] then ok = false end
    end
end
check(ok and ended == 60, "60 games (4 against the AI): legal moves only, piece counts right, every game ends")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
