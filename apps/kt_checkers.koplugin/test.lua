-- Checkers move generator check: perft counts of English draughts from the start, captures being
-- mandatory, and make / unmake restoring the board.   luajit apps/kt_checkers.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
local E = dofile(dir .. "/../../tools/lib/engine.lua")(dir .. "/app.lua", { "newBoard", "genMoves", "make", "unmake", "sq" })
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end

local function perft(b, side, d)
    if d == 0 then return 1 end
    local ms = E.genMoves(b, side)
    if d == 1 then return #ms end
    local n = 0
    for _, m in ipairs(ms) do
        local p, saved = E.make(b, m)
        n = n + perft(b, 3 - side, d - 1)
        E.unmake(b, m, p, saved)
    end
    return n
end

-- published perft numbers for 8 x 8 English draughts from the opening position
local expect = { 7, 49, 302, 1469, 7361, 36768 }
local b = E.newBoard()
local start = table.concat(b, ",")
for d = 1, (os.getenv("KT_PERFT_DEEP") == "1" and 6 or 5) do
    local n = perft(b, 1, d)
    check(n == expect[d], string.format("perft %d: %d (expected %d)", d, n, expect[d]))
end
check(table.concat(b, ",") == start, "make / unmake leave the board as it was")

-- a capture must be taken when there is one
local c = {}
for i = 1, 64 do c[i] = 0 end
c[E.sq(6, 3)] = 1 -- black man
c[E.sq(5, 4)] = 3 -- white man it can jump
c[E.sq(6, 7)] = 1 -- another black man with only quiet moves
local ms = E.genMoves(c, 1)
check(#ms == 1 and ms[1].cap and ms[1].to == E.sq(4, 5), "capture is mandatory")
-- double jump
c[E.sq(3, 6)] = 3
ms = E.genMoves(c, 1)
check(#ms == 1 and #ms[1].caps == 2 and ms[1].to == E.sq(2, 7), "a double jump takes both")
-- a man that reaches the far row is crowned
local k = {}
for i = 1, 64 do k[i] = 0 end
k[E.sq(2, 3)] = 1
ms = E.genMoves(k, 1)
local p = E.make(k, ms[1])
check(k[ms[1].to] == 2, "crowned on the far row")

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
