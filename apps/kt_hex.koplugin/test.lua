-- Hex rules: six neighbours (fewer at edges), wins along every kind of path, and the Hex theorem:
-- on every full board exactly one player has connected their sides (no draws).
-- Run: luajit apps/kt_hex.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_hex.koplugin/app.lua", { "N", "NN", "NB", "newBoard", "winPath", "chooseMove" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local N = E.N
local function idx(r, c) return r * N + c + 1 end
check(N == 11 and E.NN == 121, "11x11 board")
check(#E.NB[idx(5, 5)] == 6 and #E.NB[idx(0, 0)] == 2 and #E.NB[idx(0, N - 1)] == 3 and #E.NB[idx(N - 1, 0)] == 3 and #E.NB[idx(N - 1, N - 1)] == 2,
    "6 neighbours inside; acute corners 2, obtuse corners 3")
local sym = true
for i = 1, E.NN do for _, j in ipairs(E.NB[i]) do
    local back = false
    for _, k in ipairs(E.NB[j]) do if k == i then back = true end end
    if not back then sym = false end
end end
check(sym, "adjacency is symmetric")
do
    local b = E.newBoard()
    for r = 0, N - 1 do b[idx(r, 3)] = 1 end
    check(E.winPath(b, 1) and not E.winPath(b, 2), "a straight column connects Black top to bottom")
    local d = E.newBoard()
    for r = 0, N - 1 do d[idx(r, N - 1 - r)] = 1 end -- the short diagonal: (r, N-1-r) cells touch via (-1,+1)
    check(E.winPath(d, 1), "the anti-diagonal is connected (neighbour (-1,+1))")
    local m = E.newBoard()
    for r = 0, N - 1 do m[idx(r, r)] = 1 end -- the long diagonal is NOT connected in Hex
    check(not E.winPath(m, 1), "the main diagonal (r, r) is not a chain")
    local w = E.newBoard()
    for c = 0, N - 1 do w[idx(4, c)] = 2 end
    check(E.winPath(w, 2) and not E.winPath(w, 1), "a row connects White left to right")
    local p = E.winPath(w, 2)
    check(p and #p == N, "the win path has the 11 cells of the row")
end
-- the Hex theorem on random full boards
do
    math.randomseed(31)
    local okAll = true
    for _ = 1, 3000 do
        local b = {}
        for i = 1, E.NN do b[i] = math.random(2) end
        local a1, a2 = E.winPath(b, 1) ~= nil, E.winPath(b, 2) ~= nil
        if a1 == a2 then okAll = false end
    end
    check(okAll, "3000 random full boards: always exactly one winner")
end
-- the AI plays legal cells only
do
    local b = E.newBoard()
    local okAll = true
    for k = 1, 30 do
        local who = k % 2 == 1 and 1 or 2
        local m = E.chooseMove(b, who)
        if not m or b[m] ~= 0 then okAll = false break end
        b[m] = who
    end
    check(okAll, "AI makes 30 legal moves in a row")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
