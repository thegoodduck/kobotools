-- Move generator check for the Chess app: perft node counts from well-known positions.
-- Runs the engine part of app.lua (from "local bit" to the LEVELS table) in plain LuaJIT.
--   luajit apps/kt_chess.koplugin/test.lua          (KT_PERFT_DEEP=1 for the slower, deeper counts)
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
local src = assert(io.open(dir .. "/app.lua")):read("*a")
local a = src:find("local bit = require%(\"bit\"%)")
local b = src:find("local LEVELS = {", a, true)
assert(a and b, "engine section not found in app.lua")
local engine = src:sub(a, b - 1) .. "\nreturn { newState = newState, gen = gen, make = make, unmake = unmake, legalMoves = legalMoves, attacked = attacked, OFFB = OFFB }\n"
local E = assert(loadstring(engine, "=chess-engine"))()
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end

-- FEN -> engine state (board: 120 cells, a8 = 21, h1 = 98; white pieces positive)
local PIECE = { p = 1, n = 2, b = 3, r = 4, q = 5, k = 6 }
local function fen(f)
    local S = E.newState()
    local b = S.b
    for sq = 21, 98 do if b[sq] ~= E.OFFB then b[sq] = 0 end end
    local board, side, castle, ep = f:match("^(%S+) (%S) (%S+) (%S+)")
    local r, c = 0, 0
    for ch in board:gmatch(".") do
        if ch == "/" then r, c = r + 1, 0
        elseif ch:match("%d") then c = c + tonumber(ch)
        else
            local v = PIECE[ch:lower()]
            local sq = 21 + r * 10 + c
            b[sq] = ch:match("%u") and v or -v
            if v == 6 then S.k[ch:match("%u") and 1 or -1] = sq end
            c = c + 1
        end
    end
    S.side = side == "w" and 1 or -1
    local cr = 0
    if castle:find("K") then cr = cr + 1 end
    if castle:find("Q") then cr = cr + 2 end
    if castle:find("k") then cr = cr + 4 end
    if castle:find("q") then cr = cr + 8 end
    S.castle = cr
    S.ep = 0
    if ep ~= "-" then S.ep = 21 + (8 - tonumber(ep:sub(2, 2))) * 10 + (ep:byte(1) - 97) end
    return S
end

local function perft(S, d)
    if d == 0 then return 1 end
    local ms = E.legalMoves(S)
    if d == 1 then return #ms end
    local n = 0
    for i = 1, #ms do
        local u = E.make(S, ms[i])
        n = n + perft(S, d - 1)
        E.unmake(S, ms[i], u)
    end
    return n
end

local function same(S1, S2)
    for i = 1, 120 do if S1.b[i] ~= S2.b[i] then return false end end
    return S1.side == S2.side and S1.castle == S2.castle and S1.ep == S2.ep and S1.k[1] == S2.k[1] and S1.k[-1] == S2.k[-1]
end

local deep = os.getenv("KT_PERFT_DEEP") == "1"
-- standard perft counts (positions without promotions: the app promotes to a queen only)
local cases = {
    { "start", "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq -", { 20, 400, 8902, 197281 }, deep and 4 or 3 },
    { "kiwipete", "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq -", { 48, 2039, 97862 }, deep and 3 or 2 },
    { "position 3", "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - -", { 14, 191, 2812, 43238 }, deep and 4 or 3 },
    { "en passant pin", "8/8/8/K2pP2r/8/8/8/7k w - d6", { 6 }, 1 }, -- exd6 would expose the king: illegal
}
for _, cs in ipairs(cases) do
    local S = fen(cs[2])
    local before = fen(cs[2])
    for d = 1, cs[4] do
        local n = perft(S, d)
        check(n == cs[3][d], string.format("%s depth %d: %d (expected %d)", cs[1], d, n, cs[3][d]))
    end
    check(same(S, before), cs[1] .. ": make / unmake leave the position as it was")
end

-- castling rules
local S = fen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq -")
local cast = 0
for _, m in ipairs(E.legalMoves(S)) do if m.fl == 2 then cast = cast + 1 end end
check(cast == 2, "both castles available (" .. cast .. ")")
S = fen("r3k2r/8/8/8/8/8/5r2/R3K2R w KQkq -") -- f2 rook attacks f1: no king side castle
cast = 0
for _, m in ipairs(E.legalMoves(S)) do if m.fl == 2 then cast = cast + 1 end end
check(cast == 1, "can't castle through an attacked square (" .. cast .. ")")
S = fen("r3k2r/8/8/8/4r3/8/8/R3K2R w KQkq -") -- in check: no castling at all
cast = 0
for _, m in ipairs(E.legalMoves(S)) do if m.fl == 2 then cast = cast + 1 end end
check(cast == 0, "can't castle out of check")
-- a rook capture removes the castling right
S = fen("r3k2r/8/8/8/8/8/6B1/R3K2R w KQkq -")
for _, m in ipairs(E.legalMoves(S)) do
    if m.t == 21 + 0 * 10 + 0 then E.make(S, m) break end -- Bxa8
end
check(S.castle == 1 + 2 + 4, "capturing the a8 rook takes away black's queen-side castle (" .. S.castle .. ")")
-- checkmate and stalemate
local mate = fen("7k/6Q1/6K1/8/8/8/8/8 b - -")
check(#E.legalMoves(mate) == 0 and E.attacked(mate.b, mate.k[-1], 1), "checkmate: no moves, in check")
local stale = fen("7k/5Q2/6K1/8/8/8/8/8 b - -")
check(#E.legalMoves(stale) == 0 and not E.attacked(stale.b, stale.k[-1], 1), "stalemate: no moves, not in check")

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
