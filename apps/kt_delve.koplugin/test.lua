-- Tests for ktdelve.lua: luajit apps/kt_delve.koplugin/test.lua
local dir = arg and arg[0]:match("^(.*)/[^/]*$") or "."
package.path = dir .. "/?.lua;" .. package.path
local D = require("ktdelve")
local fails, checks = 0, 0
local function check(c, msg) checks = checks + 1; if not c then fails = fails + 1; print("FAIL: " .. msg) end end

local s = D.new(42)
check(#s.deck == 10 and s.hp == 60 and s.state == "map", "new run")
check(#s.choices == 2 and s.choices[1] == "fight", "floor 1 offers fights")
check(D.enter(s, 1) and s.state == "fight" and s.floor == 1, "enter a fight")
check(#s.hand == 5 and s.energy == 3, "draw 5, 3 energy")
local total = #s.hand + #s.draw + #s.discard
check(total == 10, "cards conserved")
-- play everything affordable
local played = 0
while true do
    local any = false
    for i = 1, #s.hand do if D.canPlay(s, i) then D.play(s, i); played = played + 1; any = true break end end
    if not any or s.state ~= "fight" then break end
end
check(played >= 3, "played cards: " .. played)
check(s.energy >= 0, "energy never negative")

-- damage, block, strength, weak
local f = D.new(1); D.enter(f, 1)
f.enemies = { { kind = "rat", hp = 50, max = 50, block = 0, poison = 0, weak = 0, str = 0, move = 1 } }
f.hand = { "slash", "rally", "slash", "hex", "slash" }; f.energy = 10
D.play(f, 1, 1)
check(f.enemies[1].hp == 44, "slash 6 (" .. f.enemies[1].hp .. ")")
D.play(f, 1, 1) -- rally
D.play(f, 1, 1) -- slash with +2
check(f.enemies[1].hp == 36, "strength adds 2 (" .. f.enemies[1].hp .. ")")
D.play(f, 1, 1) -- hex
D.play(f, 1, 1) -- slash 8 * 1.5 = 12
check(f.enemies[1].hp == 24, "hex: +50% (" .. f.enemies[1].hp .. ")")
f.enemies[1].block = 5; f.hand = { "lunge" }; f.energy = 2
D.play(f, 1, 1) -- 15 (13+2), * 1.5 = 22, -5 block = 17
check(f.enemies[1].hp == 7 and f.enemies[1].block == 0, "block absorbs (" .. f.enemies[1].hp .. ")")

-- enemy turn: attack hits block first, then hp; poison ticks; intent cycles
local g = D.new(2); D.enter(g, 1)
g.enemies = { { kind = "bandit", hp = 30, max = 30, block = 0, poison = 3, weak = 0, str = 0, move = 1 } }
g.block = 4; g.hp = 60
D.endTurn(g)
check(g.hp == 57, "7 attack - 4 block = 3 damage (hp " .. g.hp .. ")")
check(g.enemies[1].hp == 27 and g.enemies[1].poison == 2, "enemy poison ticks")
check(g.enemies[1].move == 2, "intent advances")
check(#g.hand == 5 and g.energy == 3 and g.block == 0, "new turn: block resets, draw 5")

-- winning a fight gives a reward and returns to the map
local h = D.new(3); D.enter(h, 1)
for _, e in ipairs(h.enemies) do e.hp = 1 end
h.hand = { "cleave" }; h.energy = 1
D.play(h, 1)
check(h.state == "reward" and #h.offer == 3 and h.gold == 12, "reward after the fight")
local n = #h.deck
D.takeReward(h, 2)
check(#h.deck == n + 1 and h.state == "map" and #h.choices >= 1, "card added, back to map")

-- camp and shrine
local k = D.new(4); k.state = "camp"; k.hp = 30
D.camp(k, "rest")
check(k.hp == 48 and k.state == "map", "rest heals 30%")
k.state = "shrine"; local before = #k.deck
D.shrine(k, 1)
check(#k.deck == before - 1, "shrine removes a card")

local sh = D.new(9); sh.state = "shrine"; sh.gold = 10
check(not D.shrineShop(sh), "shop needs 30 gold")
sh.gold = 40
check(D.shrineShop(sh) and sh.gold == 10 and sh.state == "reward" and #sh.offer == 3, "shop offers 3 cards for 30 gold")

-- full simulated runs with a greedy bot: some win, all end cleanly, nothing breaks
local wins, deaths, floors = 0, 0, 0
for seed = 1, 300 do
    local r = D.new(seed * 7919)
    local guard = 0
    while r.state ~= "dead" and r.state ~= "victory" and guard < 2000 do
        guard = guard + 1
        if r.state == "map" then
            local pick = 1
            for i, c in ipairs(r.choices) do if c == "camp" and r.hp < r.maxhp * 0.5 then pick = i end end
            D.enter(r, pick)
        elseif r.state == "fight" then
            local acted = false
            -- prefer block when the enemy attacks hard, else attack the weakest
            local incoming = 0
            for _, i in ipairs(D.alive(r)) do local _, m = D.intent(r.enemies[i]); incoming = incoming + (m.a or 0) * (m.hits or 1) end
            local alive = D.alive(r)
            local tgt = alive[1]
            for _, i in ipairs(alive) do if r.enemies[i].hp < r.enemies[tgt].hp then tgt = i end end
            for i = 1, #r.hand do
                local c = D.CARDS[r.hand[i]]
                local wantBlock = incoming > r.block + 4
                if D.canPlay(r, i) and ((wantBlock and c.block) or (not wantBlock and c.kind ~= "skill") or c.cost == 0) then
                    D.play(r, i, tgt); acted = true; break
                end
            end
            if not acted then
                for i = 1, #r.hand do if D.canPlay(r, i) then D.play(r, i, tgt); acted = true break end end
            end
            if not acted and r.state == "fight" then D.endTurn(r) end
            check(#r.hand + #r.draw + #r.discard + #r.exhausted == #r.deck or r.state ~= "fight", "cards conserved in run " .. seed)
        elseif r.state == "reward" then D.takeReward(r, 1)
        elseif r.state == "camp" then D.camp(r, r.hp < r.maxhp * 0.7 and "rest" or "train")
        elseif r.state == "shrine" then
            local idx
            for i, c in ipairs(r.deck) do if c == "jab" or c == "parry" then idx = i end end
            D.shrine(r, idx)
        end
    end
    check(guard < 2000, "run " .. seed .. " ends")
    if r.state == "victory" then wins = wins + 1 else deaths = deaths + 1 end
    floors = floors + r.floor
    DIED = DIED or {}; DIED[r.floor] = (DIED[r.floor] or 0) + (r.state == "dead" and 1 or 0)
end
for f2 = 1, 12 do io.write(f2, ":", (DIED or {})[f2] or 0, " ") end print()
print(string.format("greedy bot: %d wins, %d deaths in 300 runs, average floor %.1f", wins, deaths, floors / 300))
check(wins > 0, "the boss can be beaten")
check(deaths > 30, "it isn't trivial")
-- the random generator is the exact LCG (checked against 64-bit integer maths), has no short cycle,
-- and nearby seeds (consecutive days, Next) do not step through the same pattern
do
    local r = { seed = 1767052800 }
    local ref, ok = 1767052800ULL, true
    for _ = 1, 2000 do
        D.rnd(r, 6)
        ref = (ref * 1103515245ULL + 12345ULL) % 2147483648ULL
        if tonumber(ref) ~= r.seed then ok = false end
    end
    check(ok, "rnd is exact")
    local seen, rep = {}, false
    for _ = 1, 30000 do D.rnd(r, 6); if seen[r.seed] then rep = true end; seen[r.seed] = true end
    check(not rep, "no repeat in 30000 draws (the inexact version cycled every 10466)")
    -- seeds a fixed step apart (like the daily seeds of one month): with a linear start the draws of
    -- neighbouring games differ by a constant, so the day-to-day differences take only one or two values
    local runs, diffs, nd = {}, {}, 0
    for d = 1, 28 do runs[d] = D.rnd({ seed = D.mixSeed((20270200 + d) * 7919 + 17) }, 20) end
    check(D.new(5).seed == D.new(5).seed, "same seed, same game")
    for d = 2, 28 do local k = (runs[d] - runs[d - 1]) % 20; if not diffs[k] then diffs[k] = true; nd = nd + 1 end end
    check(nd >= 6, "nearby seeds give unrelated games (" .. nd .. " different day-to-day steps)")
end

print(string.format("%d checks, %d failed", checks, fails))
os.exit(fails == 0 and 0 or 1)
