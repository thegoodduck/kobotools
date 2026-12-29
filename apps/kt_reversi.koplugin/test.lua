-- Reversi rules: start position and move generation against the published perft counts.
-- Run: luajit apps/kt_reversi.koplugin/test.lua   (KT_PERFT_DEEP=1 adds depth 8)
local E = dofile("tools/lib/engine.lua")("apps/kt_reversi.koplugin/app.lua",
    { "newBoard", "legalMoves", "flipsFor", "count", "search" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

local b = E.newBoard()
-- centre squares: white d4 and e5, black e4 and d5; nothing else
local function at(col, row) return b[(row - 1) * 8 + col] end
check(at(4, 4) == 2 and at(5, 5) == 2 and at(5, 4) == 1 and at(4, 5) == 1, "start discs on the four centre squares")
local bl, wh = E.count(b)
check(bl == 2 and wh == 2, "two discs each at the start")
-- black's four opening moves are d3, c4, f5, e6
local want = { [(3 - 1) * 8 + 4] = true, [(4 - 1) * 8 + 3] = true, [(5 - 1) * 8 + 6] = true, [(6 - 1) * 8 + 5] = true }
local got = E.legalMoves(b, 1)
check(#got == 4, "black has 4 opening moves")
for _, m in ipairs(got) do check(want[m[1]] and #m[2] == 1, "opening move " .. m[1] .. " is a standard one and flips one disc") end

-- perft: a pass counts as a move, the game ends when neither side can move
local function perft(bd, me, depth, passed)
    if depth == 0 then return 1 end
    local moves = E.legalMoves(bd, me)
    if #moves == 0 then
        if passed then return 1 end
        return perft(bd, 3 - me, depth - 1, true)
    end
    local total = 0
    for _, m in ipairs(moves) do
        local idx, fl = m[1], m[2]
        bd[idx] = me
        for j = 1, #fl do bd[fl[j]] = me end
        total = total + perft(bd, 3 - me, depth - 1, false)
        bd[idx] = 0
        for j = 1, #fl do bd[fl[j]] = 3 - me end
    end
    return total
end
local PERFT = { 4, 12, 56, 244, 1396, 8200, 55092, 390216 }
local deep = os.getenv("KT_PERFT_DEEP") == "1" and 8 or 7
for d = 1, deep do
    local p = perft(E.newBoard(), 1, d, false)
    check(p == PERFT[d], string.format("perft %d = %d (want %d)", d, p, PERFT[d]))
end
-- the board is unchanged after a search
local b2 = E.newBoard()
E.search(b2, 1, 4, -1e18, 1e18, false)
local same = true
for i = 1, 64 do if b2[i] ~= E.newBoard()[i] then same = false end end
check(same, "search leaves the board as it found it")
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
