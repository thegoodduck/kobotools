-- Bastion: turn-based tower defense (game rules, no KOReader code; tested by test.lua under LuaJIT).
-- The board is COLS x ROWS tiles; a winding road runs from the top edge to the bottom edge.
-- Build towers on grass; each turn enemies walk along the road and towers shoot the enemy that
-- is furthest along within range. Leaks cost lives; kills pay gold; 20 waves to win, then endless.
local B = {}
B.COLS, B.ROWS = 9, 12
B.WIN_WAVE = 20

B.TOWERS = {
    { id = "archer", name = "Archer", letter = "A", cost = 10, range = 2.3, dmg = 2, rate = 1, desc = "Quick shots at one enemy" },
    { id = "frost", name = "Frost", letter = "F", cost = 15, range = 2.0, dmg = 1, rate = 1, slow = 2, desc = "Chills one enemy: it moves at half speed for 2 turns" },
    { id = "cannon", name = "Cannon", letter = "C", cost = 25, range = 1.6, dmg = 5, rate = 2, splash = 1.1, desc = "Heavy shell every 2nd turn, hits everything on and next to the target" },
    { id = "storm", name = "Storm", letter = "S", cost = 40, range = 3.0, dmg = 3, rate = 2, chain = 3, desc = "Lightning every 2nd turn that jumps to 3 enemies" },
}
B.BY_ID = {}
for _, t in ipairs(B.TOWERS) do B.BY_ID[t.id] = t end

B.ENEMIES = {
    grunt = { name = "Grunt", hp = 6, speed = 1, bounty = 2 },
    runner = { name = "Runner", hp = 4, speed = 2, bounty = 2 },
    brute = { name = "Brute", hp = 18, speed = 1, armor = 1, bounty = 5 },
    boss = { name = "Warlord", hp = 70, speed = 1, armor = 2, bounty = 25, lives = 5 },
}

-- small deterministic RNG so a game can be saved and replayed (state.seed advances)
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
local function rnd(state, n)
    state.seed = lcg(state.seed % 2147483648)
    return math.floor(state.seed / 65536) % n + 1
end
B.rnd = rnd
B.mixSeed = mixSeed

-- road: down from a random top column, alternating with horizontal runs 2 rows apart
function B.makePath(state)
    local path = {}
    local c = rnd(state, B.COLS)
    local r = 1
    path[#path + 1] = { c = c, r = r }
    while r < B.ROWS do
        local down = math.min(2, B.ROWS - r)
        for _ = 1, down do r = r + 1; path[#path + 1] = { c = c, r = r } end
        if r < B.ROWS then
            local nc
            repeat nc = rnd(state, B.COLS) until math.abs(nc - c) >= 3
            local step = nc > c and 1 or -1
            while c ~= nc do c = c + step; path[#path + 1] = { c = c, r = r } end
        end
    end
    return path
end

function B.new(seed)
    local s = { seed = mixSeed(seed or 1), gold = 40, lives = 20, wave = 0, turn = 0, towers = {}, enemies = {}, queue = {}, running = false, kills = 0, log = "" }
    s.path = B.makePath(s)
    s.onpath = {}
    for i, p in ipairs(s.path) do s.onpath[p.r * 100 + p.c] = i end
    return s
end

function B.key(c, r) return r * 100 + c end
function B.towerAt(s, c, r)
    for i, t in ipairs(s.towers) do if t.c == c and t.r == r then return t, i end end
end
function B.canBuild(s, c, r)
    return c >= 1 and c <= B.COLS and r >= 1 and r <= B.ROWS and not s.onpath[B.key(c, r)] and not B.towerAt(s, c, r)
end

-- tower stats at its level (1..3): +50% damage per level, +0.5 range at level 3
function B.stats(t)
    local d = B.BY_ID[t.id]
    local lv = t.level or 1
    return { dmg = math.floor(d.dmg * (1 + 0.5 * (lv - 1)) + 0.5), range = d.range + (lv >= 3 and 0.5 or 0), rate = d.rate, slow = d.slow, splash = d.splash, chain = d.chain }
end
function B.upgradeCost(t) return (t.level or 1) < 3 and math.floor(B.BY_ID[t.id].cost * (t.level or 1) * 0.8 + 0.5) or nil end
function B.sellValue(t)
    local spent = B.BY_ID[t.id].cost
    for lv = 1, (t.level or 1) - 1 do spent = spent + math.floor(B.BY_ID[t.id].cost * lv * 0.8 + 0.5) end
    return math.floor(spent * 0.6)
end

function B.build(s, id, c, r)
    local d = B.BY_ID[id]
    if not d or not B.canBuild(s, c, r) then return false, "Can't build there" end
    if s.gold < d.cost then return false, "Not enough gold" end
    s.gold = s.gold - d.cost
    s.towers[#s.towers + 1] = { id = id, c = c, r = r, level = 1, cool = 0 }
    return true
end
function B.upgrade(s, t)
    local cost = B.upgradeCost(t)
    if not cost then return false, "Already at the top level" end
    if s.gold < cost then return false, "Not enough gold" end
    s.gold = s.gold - cost
    t.level = t.level + 1
    return true
end
function B.sell(s, t)
    for i, x in ipairs(s.towers) do
        if x == t then table.remove(s.towers, i); s.gold = s.gold + B.sellValue(t); return true end
    end
    return false
end

-- the enemies of wave n (in spawn order)
function B.waveList(n)
    local list = {}
    local scale = 1 + 0.22 * (n - 1)
    local function add(kind, k) for _ = 1, k do list[#list + 1] = kind end end
    add("grunt", 4 + n)
    if n >= 3 then add("runner", math.floor(n / 2) + 1) end
    if n >= 5 then add("brute", math.floor((n - 3) / 2)) end
    if n % 5 == 0 then add("boss", math.floor(n / 10) + 1) end
    -- interleave a little so fast enemies don't all come last
    local out = {}
    local i, j = 1, #list
    while i <= j do out[#out + 1] = list[i]; if i ~= j then out[#out + 1] = list[j] end; i = i + 1; j = j - 1 end
    return out, scale
end

function B.startWave(s)
    if s.running or s.lives <= 0 then return false end
    s.wave = s.wave + 1
    local list, scale = B.waveList(s.wave)
    s.queue = {}
    for _, kind in ipairs(list) do
        local e = B.ENEMIES[kind]
        local hp = math.floor(e.hp * scale + 0.5)
        s.queue[#s.queue + 1] = { kind = kind, hp = hp, max = hp, pos = 0, slow = 0, armor = e.armor or 0 }
    end
    s.running = true
    s.log = "Wave " .. s.wave .. ": " .. #list .. " enemies"
    return true
end

local function dist(t, e, path)
    local p = path[math.max(1, math.min(#path, math.floor(e.pos)))]
    local dc, dr = t.c - p.c, t.r - p.r
    return math.sqrt(dc * dc + dr * dr), p
end

local function hit(s, e, dmg)
    local d = math.max(1, dmg - (e.armor or 0))
    e.hp = e.hp - d
end

-- one turn: spawn, move, shoot, collect. Returns a short event text.
function B.step(s)
    if not s.running then return "" end
    s.turn = s.turn + 1
    local ev = {}
    -- spawn one enemy per turn
    if #s.queue > 0 then
        local e = table.remove(s.queue, 1)
        e.pos = 1
        s.enemies[#s.enemies + 1] = e
    end
    -- move (newly spawned ones too: they enter on tile 1 and start walking next turn)
    for _, e in ipairs(s.enemies) do
        if e.entered then
            local sp = B.ENEMIES[e.kind].speed
            if e.slow > 0 then
                e.slow = e.slow - 1
                e.half = not e.half
                if e.half then sp = math.max(0, sp - 1) end
                if sp == 0 and not e.half then sp = 1 end
            end
            e.pos = e.pos + sp
        else e.entered = true end
    end
    -- leaks
    local leaked = 0
    for i = #s.enemies, 1, -1 do
        local e = s.enemies[i]
        if e.pos > #s.path then
            local l = B.ENEMIES[e.kind].lives or 1
            s.lives = math.max(0, s.lives - l)
            leaked = leaked + l
            table.remove(s.enemies, i)
        end
    end
    if leaked > 0 then ev[#ev + 1] = "-" .. leaked .. " lives" end
    -- towers shoot
    for _, t in ipairs(s.towers) do
        t.cool = (t.cool or 0) - 1
        if t.cool <= 0 then
            local st = B.stats(t)
            local best, bestpos
            for _, e in ipairs(s.enemies) do
                if e.hp > 0 and dist(t, e, s.path) <= st.range + 0.01 and (not best or e.pos > bestpos) then best, bestpos = e, e.pos end
            end
            if best then
                t.cool = st.rate
                t.shot = s.turn
                hit(s, best, st.dmg)
                if st.slow then best.slow = math.max(best.slow, st.slow) end
                if st.splash then
                    local _, p0 = dist(t, best, s.path)
                    for _, e in ipairs(s.enemies) do
                        if e ~= best and e.hp > 0 then
                            local p = s.path[math.max(1, math.min(#s.path, math.floor(e.pos)))]
                            if math.abs(p.c - p0.c) + math.abs(p.r - p0.r) <= st.splash then hit(s, e, math.floor(st.dmg / 2)) end
                        end
                    end
                end
                if st.chain then
                    local n = 1
                    for _, e in ipairs(s.enemies) do
                        if n >= st.chain then break end
                        if e ~= best and e.hp > 0 and dist(t, e, s.path) <= st.range + 1 then hit(s, e, st.dmg); n = n + 1 end
                    end
                end
            end
        end
    end
    -- collect the dead
    local gained, killed = 0, 0
    for i = #s.enemies, 1, -1 do
        local e = s.enemies[i]
        if e.hp <= 0 then
            gained = gained + B.ENEMIES[e.kind].bounty
            killed = killed + 1
            table.remove(s.enemies, i)
        end
    end
    s.gold = s.gold + gained
    s.kills = s.kills + killed
    if killed > 0 then ev[#ev + 1] = killed .. " down, +" .. gained .. " gold" end
    -- wave over?
    if s.lives <= 0 then
        s.running = false
        s.enemies, s.queue = {}, {}
        ev[#ev + 1] = "The bastion has fallen"
    elseif #s.queue == 0 and #s.enemies == 0 then
        s.running = false
        local interest = math.min(10, math.floor(s.gold * 0.05))
        local bonus = 5 + s.wave
        s.gold = s.gold + interest + bonus
        ev[#ev + 1] = string.format("Wave %d cleared: +%d bonus, +%d interest", s.wave, bonus, interest)
    end
    s.log = table.concat(ev, " · ")
    return s.log
end

-- play the rest of the wave (with a guard)
function B.finishWave(s)
    local n = 0
    while s.running and n < 2000 do B.step(s); n = n + 1 end
    return n
end

function B.won(s) return s.wave >= B.WIN_WAVE and not s.running and s.lives > 0 end
function B.lost(s) return s.lives <= 0 end

return B
