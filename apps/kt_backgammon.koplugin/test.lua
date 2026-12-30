-- Backgammon rules: the starting position, blocked points, hitting, bar entry, bearing off,
-- and the forced-move rules (play both dice if possible; the larger one if only one fits).
-- Run: luajit apps/kt_backgammon.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_backgammon.koplugin/app.lua",
    { "newBoard", "own", "dest", "apply", "unapply", "maxUse", "legalMoves", "allHome" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

local function total(P, s)
    local t = P.bar[s == 1 and 1 or 2] + P.off[s == 1 and 1 or 2]
    for i = 1, 24 do local v = P.pts[i] * s; if v > 0 then t = t + v end end
    return t
end
local function emptyBoard()
    local P = E.newBoard()
    for i = 1, 24 do P.pts[i] = 0 end
    return P
end
local function has(moves, from, to, d)
    for _, m in ipairs(moves) do if m[1] == from and m[2] == to and (not d or m[3] == d) then return true end end
    return false
end

-- start: 15 each, mirrored
do
    local P = E.newBoard()
    check(total(P, 1) == 15 and total(P, -1) == 15, "15 checkers each")
    local mirror = true
    for i = 1, 24 do if P.pts[i] ~= -P.pts[25 - i] then mirror = false end end
    check(mirror, "red's position mirrors white's")
    check(P.pts[24] == 2 and P.pts[13] == 5 and P.pts[8] == 3 and P.pts[6] == 5, "white on 24, 13, 8 and 6")
    -- opening 3-1: the classic 8/5 6/5 is legal; 24 can't move 1? (23 is open) it can
    local m = E.legalMoves(P, 1, { 3, 1 })
    check(has(m, 8, 5, 3) and has(m, 6, 5, 1), "opening 3-1 allows 8/5 and 6/5")
    check(not has(m, 13, 12, 1), "13 to 12 is blocked by five red checkers")
    check(not has(m, 6, 1, 5), "no die moves onto red's two-checker point")
    -- 6-5 from the start: 24/18 is open (red has none on 18); 24/13 run uses both
    local m65 = E.legalMoves(P, 1, { 6, 5 })
    check(has(m65, 24, 18, 6) and has(m65, 13, 7, 6), "6-5: 24/18 and 13/7 are legal")
end

-- hitting and the bar
do
    local P = emptyBoard()
    P.pts[10] = 1; P.pts[7] = -1; P.pts[19] = -1
    local to = E.dest(P, 1, 10, 3)
    check(to == 7, "white may land on a lone red checker")
    local hit = E.apply(P, 1, 10, 7)
    check(hit and P.pts[7] == 1 and P.bar[2] == 1, "the red checker goes to the bar")
    E.unapply(P, 1, 10, 7, hit)
    check(P.pts[7] == -1 and P.pts[10] == 1 and P.bar[2] == 0, "unapply puts everything back")
    -- with a checker on the bar nothing else may move, and entry is into the opponent's home
    local B = emptyBoard()
    B.bar[1] = 1; B.pts[10] = 1; B.pts[20] = -2; B.pts[22] = -1
    check(E.dest(B, 1, 10, 1) == nil, "a checker on the bar must enter first")
    check(E.dest(B, 1, 25, 5) == nil, "entering on a red point of two is blocked (die 5 -> point 20)")
    check(E.dest(B, 1, 25, 3) == 22, "entering on a lone red checker hits it (die 3 -> point 22)")
    check(E.dest(B, 1, 25, 1) == 24, "die 1 enters on point 24")
    -- red enters on white's home side: die d -> board point d
    local R = emptyBoard()
    R.bar[2] = 1; R.pts[3] = 2
    check(E.dest(R, -1, 25, 3) == nil and E.dest(R, -1, 25, 4) == 25 - 4, "red enters into white's home (board point = die)")
end

-- bearing off
do
    local P = emptyBoard()
    P.pts[5] = 2; P.pts[2] = 1; P.pts[13] = 1
    check(E.dest(P, 1, 5, 5) == nil, "no bearing off while a checker is outside home")
    P.pts[13] = 0; P.pts[3] = 1
    check(E.allHome(P, 1), "all home")
    check(E.dest(P, 1, 5, 5) == 0, "exact roll bears off")
    check(E.dest(P, 1, 3, 6) == nil, "a higher roll may not bear off when a checker sits further back")
    check(E.dest(P, 1, 5, 6) == 0, "a higher roll bears off from the back point")
    check(E.dest(P, 1, 5, 2) == 3, "a checker may also move inside home")
end

-- the forced-move rules
do
    -- only one checker, on 13; dice 6-5: 13/7 then 7/2, or 13/8 then 8/2: both dice must be used
    local P = emptyBoard()
    P.pts[13] = 1; P.pts[1] = -2
    check(E.maxUse(P, 1, { 6, 5 }) == 2, "both dice can be used")
    -- make 13/8 lead to a dead end: red holds 2 (so 8/2 blocked) but 7/2... also blocked; 13/7/1 needs 1 open
    local Q = emptyBoard()
    Q.pts[13] = 1; Q.pts[2] = -2; Q.pts[3] = -2 -- after 13/8 the 6 goes 8/2 blocked; after 13/7 the 5 goes 7/2 blocked
    Q.pts[20] = 1 -- a second checker: 20/14 (6) and 20/15 (5)
    local m = E.legalMoves(Q, 1, { 6, 5 })
    check(E.maxUse(Q, 1, { 6, 5 }) == 2, "two dice playable")
    local okAll = true
    for _, mv in ipairs(m) do
        local hit = E.apply(Q, 1, mv[1], mv[2])
        local rest = mv[3] == 6 and { 5 } or { 6 }
        if E.maxUse(Q, 1, rest) ~= 1 then okAll = false end
        E.unapply(Q, 1, mv[1], mv[2], hit)
    end
    check(okAll and #m > 0, "every offered first move leaves the second die playable")
    -- a position where one die choice blocks the other: a single checker on 8, red holds 2 and 1? use 3
    local R = emptyBoard()
    R.pts[8] = 1; R.pts[4] = -2 -- 8 -> 4 (die 4) blocked; die 2: 8 -> 6, then die 4: 6 -> 2 ok;
    R.pts[24] = 1; R.pts[18] = -2; R.pts[22] = -2 -- the back checker can't move 6? (no die 6) 24 -> 22 (2) blocked, 24 -> 20 (4) open
    -- dice 4-2: playing 24/20 with the 4 then the 2: 20/18 blocked, 8/6 open -> both used anyway
    check(E.maxUse(R, 1, { 4, 2 }) == 2, "4-2 can be played fully")
    -- the larger-die rule: one checker on 3 in home, all home; dice 6-1? both bear off... build a real case:
    -- white checker on 9 (not home), red blocks 3 (9-6) and 8 and 4 (9-1 then ... ) so only one die can be played
    local L = emptyBoard()
    L.pts[9] = 1; L.pts[3] = -2; L.pts[7] = -2; L.pts[2] = -2
    -- die 5: 9/4 open, then die 2: 4/2 blocked. die 2: 9/7 blocked. die 6: n/a
    check(E.maxUse(L, 1, { 5, 2 }) == 1, "only one of 5-2 can be played")
    local lm = E.legalMoves(L, 1, { 5, 2 })
    check(#lm == 1 and has(lm, 9, 4, 5), "the playable die is offered")
    -- both dice playable alone but not together: the larger one must be played
    local H = emptyBoard()
    H.pts[10] = 1; H.pts[1] = -2; H.pts[5] = -2; H.pts[3] = -2
    -- die 6: 10/4, then die 1: 4/3 blocked. die 1: 10/9, then die 6: 9/3 blocked. so only one, and it must be the 6
    check(E.maxUse(H, 1, { 6, 1 }) == 1, "6-1 with only one die playable")
    local hm = E.legalMoves(H, 1, { 6, 1 })
    check(#hm == 1 and has(hm, 10, 4, 6), "the larger die (6) must be played")
    -- doubles: up to four moves
    local D = emptyBoard()
    D.pts[24] = 2; D.pts[1] = -2
    check(E.maxUse(D, 1, { 3, 3, 3, 3 }) == 4, "doubles give four moves")
    local Db = emptyBoard()
    Db.pts[13] = 1; Db.pts[4] = -2
    check(E.maxUse(Db, 1, { 3, 3, 3, 3 }) == 2, "doubles stop at a blocked point (13/10/7, then 7/4 blocked)")
end

-- random games with the forced-move rules for both sides: no checker is lost, games finish
do
    math.randomseed(21)
    local okAll, games, finished, plies = true, 150, 0, 0
    for _ = 1, games do
        local P, s = E.newBoard(), 1
        for _ = 1, 2000 do
            local a, b = math.random(6), math.random(6)
            local dice = a == b and { a, a, a, a } or { a, b }
            local need = E.maxUse(P, s, dice)
            local used = 0
            while #dice > 0 do
                local m = E.legalMoves(P, s, dice)
                if #m == 0 then break end
                local mv = m[math.random(#m)]
                E.apply(P, s, mv[1], mv[2])
                for i, x in ipairs(dice) do if x == mv[3] then table.remove(dice, i) break end end
                used = used + 1
            end
            if used ~= need then okAll = false end
            if total(P, 1) ~= 15 or total(P, -1) ~= 15 then okAll = false end
            plies = plies + 1
            if P.off[1] == 15 or P.off[2] == 15 then finished = finished + 1 break end
            s = -s
        end
    end
    check(okAll, string.format("%d random games (%d turns): every turn plays the most dice possible, 15 checkers kept", games, plies))
    check(finished == games, "every random game ends with one side borne off (" .. finished .. ")")
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
