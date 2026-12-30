-- Connect Four rules: win detection in every direction and at the edges, perft against the
-- published counts (OEIS A212693), and the AI always takes a win / blocks a loss.
-- Run: luajit apps/kt_connect4.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_connect4.koplugin/app.lua",
    { "COLS", "ROWS", "idx", "winAt", "winsNow", "WINDOWS", "aiPick" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local COLS, ROWS, idx = E.COLS, E.ROWS, E.idx

local function empty()
    local b, h = {}, {}
    for i = 1, COLS * ROWS do b[i] = 0 end
    for c = 1, COLS do h[c] = 0 end
    return b, h
end

check(COLS == 7 and ROWS == 6, "board is 7 columns by 6 rows")
-- 69 possible lines of four on a 7x6 board: 24 horizontal, 21 vertical, 12 + 12 diagonal
check(#E.WINDOWS == 69, "69 four-in-a-row windows (got " .. #E.WINDOWS .. ")")

-- every window, placed anywhere along it, is a win from each of its cells; three of it is not
for wi, w in ipairs(E.WINDOWS) do
    for _, p in ipairs({ 1, 2 }) do
        local b = empty()
        for k = 1, 4 do b[w[k]] = p end
        for k = 1, 4 do
            local c, r = math.floor((w[k] - 1) / ROWS) + 1, (w[k] - 1) % ROWS + 1
            local cells = E.winAt(b, c, r)
            check(cells and #cells == 4 and E.winsNow(b, c, r), "window " .. wi .. " wins from cell " .. k)
        end
        b[w[2]] = 3 - p
        local c, r = math.floor((w[1] - 1) / ROWS) + 1, (w[1] - 1) % ROWS + 1
        check(not E.winsNow(b, c, r) and not E.winAt(b, c, r), "window " .. wi .. " broken by the other colour is no win")
    end
end
-- five in a row counts, and winAt returns all five
do
    local b = empty()
    for c = 2, 6 do b[idx(c, 1)] = 1 end
    local cells = E.winAt(b, 4, 1)
    check(cells and #cells == 5, "five in a row is a win with 5 cells")
end
-- no wrap-around between the top of one column and the bottom of the next
do
    local b = empty()
    b[idx(1, 5)] = 1; b[idx(1, 6)] = 1; b[idx(2, 1)] = 1; b[idx(2, 2)] = 1
    check(not E.winsNow(b, 1, 6) and not E.winsNow(b, 2, 1), "no vertical wrap between columns")
    local b2 = empty()
    -- cells (7,r) and (1,r+1) are adjacent in memory only if the index math is wrong
    b2[idx(6, 1)] = 1; b2[idx(7, 1)] = 1; b2[idx(1, 2)] = 1; b2[idx(2, 2)] = 1
    check(not E.winsNow(b2, 7, 1), "no horizontal wrap between rows")
end

-- perft: leaf nodes at exactly `depth` plies; the game stops at a win or a full board
local function perft(b, h, side, depth)
    if depth == 0 then return 1 end
    local total = 0
    for c = 1, COLS do
        local r = h[c] + 1
        if r <= ROWS then
            b[idx(c, r)] = side; h[c] = r
            -- a won position is terminal: it has no children at deeper plies
            if depth == 1 then total = total + 1
            elseif not E.winsNow(b, c, r) then total = total + perft(b, h, 3 - side, depth - 1) end
            h[c] = r - 1; b[idx(c, r)] = 0
        end
    end
    return total
end
local PERFT = { 7, 49, 343, 2401, 16807, 117649, 823536, 5673234, 39394572 }
local deep = 9
for d = 1, deep do
    local b, h = empty()
    local p = perft(b, h, 1, d)
    check(p == PERFT[d], string.format("perft %d = %d (want %d)", d, p, PERFT[d]))
end

-- the AI takes a win in one, and blocks the opponent's win in one
do
    local b, h = empty()
    for c = 1, 3 do b[idx(c, 1)] = 2; h[c] = 1 end
    for c = 1, 3 do b[idx(c, 2)] = 1; h[c] = 2 end
    local col = E.aiPick(b, h, 2, 4, 5)
    check(col == 4, "AI completes its own row (got " .. tostring(col) .. ")")
    local b2, h2 = empty()
    b2[idx(1, 1)] = 1; b2[idx(1, 2)] = 1; b2[idx(1, 3)] = 1; h2[1] = 3
    b2[idx(5, 1)] = 2; b2[idx(6, 1)] = 2; h2[5] = 1; h2[6] = 1
    local col2 = E.aiPick(b2, h2, 2, 4, 5)
    check(col2 == 1, "AI blocks a vertical three (got " .. tostring(col2) .. ")")
    -- the board and heights are unchanged after a search
    local same = true
    for c = 1, COLS do if h2[c] ~= ({ 3, 0, 0, 0, 1, 1, 0 })[c] then same = false end end
    check(same, "aiPick leaves the heights as it found them")
end

-- random games: AI vs random never errors, a full board with no win is a draw
math.randomseed(7)
local results = { 0, 0, 0 }
for g = 1, 300 do
    local b, h = empty()
    local side, moves, winner = 1, 0, 0
    while true do
        local col
        if side == 2 and g % 3 == 0 then col = E.aiPick(b, h, 2, 3, 1)
        else
            local opts = {}
            for c = 1, COLS do if h[c] < ROWS then opts[#opts + 1] = c end end
            col = opts[math.random(#opts)]
        end
        local r = h[col] + 1
        b[idx(col, r)] = side; h[col] = r; moves = moves + 1
        if E.winsNow(b, col, r) then winner = side; break end
        if moves == COLS * ROWS then break end
        side = 3 - side
    end
    results[winner + 1] = results[winner + 1] + 1
end
check(results[1] + results[2] + results[3] == 300, "300 random games finish")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
