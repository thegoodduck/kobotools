-- Vanguard rules: a turn-based tactics campaign on a small grid. No KOReader code here (test.lua runs it).
-- Deterministic: damage has no dice, so what the board predicts is what happens.
local V = {}

V.W, V.H = 8, 10
V.BATTLES = 8

-- terrain: "." plain, "F" forest (+1 defence, costs 2 to enter), "W" water and "R" rock (can't enter)
V.TER = { ["."] = { name = "Plain", cost = 1, def = 0 }, F = { name = "Forest", cost = 2, def = 1 },
          W = { name = "Water", cost = 99, def = 0 }, R = { name = "Rock", cost = 99, def = 0 } }

V.KINDS = {
    knight  = { name = "Knight",  side = "p", hp = 22, atk = 7, def = 3, mv = 3, rmin = 1, rmax = 1, text = "Tough fighter, hits adjacent foes." },
    archer  = { name = "Archer",  side = "p", hp = 14, atk = 6, def = 1, mv = 3, rmin = 2, rmax = 3, text = "Shoots 2 to 3 squares away, not next to her." },
    mage    = { name = "Mage",    side = "p", hp = 12, atk = 6, def = 0, mv = 3, rmin = 1, rmax = 2, splash = true, text = "Blasts 1 to 2 away; foes next to the target take half." },
    cleric  = { name = "Cleric",  side = "p", hp = 15, atk = 3, def = 1, mv = 3, rmin = 1, rmax = 1, heal = 7, text = "Heals an ally 1 to 2 away for 7, or hits adjacent foes." },
    goblin  = { name = "Goblin",  side = "e", hp = 10, atk = 6, def = 1, mv = 3, rmin = 1, rmax = 1 },
    wolf    = { name = "Wolf",    side = "e", hp = 9,  atk = 5, def = 0, mv = 5, rmin = 1, rmax = 1 },
    slinger = { name = "Slinger", side = "e", hp = 9,  atk = 5, def = 0, mv = 3, rmin = 2, rmax = 3 },
    brute   = { name = "Brute",   side = "e", hp = 22, atk = 8, def = 3, mv = 2, rmin = 1, rmax = 1 },
    shaman  = { name = "Shaman",  side = "e", hp = 10, atk = 4, def = 0, mv = 3, rmin = 1, rmax = 2, heal = 5 },
    warlord = { name = "Warlord", side = "e", hp = 40, atk = 9, def = 3, mv = 3, rmin = 1, rmax = 1 },
}
V.PARTY = { "knight", "archer", "mage", "cleric" }
V.LEVEL_XP = 2 -- kills per level; a level gives +3 max HP and +1 attack
V.GROW_HP, V.GROW_ATK_EVERY = 1, 2 -- each battle foes get +1 HP, and +1 attack every 2 battles

-- enemy roster for battle n
local ROSTER = {
    { "goblin", "goblin", "wolf" },
    { "goblin", "goblin", "wolf", "slinger" },
    { "goblin", "wolf", "wolf", "slinger", "goblin" },
    { "brute", "goblin", "slinger", "slinger", "wolf" },
    { "brute", "shaman", "goblin", "goblin", "wolf", "slinger" },
    { "brute", "brute", "shaman", "slinger", "wolf", "wolf" },
    { "brute", "brute", "shaman", "shaman", "slinger", "slinger", "goblin" },
    { "warlord", "brute", "shaman", "slinger", "wolf", "goblin" },
}

-- exact LCG: seed * 1103515245 can pass 2^53, where doubles drop low bits (the old one-line version
-- fell into a shared 10466-step cycle), so the multiplier is split: 1103515245 = 16838 * 65536 + 20077
local function lcg(x)
    return ((x * 16838 % 32768) * 65536 + x * 20077 + 12345) % 2147483648
end
-- a new game's seed: nearby seeds (dates, clock times) would otherwise give games that differ by a
-- fixed step in every draw (e.g. the first draw cycling over consecutive days); low half x high half breaks that
local function mixSeed(x)
    x = lcg(math.floor(x) % 2147483648)
    x = (x + (x % 65536) * math.floor(x / 65536) + 1) % 2147483648
    return lcg(lcg(x))
end
local function rnd(s, n)
    s.seed = lcg(s.seed % 2147483648)
    return math.floor(s.seed / 65536) % n + 1 -- high bits: the low bits of this generator repeat quickly
end
V.rnd = rnd
V.mixSeed = mixSeed

local function idx(x, y) return (y - 1) * V.W + x end
V.idx = idx

function V.terrain(s, x, y)
    if x < 1 or y < 1 or x > V.W or y > V.H then return nil end
    return s.map:sub(idx(x, y), idx(x, y))
end

function V.unitAt(s, x, y)
    for _, u in ipairs(s.units) do if u.hp > 0 and u.x == x and u.y == y then return u end end
end

local function makeMap(s)
    local t = {}
    for i = 1, V.W * V.H do t[i] = "." end
    local n = 9 + rnd(s, 5)
    for _ = 1, n do
        local x, y = rnd(s, V.W), 3 + rnd(s, V.H - 4) -- keep the two starting rows clear
        local r = rnd(s, 10)
        t[idx(x, y)] = r <= 6 and "F" or r <= 8 and "W" or "R"
    end
    return table.concat(t)
end

local function newUnit(s, kind, x, y)
    local k = V.KINDS[kind]
    s.nextid = s.nextid + 1
    return { id = s.nextid, kind = kind, side = k.side, x = x, y = y, hp = k.hp, maxhp = k.hp, atk = k.atk,
             def = k.def, xp = 0, lvl = 1, moved = false, acted = false }
end

function V.new(seed)
    local s = { seed = mixSeed(seed or 1), battle = 0, nextid = 0, units = {}, party = {}, state = "battle",
                turn = 1, log = {}, kills = 0, turns_total = 0 }
    for i, k in ipairs(V.PARTY) do s.party[i] = { kind = k, xp = 0, lvl = 1 } end
    V.startBattle(s)
    return s
end

local events -- collects what happens during endTurn, for its return value
local function say(s, t)
    table.insert(s.log, 1, t)
    while #s.log > 40 do table.remove(s.log) end
    if events then events[#events + 1] = t end
end
V.say = say

function V.startBattle(s)
    s.battle = s.battle + 1
    s.map = makeMap(s)
    s.units = {}
    s.turn = 1
    s.state = "battle"
    -- party on the bottom row, in the middle
    local px = { 3, 4, 5, 6 }
    for i, p in ipairs(s.party) do
        local u = newUnit(s, p.kind, px[i], V.H)
        u.lvl, u.xp = p.lvl, p.xp
        u.maxhp = u.maxhp + 3 * (p.lvl - 1); u.hp = u.maxhp; u.atk = u.atk + (p.lvl - 1)
        u.slot = i
        s.units[#s.units + 1] = u
    end
    local ros = ROSTER[math.min(s.battle, #ROSTER)]
    local spots = {}
    for y = 1, 2 do for x = 1, V.W do spots[#spots + 1] = { x, y } end end
    for _, kind in ipairs(ros) do
        local k = table.remove(spots, rnd(s, #spots))
        local u = newUnit(s, kind, k[1], k[2])
        -- foes grow tougher as the campaign goes on
        u.maxhp = u.maxhp + V.GROW_HP * (s.battle - 1); u.hp = u.maxhp
        u.atk = u.atk + math.floor((s.battle - 1) / V.GROW_ATK_EVERY)
        s.units[#s.units + 1] = u
    end
    say(s, "Battle " .. s.battle .. " of " .. V.BATTLES .. ": " .. #ros .. " foes.")
end

function V.unit(s, id) for _, u in ipairs(s.units) do if u.id == id then return u end end end

function V.alive(s, side)
    local n = 0
    for _, u in ipairs(s.units) do if u.hp > 0 and u.side == side then n = n + 1 end end
    return n
end

-- squares a unit can move to this turn: { [idx] = cost }, including where it stands
function V.reach(s, u)
    local best = { [idx(u.x, u.y)] = 0 }
    local frontier = { { u.x, u.y, 0 } }
    local mv = V.KINDS[u.kind].mv
    while #frontier > 0 do
        local c = table.remove(frontier, 1)
        for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local nx, ny = c[1] + d[1], c[2] + d[2]
            local t = V.terrain(s, nx, ny)
            if t then
                local nc = c[3] + V.TER[t].cost
                local o = V.unitAt(s, nx, ny)
                -- you may pass through allies but not foes
                if nc <= mv and (not o or o.side == u.side) and (best[idx(nx, ny)] == nil or best[idx(nx, ny)] > nc) then
                    best[idx(nx, ny)] = nc
                    frontier[#frontier + 1] = { nx, ny, nc }
                end
            end
        end
    end
    -- can't end on an occupied square (other than its own)
    for i in pairs(best) do
        local x, y = (i - 1) % V.W + 1, math.floor((i - 1) / V.W) + 1
        local o = V.unitAt(s, x, y)
        if o and o ~= u then best[i] = nil end
    end
    return best
end

local function dist(ax, ay, bx, by) return math.abs(ax - bx) + math.abs(ay - by) end
V.dist = dist

-- walking cost from every square to (tx, ty) around water, rock and forest (units ignored):
-- { [idx] = cost }; squares that can't reach it are missing
function V.costTo(s, tx, ty)
    local best = { [idx(tx, ty)] = 0 }
    local open = { { tx, ty, 0 } }
    while #open > 0 do
        local k = 1
        for i = 2, #open do if open[i][3] < open[k][3] then k = i end end
        local c = table.remove(open, k)
        if best[idx(c[1], c[2])] == c[3] then
            local here = V.TER[V.terrain(s, c[1], c[2])].cost -- cost of stepping onto (c1, c2) from a neighbour
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local nx, ny = c[1] + d[1], c[2] + d[2]
                local t = V.terrain(s, nx, ny)
                if t and V.TER[t].cost < 99 then
                    local nc = c[3] + (here < 99 and here or 1)
                    if best[idx(nx, ny)] == nil or nc < best[idx(nx, ny)] then
                        best[idx(nx, ny)] = nc
                        open[#open + 1] = { nx, ny, nc }
                    end
                end
            end
        end
    end
    return best
end

-- damage that attacker a would deal to b if a stood at (ax, ay)
function V.damage(s, a, b)
    local t = V.terrain(s, b.x, b.y)
    return math.max(1, a.atk - b.def - V.TER[t].def)
end

function V.inRange(a, ax, ay, b)
    local k = V.KINDS[a.kind]
    local d = dist(ax, ay, b.x, b.y)
    return d >= k.rmin and d <= k.rmax
end

-- foes a can hit from (ax, ay); heal targets for healers (injured allies 1..2 away)
function V.targets(s, a, ax, ay)
    local foes, allies = {}, {}
    local k = V.KINDS[a.kind]
    for _, b in ipairs(s.units) do
        if b.hp > 0 and b ~= a then
            if b.side ~= a.side and V.inRange(a, ax, ay, b) then foes[#foes + 1] = b end
            if k.heal and b.side == a.side and b.hp < b.maxhp and dist(ax, ay, b.x, b.y) <= 2 then allies[#allies + 1] = b end
        end
    end
    return foes, allies
end

local function gainXP(s, a)
    if a.side ~= "p" then return end
    a.xp = a.xp + 1
    s.kills = s.kills + 1
    if a.xp >= V.LEVEL_XP * a.lvl then
        a.lvl = a.lvl + 1
        a.maxhp = a.maxhp + 3; a.hp = a.hp + 3; a.atk = a.atk + 1
        say(s, V.KINDS[a.kind].name .. " reached level " .. a.lvl .. "!")
    end
end

local function hurt(s, a, b, n)
    b.hp = math.max(0, b.hp - n)
    if b.hp == 0 then
        say(s, V.KINDS[a.kind].name .. " defeated " .. V.KINDS[b.kind].name .. ".")
        gainXP(s, a)
    end
end

-- move unit u to (x, y); false if not allowed
function V.move(s, u, x, y)
    if s.state ~= "battle" or u.moved or u.acted or u.hp <= 0 then return false end
    local r = V.reach(s, u)
    if not r[idx(x, y)] then return false end
    u.x, u.y, u.moved = x, y, true
    return true
end

-- u attacks foe b (or heals ally b); ends u's turn
function V.act(s, u, b)
    if s.state ~= "battle" or u.acted or u.hp <= 0 or not b or b.hp <= 0 then return false end
    local k = V.KINDS[u.kind]
    if b.side == u.side then
        if not k.heal or b.hp >= b.maxhp or dist(u.x, u.y, b.x, b.y) > 2 then return false end
        local n = math.min(k.heal, b.maxhp - b.hp)
        b.hp = b.hp + n
        say(s, k.name .. " healed " .. V.KINDS[b.kind].name .. " for " .. n .. ".")
    else
        if not V.inRange(u, u.x, u.y, b) then return false end
        local n = V.damage(s, u, b)
        say(s, k.name .. " hit " .. V.KINDS[b.kind].name .. " for " .. n .. ".")
        if k.splash then
            local near = {}
            for _, c in ipairs(s.units) do
                if c.hp > 0 and c.side == b.side and c ~= b and dist(c.x, c.y, b.x, b.y) == 1 then near[#near + 1] = c end
            end
            hurt(s, u, b, n)
            for _, c in ipairs(near) do hurt(s, u, c, math.max(1, math.floor(V.damage(s, u, c) / 2))) end
        else
            hurt(s, u, b, n)
        end
    end
    u.acted, u.moved = true, true
    V.check(s)
    return true
end

function V.wait(s, u)
    if s.state ~= "battle" or u.hp <= 0 then return false end
    u.acted, u.moved = true, true
    return true
end

function V.check(s)
    if s.state ~= "battle" then return end
    if V.alive(s, "e") == 0 then
        -- the party keeps levels; the fallen come back for the next battle
        for _, u in ipairs(s.units) do if u.slot then s.party[u.slot].xp, s.party[u.slot].lvl = u.xp, u.lvl end end
        s.turns_total = s.turns_total + s.turn
        if s.battle >= V.BATTLES then s.state = "victory"; say(s, "The Warlord is beaten. The valley is safe!")
        else s.state = "won"; say(s, "Battle " .. s.battle .. " won in " .. s.turn .. " turns.") end
    elseif V.alive(s, "p") == 0 then
        s.state = "lost"
        say(s, "Your party fell in battle " .. s.battle .. ".")
    end
end

function V.nextBattle(s)
    if s.state ~= "won" then return false end
    V.startBattle(s)
    return true
end

-- Enemy turn: each foe picks the best attack it can reach, else walks toward the nearest hero.
local function plan(s, u)
    local k = V.KINDS[u.kind]
    local r = V.reach(s, u)
    local best, bscore
    for i, cost in pairs(r) do
        local x, y = (i - 1) % V.W + 1, math.floor((i - 1) / V.W) + 1
        local tdef = V.TER[V.terrain(s, x, y)].def
        -- heal first if a shaman can
        if k.heal then
            for _, b in ipairs(s.units) do
                if b.hp > 0 and b.side == u.side and b ~= u and b.hp <= b.maxhp - 4 and dist(x, y, b.x, b.y) <= 2 then
                    local sc = 100 + (b.maxhp - b.hp) - cost * 0.1 + tdef
                    if not bscore or sc > bscore then best, bscore = { x = x, y = y, heal = b }, sc end
                end
            end
        end
        for _, b in ipairs(s.units) do
            if b.hp > 0 and b.side ~= u.side and dist(x, y, b.x, b.y) >= k.rmin and dist(x, y, b.x, b.y) <= k.rmax then
                local dmg = math.max(1, u.atk - b.def - V.TER[V.terrain(s, b.x, b.y)].def)
                local sc = dmg * 3 + (dmg >= b.hp and 40 or 0) + tdef * 2 - cost * 0.1 + (b.kind == "cleric" and 2 or 0) + (b.kind == "mage" and 2 or 0)
                if not bscore or sc > bscore then best, bscore = { x = x, y = y, foe = b }, sc end
            end
        end
    end
    if best then return best end
    -- no target: walk toward the nearest hero along the ground (around water and rock)
    return V.approach(s, u, r)
end
V.plan = plan

-- the reachable square (from r = V.reach) that gets u closest, by walking cost, to the nearest foe
function V.approach(s, u, r, keep)
    local maps = {}
    for _, b in ipairs(s.units) do
        if b.hp > 0 and b.side ~= u.side then maps[#maps + 1] = V.costTo(s, b.x, b.y) end
    end
    if #maps == 0 then return nil end
    local bx, by, bd
    for i in pairs(r) do
        local x, y = (i - 1) % V.W + 1, math.floor((i - 1) / V.W) + 1
        local d
        for _, m in ipairs(maps) do if m[i] and (not d or m[i] < d) then d = m[i] end end
        d = d or 1000 + dist(x, y, u.x, u.y)
        if keep then d = math.abs(d - keep) end -- ranged heroes keep some distance
        d = d - V.TER[V.terrain(s, x, y)].def * 0.5
        if not bd or d < bd then bx, by, bd = x, y, d end
    end
    return { x = bx, y = by }
end

function V.endTurn(s)
    if s.state ~= "battle" then return {} end
    events = {}
    for _, u in ipairs(s.units) do
        if u.side == "e" and u.hp > 0 and s.state == "battle" then
            local p = plan(s, u)
            if p then
                u.x, u.y = p.x, p.y
                if p.heal then
                    local n = math.min(V.KINDS[u.kind].heal, p.heal.maxhp - p.heal.hp)
                    p.heal.hp = p.heal.hp + n
                    say(s, "Shaman healed " .. V.KINDS[p.heal.kind].name .. " for " .. n .. ".")
                elseif p.foe then
                    local n = V.damage(s, u, p.foe)
                    say(s, V.KINDS[u.kind].name .. " hit " .. V.KINDS[p.foe.kind].name .. " for " .. n .. ".")
                    hurt(s, u, p.foe, n)
                    if p.foe.hp == 0 then say(s, V.KINDS[p.foe.kind].name .. " is down!") end
                    V.check(s)
                end
            end
        end
    end
    if s.state == "battle" then
        s.turn = s.turn + 1
        for _, u in ipairs(s.units) do u.moved, u.acted = false, false end
    end
    local out = events
    events = nil
    return out
end

function V.score(s)
    local lv = 0
    for _, p in ipairs(s.party) do lv = lv + p.lvl end
    local won = s.battle - ((s.state == "lost" or s.state == "battle") and 1 or 0)
    return won * 100 + lv * 10 + s.kills * 2 - s.turns_total
end

return V
