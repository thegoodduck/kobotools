-- Mancala (Kalah 6x4) rules: sowing skips the opponent's store, extra turn in your own store,
-- captures from the opposite pit, the end-of-game sweep, 48 seeds always, AI vs AI games.
-- Run: luajit apps/kt_mancala.koplugin/test.lua
local E = dofile("tools/lib/engine.lua")("apps/kt_mancala.koplugin/app.lua", { "newPits", "sow", "chooseMove" })
local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end
local function sum(p) local s = 0 for i = 1, 14 do s = s + p[i] end return s end
local function P(t) local p = {} for i = 1, 14 do p[i] = t[i] or 0 end return p end

local p = E.newPits()
check(sum(p) == 48 and p[7] == 0 and p[14] == 0 and p[1] == 4 and p[13] == 4, "start: 4 seeds in each of 12 pits")
-- pit 3 (4 seeds) ends in the store: extra turn
local nxt, last = E.sow(p, 3, 1)
check(nxt == 1 and last == 7 and p[7] == 1 and p[3] == 0 and p[4] == 5, "pit 3 ends in the store: another turn")
-- the opponent's store is skipped
do
    local q = P({ [6] = 10, [1] = 1, [8] = 1 })
    local _, li = E.sow(q, 6, 1) -- 7, 8..13, (skip 14), 1, 2, 3
    check(q[14] == 0 and q[7] >= 1 and li == 3 and sum(q) == 12, "sowing 10 from pit 6 skips the opponent's store and ends in pit 3")
    local r = P({ [13] = 9, [1] = 1, [9] = 1 })
    E.sow(r, 13, 2) -- 14, 1..6, (skip 7), 8, 9
    check(r[7] == 0 and r[14] == 1 and r[9] == 2, "player 2 skips player 1's store")
end
-- capture: last seed in an own empty pit takes the opposite pit (pit i faces 14 - i)
do
    local q = P({ [2] = 1, [11] = 5, [6] = 1, [8] = 2 })
    local nx, li, cap = E.sow(q, 2, 1)
    check(li == 3 and cap == 6 and q[7] == 6 and q[3] == 0 and q[11] == 0 and nx == 2, "pit 3 lands empty: takes 5 from pit 11 plus its own seed")
    local e = P({ [2] = 1, [6] = 1, [8] = 2 })
    local _, _, cap2 = E.sow(e, 2, 1)
    check(cap2 == 0 and e[3] == 1, "no capture when the opposite pit is empty")
    local o = P({ [6] = 3, [2] = 1, [9] = 1, [12] = 4 }) -- 7, 8, 9: last in opponent's pit, no capture
    local _, li3, cap3 = E.sow(o, 6, 1)
    check(li3 == 9 and cap3 == 0, "landing on the opponent's side captures nothing")
end
-- end of game: one side empty, the rest go to the other side's owner
do
    local q = P({ [6] = 1, [7] = 20, [10] = 3, [14] = 24 })
    local nx = E.sow(q, 6, 1)
    check(nx == 0 and q[7] == 21 and q[14] == 27 and sum(q) == 48, "the last seed moved empties a side: game over, 3 seeds swept to player 2")
end
-- AI vs AI and random games: 48 seeds, legal moves, everything ends
do
    math.randomseed(2)
    local okAll, games, wins = true, 300, { 0, 0, 0 }
    for g = 1, games do
        local q, who, steps = E.newPits(), 1, 0
        while who ~= 0 and steps < 500 do
            local pit
            if g % 2 == 0 then pit = E.chooseMove(q, who, (who == 1) and 1 or 2)
            else
                local opts = {}
                local lo = who == 1 and 0 or 7
                for k = 1, 6 do if q[lo + k] > 0 then opts[#opts + 1] = lo + k end end
                pit = opts[math.random(#opts)]
            end
            if not pit or q[pit] == 0 or (who == 1 and (pit < 1 or pit > 6)) or (who == 2 and (pit < 8 or pit > 13)) then okAll = false break end
            who = E.sow(q, pit, who)
            if sum(q) ~= 48 then okAll = false end
            steps = steps + 1
        end
        if who ~= 0 then okAll = false end
        local d = q[7] - q[14]
        wins[d > 0 and 1 or (d < 0 and 2 or 3)] = wins[d > 0 and 1 or (d < 0 and 2 or 3)] + 1
    end
    check(okAll, string.format("%d games end with 48 seeds in the stores (P1 %d, P2 %d, ties %d)", games, wins[1], wins[2], wins[3]))
end
-- the AI at every level answers with a legal pit of its own side
do
    local okAll = true
    for lv = 1, 3 do
        local q = E.newPits()
        local pit = E.chooseMove(q, 2, lv)
        if not pit or pit < 8 or pit > 13 or q[pit] == 0 then okAll = false end
    end
    check(okAll, "AI picks a legal pit at Easy, Normal and Hard")
end
print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
