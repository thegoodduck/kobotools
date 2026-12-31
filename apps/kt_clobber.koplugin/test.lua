-- Clobber rules: full chequered start, every move captures an orthogonal neighbour, the player who
-- can't move loses; the fast playout agrees with the real rules; MCTS and random games are legal.
-- Run: luajit apps/kt_clobber.koplugin/test.lua
package.path = "apps/kt_kit.koplugin/?.lua;" .. package.path
local E = dofile("tools/lib/engine.lua")("apps/kt_clobber.koplugin/app.lua", { "D", "moves", "play", "rollout", "newState" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
-- on a full R x C chequerboard each side has one move per adjacent pair: R(C-1) + C(R-1)
for _, sz in ipairs({ 56, 66, 77, 88 }) do
    local s = E.newState({ size = sz })
    local R, C = math.floor(sz / 10), sz % 10
    local want = R * (C - 1) + C * (R - 1)
    check(#E.moves(s) == want, string.format("%dx%d: %d opening moves, got %d", R, C, want, #E.moves(s)))
    s.turn = 2
    check(#E.moves(s) == want, string.format("%dx%d: second player also %d", R, C, want))
end
-- every move clobbers: the mover lands on an enemy stone, its old square empties, no wrap-around
do
    local s = E.newState({ size = 56 })
    local okm = true
    for _, m in ipairs(E.moves(s)) do
        if s.b[m[3]][m[4]] ~= 2 or math.abs(m[1] - m[3]) + math.abs(m[2] - m[4]) ~= 1 then okm = false end
        local t = E.play(s, m)
        if t.b[m[1]][m[2]] ~= false or t.b[m[3]][m[4]] ~= 1 or t.turn ~= 2 then okm = false end
    end
    check(okm, "every opening move takes an adjacent enemy stone")
    local iso = { b = { { 1, false, 2 } }, R = 1, C = 3, turn = 1 }
    check(#E.moves(iso) == 0, "stones with only empty squares or distance 2 between them can't move")
end
-- playouts: the side that can't move loses, matching full random games under the real rules
do
    math.randomseed(15)
    local okr, ends = true, 0
    for _ = 1, 300 do
        local s = E.newState({ size = 56 })
        local stones = 30
        while true do
            local ms = E.moves(s)
            if #ms == 0 then ends = ends + 1 break end
            s = E.play(s, ms[math.random(#ms)])
            stones = stones - 1
        end
        local cnt = 0
        for r = 1, s.R do for c = 1, s.C do if s.b[r][c] then cnt = cnt + 1 end end end
        if cnt ~= stones then okr = false end
        local w = E.rollout(s)
        if w ~= 3 - s.turn then okr = false end
    end
    check(okr and ends == 300, "300 random games end; one stone gone a move; playout of a finished game names the right winner")
    -- MCTS gives a legal move
    local g = { moves = E.moves, play = E.play, over = function() return nil end, rollout = E.rollout }
    local s = E.newState({ size = 56 })
    local okm = true
    for _ = 1, 10 do
        local ms = E.moves(s)
        if #ms == 0 then break end
        local m = E.D.mcts(g, s, { time = 0.05 })
        local f = false
        for _, x in ipairs(ms) do if x[1] == m[1] and x[2] == m[2] and x[3] == m[3] and x[4] == m[4] then f = true end end
        if not f then okm = false end
        s = E.play(s, m)
    end
    check(okm, "MCTS picks legal moves")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
