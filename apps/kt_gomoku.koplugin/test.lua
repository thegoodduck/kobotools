-- Gomoku rules: five (or more) in a row wins in all four directions, at every edge and corner;
-- four does not. The AI takes a win, blocks an open four, and never plays on a stone.
-- Run: luajit apps/kt_gomoku.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_gomoku.koplugin/app.lua",
    { "N", "DIRS", "winLine", "chooseMove", "evalCell" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local N = E.N
local function empty() local b = {} for i = 1, N * N do b[i] = 0 end return b end
local function at(x, y) return (y - 1) * N + x end

check(N == 15, "15x15 board")

-- every line of five on the board, both colours, checked from each of its cells
local lines, wins, fours = 0, 0, 0
for _, d in ipairs(E.DIRS) do
    for y = 1, N do for x = 1, N do
        local ex, ey = x + 4 * d[1], y + 4 * d[2]
        if ex >= 1 and ex <= N and ey >= 1 and ey <= N then
            lines = lines + 1
            local b = empty()
            local p = lines % 2 + 1
            for k = 0, 4 do b[at(x + k * d[1], y + k * d[2])] = p end
            local okl = true
            for k = 0, 4 do
                local w = E.winLine(b, x + k * d[1], y + k * d[2])
                if not w or #w ~= 5 then okl = false end
            end
            if okl then wins = wins + 1 end
            -- take the last stone away: four is no win from any of the others
            b[at(ex, ey)] = 0
            local none = true
            for k = 0, 3 do if E.winLine(b, x + k * d[1], y + k * d[2]) then none = false end end
            if none then fours = fours + 1 end
        end
    end end
end
-- lines of five on 15x15: 2 * 15 * 11 straight + 2 * 11 * 11 diagonal = 572
check(lines == 572, "572 possible lines of five (got " .. lines .. ")")
check(wins == lines, "every line of five wins from each of its stones (" .. wins .. ")")
check(fours == lines, "four in a row never wins (" .. fours .. ")")

-- six in a row is a win too (freestyle), and the line has all six cells
do
    local b = empty()
    for x = 3, 8 do b[at(x, 7)] = 1 end
    local w = E.winLine(b, 5, 7)
    check(w and #w == 6, "six in a row wins with all six stones")
    local b2 = empty()
    for k = 0, 4 do b2[at(1 + k, 15 - k)] = 2 end -- anti-diagonal ending in a corner
    check(E.winLine(b2, 3, 13), "anti-diagonal into the bottom-left corner")
    local b3 = empty()
    b3[at(14, 1)] = 1; b3[at(15, 1)] = 1; b3[at(1, 2)] = 1; b3[at(2, 2)] = 1; b3[at(3, 2)] = 1
    check(not E.winLine(b3, 15, 1) and not E.winLine(b3, 1, 2), "no wrap-around from one row to the next")
    local b4 = empty()
    for k = 0, 4 do b4[at(8, 8 + (k < 2 and k or k + 1))] = 1 end -- gap in the middle
    b4[at(8, 10)] = 2
    check(not E.winLine(b4, 8, 8), "a line broken by the other colour is no win")
    check(E.winLine(empty(), 1, 1) == nil, "an empty point is no win")
end

-- the AI: first move in the centre, takes a win, blocks four, prefers its own win to blocking
do
    local x, y = E.chooseMove(empty(), 1, 0)
    check(x == 8 and y == 8, "first move in the centre")
    local b = empty()
    for k = 0, 3 do b[at(3 + k, 5)] = 2 end -- white four, open at x=2 and x=7
    b[at(10, 10)] = 1; b[at(11, 11)] = 1
    local bx, by = E.chooseMove(b, 2, 6)
    b[at(bx, by)] = 2
    check(E.winLine(b, bx, by), "AI completes its own four")
    local c = empty()
    for k = 0, 3 do c[at(5, 4 + k)] = 1 end -- black four in a column, closed above by white
    c[at(5, 3)] = 2; c[at(12, 12)] = 2; c[at(12, 13)] = 2
    local cx, cy = E.chooseMove(c, 2, 7)
    check(cx == 5 and cy == 8, "AI blocks the only open end of a four (got " .. cx .. "," .. cy .. ")")
    local d = empty()
    for k = 0, 3 do d[at(2 + k, 2)] = 1 end -- black four
    d[at(1, 2)] = 2
    for k = 0, 3 do d[at(10, 5 + k)] = 2 end -- white four too
    d[at(10, 4)] = 1
    local dx, dy = E.chooseMove(d, 2, 10)
    d[at(dx, dy)] = 2
    check(E.winLine(d, dx, dy), "AI wins rather than blocks when both are possible")
end

-- self-play: legal moves only, games end with a five or a full board
do
    math.randomseed(17)
    local okAll, games, results = true, 40, { 0, 0, 0 }
    for _ = 1, games do
        local b, moves, me, winner = empty(), 0, 1, 0
        while moves < N * N do
            local x, y
            if math.random(4) == 1 then
                repeat x, y = math.random(N), math.random(N) until b[at(x, y)] == 0
            else
                x, y = E.chooseMove(b, me, moves)
            end
            if b[at(x, y)] ~= 0 then okAll = false; break end
            b[at(x, y)] = me; moves = moves + 1
            if E.winLine(b, x, y) then winner = me; break end
            me = 3 - me
        end
        results[winner + 1] = results[winner + 1] + 1
    end
    check(okAll, string.format("%d self-play games: black %d, white %d, drawn %d, no move on a stone", games, results[2], results[3], results[1]))
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
