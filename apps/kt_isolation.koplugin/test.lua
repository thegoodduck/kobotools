-- Isolation rules: king moves onto squares that still exist and aren't taken, a crumbled square is
-- gone, a trapped player has no move, and the search: it sees a trap one or two moves ahead,
-- and never walks into one it can see.
-- Run: luajit apps/kt_isolation.koplugin/test.lua
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
-- open the app with stand-ins for ktkit and the duel engine's screen, and keep the game table it hands to D.run
local E = dofile("tools/lib/engine.lua")("apps/kt_isolation.koplugin/app.lua", { "N", "moves", "search" })
local N = E.N
local function board(holes)
    local b = {}
    for r = 1, N do b[r] = {} for c = 1, N do b[r][c] = true end end
    for _, h in ipairs(holes or {}) do b[h[1]][h[2]] = false end
    return b
end
-- the computer's choice, as in the app: every move, then the search from the human's side
local function pick(b, me, you, depth)
    local best, bm = -math.huge, nil
    for _, m in ipairs(E.moves(b, me, you)) do
        b[me[1]][me[2]] = false
        local v = E.search(b, you, m, depth * 2, false, -math.huge, math.huge)
        b[me[1]][me[2]] = true
        if v > best then best, bm = v, m end
    end
    return bm, best
end

check(N == 7, "7x7 board")
do
    local b = board()
    check(#E.moves(b, { 4, 4 }, { 1, 1 }) == 8, "a piece in the middle has 8 king moves")
    check(#E.moves(b, { 1, 1 }, { 7, 7 }) == 3, "in a corner 3")
    check(#E.moves(b, { 1, 4 }, { 2, 4 }) == 4, "the other piece's square is not free")
    local h = board({ { 3, 3 }, { 3, 4 }, { 3, 5 } })
    check(#E.moves(h, { 4, 4 }, { 7, 7 }) == 5, "crumbled squares are gone")
    local t = board({ { 1, 2 }, { 2, 2 } })
    check(#E.moves(t, { 1, 1 }, { 2, 1 }) == 0, "boxed in by holes and the other piece: no move")
end
-- the search: a trap in one move is taken
do
    -- the human in the corner (1,1) with (1,2) and (2,1) gone: (2,2) is the only way out
    local tb = board({ { 2, 1 }, { 1, 2 } })
    local tm, tv = pick(tb, { 3, 3 }, { 1, 1 }, 1)
    check(tm[1] == 2 and tm[2] == 2 and tv >= 1000, "with one escape square left, the computer steps onto it and wins")
    -- the computer never steps into a hole where it is the one left without a move
    local cb = board({ { 1, 2 }, { 2, 1 }, { 2, 3 }, { 3, 2 }, { 3, 1 }, { 1, 3 } })
    -- from (2,2) the computer can go to (1,1) or (3,3); in (1,1) it would have no move left
    local cm = pick(cb, { 2, 2 }, { 6, 6 }, 1)
    check(not (cm[1] == 1 and cm[2] == 1), "the computer doesn't walk into a dead-end corner")
end
-- random games with the search on both sides: every chosen move is legal, the loser is the one stuck
do
    math.randomseed(61)
    local okAll, games = true, 0
    for gi = 1, 20 do
        local b = board()
        local pos = { { N, 4 }, { 1, 4 } }
        local turn = 1
        for _ = 1, 60 do
            local me, you = pos[turn], pos[3 - turn]
            local ms = E.moves(b, me, you)
            if #ms == 0 then games = games + 1 break end
            local m = (gi % 2 == 0 or turn == 2) and pick(b, me, you, 1) or ms[math.random(#ms)]
            local ok = false
            for _, x in ipairs(ms) do if x[1] == m[1] and x[2] == m[2] then ok = true end end
            if not ok then okAll = false end
            b[me[1]][me[2]] = false
            pos[turn] = m
            turn = 3 - turn
        end
    end
    check(okAll, "every move picked by the search is a legal king move")
    check(games == 20, "all 20 games end with a player stuck (" .. games .. ")")
end

print(n .. " checks, " .. bad .. " failed")
os.exit(bad == 0 and 0 or 1)
