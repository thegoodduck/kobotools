-- Go 9x9 rules: captures (edges, corners, groups), suicide, ko (and what is not a ko),
-- passes, area scoring, and random games.
-- Run: luajit apps/kt_go9.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_go9.koplugin/app.lua",
    { "N", "newGame", "play", "pass", "score", "group", "cpuPick" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

-- set up a position from rows of "." "X" (black) "O" (white)
local function pos(rows, turn)
    local s = E.newGame()
    for r, row in ipairs(rows) do
        for c = 1, #row do
            local ch = row:sub(c, c)
            s.b[r][c] = ch == "X" and 1 or (ch == "O" and 2 or 0)
        end
    end
    s.turn = turn or 1
    return s
end
local EMPTY = "........."

check(E.N == 9, "9x9 board")
local s0 = E.newGame()
local s1, s2 = E.score(s0.b)
check(s1 == 0 and s2 == 5.5, "empty board scores 0 to 5.5 (no one owns it)")

-- capture in the corner, on the edge and in the middle
do
    local s = pos({ "O........", "X........", EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY })
    check(E.play(s, 1, 2), "black can play next to the corner stone")
    check(s.b[1][1] == 0 and s.caps[1] == 1, "the white corner stone with 2 liberties is captured")
    local e = pos({ "XOX......", ".........", EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY })
    E.play(e, 2, 2)
    check(e.b[1][2] == 0 and e.caps[1] == 1, "an edge stone with 3 liberties is captured")
    local m = pos({ EMPTY, EMPTY, EMPTY, "...X.....", "..XOOX...", "...XX....", EMPTY, EMPTY, EMPTY })
    E.play(m, 4, 5)
    check(m.b[5][4] == 0 and m.b[5][5] == 0 and m.caps[1] == 2, "a two-stone group is captured")
end

-- suicide is illegal; a move that captures first is not suicide
do
    local s = pos({ ".X.......", "X........", EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY }, 2)
    check(not E.play(s, 1, 1), "white may not play into the black corner eye (suicide)")
    check(s.b[1][1] == 0 and s.turn == 2, "a refused move changes nothing")
    local t = pos({ ".XO......", "XO.......", "O........", EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY }, 2)
    check(E.play(t, 1, 1), "white may play a move that captures, even with no liberty before the capture")
    check(t.b[1][2] == 0 and t.b[2][1] == 0 and t.caps[2] == 2, "the two black stones are taken")
    local u = pos({ ".X.......", "XX.......", EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY }, 1)
    check(E.play(u, 1, 1) == true, "black may fill its own corner (it still has liberties)")
end

-- ko: the immediate recapture is refused, and allowed again after a move elsewhere or a pass
local KO = {
    ".XO......",
    "XO.O.....",
    ".XO......",
    EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY,
}
do
    local s = pos(KO, 1)
    check(E.play(s, 2, 3), "black takes the ko")
    check(s.b[2][2] == 0 and s.ko and s.ko[1] == 2 and s.ko[2] == 2, "the ko point is marked")
    check(not E.play(s, 2, 2), "white may not retake at once")
    check(E.play(s, 9, 9), "white plays elsewhere")
    check(s.ko == nil, "the ban is lifted after a move")
    -- after a pass the ko point is free again (black may connect)
    local p = pos(KO, 1)
    E.play(p, 2, 3)
    E.pass(p) -- white passes
    check(p.turn == 1 and p.ko == nil, "a pass lifts the ko ban")
    check(E.play(p, 2, 2), "black may fill the ko point after white passes")
end
-- snapback: black takes one stone but its own group is left with just that point, so white
-- takes back five stones at once. That is not a ko and must be allowed.
do
    local s = pos({
        ".OXO.....",
        "XXXO.....",
        "OOO......",
        EMPTY, EMPTY, EMPTY, EMPTY, EMPTY, EMPTY }, 1)
    check(E.play(s, 1, 1), "black (in atari) captures the white stone at the edge")
    check(s.b[1][2] == 0 and s.caps[1] == 1, "one white stone is taken")
    check(s.ko == nil, "a capture that leaves a group of five on one liberty is no ko")
    check(E.play(s, 1, 2), "white may take back at once (snapback)")
    check(s.caps[2] == 5 and s.b[1][1] == 0 and s.b[2][2] == 0, "white captures the five black stones")
end
-- the recapture of a single stone is refused only at the ko point itself
do
    local s = pos(KO, 1)
    E.play(s, 2, 3)
    check(E.play(s, 5, 5, true), "while the ko is on, other points stay legal")
end

-- passes and scoring
do
    local s = E.newGame()
    E.pass(s); E.pass(s)
    check(s.passes == 2 and s.turn == 1, "two passes end the game, black to play again")
    E.play(s, 5, 5)
    check(s.passes == 0, "a move resets the pass count")
    local w = pos({ "....X....", "....X....", "....X....", "....X....", "....X....", "....XO...", "....XO...", "....XO...", "....XO..." })
    local b1, w1 = E.score(w.b)
    -- black: 9 stones + the 36 points to its left; white: 4 stones + nothing (the right side touches both)
    check(b1 == 45 and w1 == 4 + 5.5, string.format("area score %d - %.1f (want 45 - 9.5)", b1, w1))
end

-- random games, the computer against itself: no errors, captures counted correctly
do
    math.randomseed(3)
    local okAll, total = true, 0
    for _ = 1, 60 do
        local s = E.newGame()
        for _ = 1, 200 do
            local before = { 0, 0 }
            for r = 1, 9 do for c = 1, 9 do local v = s.b[r][c]; if v > 0 then before[v] = before[v] + 1 end end end
            local caps0 = { s.caps[1], s.caps[2] }
            local turn = s.turn
            local m = E.cpuPick(s)
            if m then
                if not E.play(s, m[1], m[2]) then okAll = false end
                local after = { 0, 0 }
                for r = 1, 9 do for c = 1, 9 do local v = s.b[r][c]; if v > 0 then after[v] = after[v] + 1 end end end
                local took = s.caps[turn] - caps0[turn]
                if after[turn] ~= before[turn] + 1 or after[3 - turn] ~= before[3 - turn] - took then okAll = false end
                -- no group on the board is left without liberties
                for r = 1, 9 do for c = 1, 9 do
                    if s.b[r][c] > 0 then local _, nl = E.group(s.b, r, c); if nl == 0 then okAll = false end end
                end end
            else
                E.pass(s)
                if s.passes >= 2 then break end
            end
            total = total + 1
        end
    end
    check(okAll, total .. " computer moves: stones and captures add up, no group without liberties")
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
