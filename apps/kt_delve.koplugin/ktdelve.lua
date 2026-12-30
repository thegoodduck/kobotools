-- Delve: a card-battle dungeon run (rules only, no KOReader code; tested by test.lua under LuaJIT).
-- 12 floors; on each you pick one of two rooms (Fight, Elite, Camp, Shrine); floor 12 is the boss.
-- Fights: each turn you get 3 energy and draw 5 cards; enemies show what they will do next.
local D = {}
D.FLOORS = 12

-- cards: cost, kind ("attack" needs a target unless all), and an effect run by play()
D.CARDS = {
    slash = { name = "Slash", cost = 1, kind = "attack", text = "Deal 6 damage", dmg = 6 },
    parry = { name = "Parry", cost = 1, kind = "skill", text = "Gain 5 block", block = 5 },
    lunge = { name = "Lunge", cost = 2, kind = "attack", text = "Deal 13 damage", dmg = 13 },
    bulwark = { name = "Bulwark", cost = 2, kind = "skill", text = "Gain 12 block", block = 12 },
    jab = { name = "Quick Jab", cost = 0, kind = "attack", text = "Deal 3 damage, draw 1", dmg = 3, draw = 1 },
    rally = { name = "Rally", cost = 1, kind = "power", text = "+2 strength for this fight", str = 2 },
    dart = { name = "Venom Dart", cost = 1, kind = "attack", text = "Apply 5 poison", poison = 5 },
    mend = { name = "Mend", cost = 1, kind = "skill", text = "Heal 5. Burns up (once per fight)", heal = 5, exhaust = true },
    cleave = { name = "Cleave", cost = 1, kind = "attack", all = true, text = "Deal 5 damage to every enemy", dmg = 5 },
    hex = { name = "Hex", cost = 1, kind = "skill", text = "Target takes 50% more damage for 2 turns", weak = 2 },
    insight = { name = "Insight", cost = 1, kind = "skill", text = "Draw 2 cards", draw = 2 },
    ember = { name = "Ember", cost = 0, kind = "attack", text = "Deal 5 damage. Burns up", dmg = 5, exhaust = true },
    shieldbash = { name = "Shield Bash", cost = 1, kind = "attack", text = "Deal damage equal to your block", bash = true },
    flurry = { name = "Flurry", cost = 1, kind = "attack", text = "Deal 3 damage 3 times", dmg = 3, hits = 3 },
    brace = { name = "Brace", cost = 1, kind = "skill", text = "Gain 8 block and 1 energy next turn", block = 8, nextEnergy = 1 },
    plague = { name = "Plague", cost = 2, kind = "attack", all = true, text = "Apply 4 poison to every enemy", poison = 4 },
    focus = { name = "Focus", cost = 0, kind = "skill", text = "Gain 1 energy. Burns up", energy = 1, exhaust = true },
}
D.STARTER = { "slash", "slash", "slash", "slash", "parry", "parry", "parry", "parry", "jab", "mend" }
D.REWARDS = { "lunge", "bulwark", "jab", "rally", "dart", "cleave", "hex", "insight", "ember", "shieldbash", "flurry", "brace", "plague", "focus", "mend" }

-- enemies: hp range and a cycle of intents
D.ENEMIES = {
    slime = { name = "Bog Slime", hp = { 18, 22 }, moves = { { a = 6 }, { a = 4, poison = 2 }, { a = 8 } } },
    bandit = { name = "Cutpurse", hp = { 20, 25 }, moves = { { a = 7 }, { b = 6, a = 3 }, { a = 10 } } },
    wraith = { name = "Wraith", hp = { 16, 19 }, moves = { { a = 5, weakP = 1 }, { a = 9 }, { a = 5, weakP = 1 } } },
    rat = { name = "Cave Rat", hp = { 9, 12 }, moves = { { a = 4 }, { a = 5 } } },
    golem = { name = "Stone Golem", hp = { 48, 54 }, elite = true, moves = { { b = 12 }, { a = 16 }, { a = 8, str = 2 } } },
    witch = { name = "Mire Witch", hp = { 40, 44 }, elite = true, moves = { { poison = 5 }, { a = 11 }, { a = 6, weakP = 2 } } },
    hydra = { name = "Ash Hydra", hp = { 105, 105 }, boss = true, moves = { { a = 9, poison = 2 }, { b = 12, str = 2 }, { a = 5, hits = 3 }, { a = 17 } } },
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
    return math.floor(s.seed / 65536) % n + 1
end
D.rnd = rnd
D.mixSeed = mixSeed
local function shuffle(s, t) for i = #t, 2, -1 do local j = rnd(s, i); t[i], t[j] = t[j], t[i] end return t end

function D.new(seed)
    local s = { seed = mixSeed(seed or 1), hp = 60, maxhp = 60, gold = 0, floor = 0, deck = {}, state = "map", log = "", won = false }
    for i, c in ipairs(D.STARTER) do s.deck[i] = c end
    D.makeChoices(s)
    return s
end

-- two rooms for the next floor
function D.makeChoices(s)
    local f = s.floor + 1
    if f >= D.FLOORS then s.choices = { "boss" } return end
    local pool = { "fight", "fight", "fight", "camp", "shrine" }
    if f >= 3 then pool[#pool + 1] = "elite"; pool[#pool + 1] = "elite" end
    local a = pool[rnd(s, #pool)]
    local b
    repeat b = pool[rnd(s, #pool)] until b ~= a
    if f == 1 then a, b = "fight", "fight" end
    s.choices = { a, b }
end

D.ROOM = { fight = "Fight", elite = "Elite fight", camp = "Camp (rest)", shrine = "Shrine", boss = "The Ash Hydra" }

function D.enter(s, i)
    local room = s.choices[i]
    if not room or s.state ~= "map" then return false end
    s.floor = s.floor + 1
    s.room = room
    if room == "camp" then s.state = "camp"
    elseif room == "shrine" then s.state = "shrine"
    else D.startFight(s, room) end
    return true
end

function D.startFight(s, room)
    local f = s.floor
    local kinds
    if room == "boss" then kinds = { "hydra" }
    elseif room == "elite" then kinds = { rnd(s, 2) == 1 and "golem" or "witch" }
    else
        local opts = { { "slime" }, { "bandit" }, { "wraith" }, { "rat", "rat" }, { "slime", "rat" } }
        if f >= 6 then opts[#opts + 1] = { "bandit", "rat" }; opts[#opts + 1] = { "wraith", "slime" } end
        kinds = opts[rnd(s, #opts)]
    end
    local scale = 1 + 0.06 * (f - 1)
    s.enemies = {}
    for _, k in ipairs(kinds) do
        local e = D.ENEMIES[k]
        local hp = math.floor((e.hp[1] + rnd(s, e.hp[2] - e.hp[1] + 1) - 1) * (e.boss and 1 or scale) + 0.5)
        s.enemies[#s.enemies + 1] = { kind = k, hp = hp, max = hp, block = 0, poison = 0, weak = 0, str = 0, move = rnd(s, #e.moves) }
    end
    s.draw = {}
    for i, c in ipairs(s.deck) do s.draw[i] = c end
    shuffle(s, s.draw)
    s.discard, s.hand, s.exhausted = {}, {}, {}
    s.block, s.str, s.poison, s.weakP, s.energyNext = 0, 0, 0, 0, 0
    s.state = "fight"
    s.target = 1
    s.turn = 0
    D.startTurn(s)
end

local function drawCards(s, n)
    for _ = 1, n do
        if #s.draw == 0 then
            if #s.discard == 0 then return end
            s.draw = shuffle(s, s.discard)
            s.discard = {}
        end
        if #s.hand >= 10 then return end
        s.hand[#s.hand + 1] = table.remove(s.draw)
    end
end
D.drawCards = drawCards

function D.startTurn(s)
    s.turn = s.turn + 1
    s.energy = 3 + (s.energyNext or 0)
    s.energyNext = 0
    s.block = 0
    -- poison on the player ticks at the start of their turn
    if s.poison > 0 then s.hp = s.hp - s.poison; s.poison = s.poison - 1 end
    drawCards(s, 5)
end

function D.alive(s)
    local n = {}
    for i, e in ipairs(s.enemies or {}) do if e.hp > 0 then n[#n + 1] = i end end
    return n
end

local function damageEnemy(s, e, amount)
    local dmg = amount + s.str
    if e.weak > 0 then dmg = math.floor(dmg * 1.5) end
    if s.weakP > 0 then dmg = math.floor(dmg * 0.75) end
    local through = math.max(0, dmg - e.block)
    e.block = math.max(0, e.block - dmg)
    e.hp = e.hp - through
    return through
end

-- intent of an enemy as text and its move
function D.intent(e)
    local m = D.ENEMIES[e.kind].moves[e.move]
    local parts = {}
    if m.a then parts[#parts + 1] = "Attack " .. (m.a + e.str) .. (m.hits and (" ×" .. m.hits) or "") end
    if m.b then parts[#parts + 1] = "Block " .. m.b end
    if m.poison then parts[#parts + 1] = "Poison " .. m.poison end
    if m.weakP then parts[#parts + 1] = "Weaken" end
    if m.str then parts[#parts + 1] = "Grow +" .. m.str end
    return table.concat(parts, ", "), m
end

function D.canPlay(s, hi)
    local id = s.hand[hi]
    local c = id and D.CARDS[id]
    return c and s.state == "fight" and s.energy >= c.cost
end

-- play hand card hi at target enemy ti (or the current target)
function D.play(s, hi, ti)
    if not D.canPlay(s, hi) then return false, "Not enough energy" end
    local id = s.hand[hi]
    local c = D.CARDS[id]
    local alive = D.alive(s)
    if #alive == 0 then return false end
    ti = ti or s.target
    if not s.enemies[ti] or s.enemies[ti].hp <= 0 then ti = alive[1] end
    s.target = ti
    s.energy = s.energy - c.cost
    table.remove(s.hand, hi)
    local targets = {}
    if c.all then for _, i in ipairs(alive) do targets[#targets + 1] = s.enemies[i] end else targets = { s.enemies[ti] } end
    local dealt = 0
    if c.dmg then for _, e in ipairs(targets) do for _ = 1, c.hits or 1 do dealt = dealt + damageEnemy(s, e, c.dmg) end end end
    if c.bash then dealt = dealt + damageEnemy(s, targets[1], s.block - s.str) end
    if c.poison then for _, e in ipairs(targets) do e.poison = e.poison + c.poison end end
    if c.weak then for _, e in ipairs(targets) do e.weak = e.weak + c.weak end end
    if c.block then s.block = s.block + c.block end
    if c.str then s.str = s.str + c.str end
    if c.heal then s.hp = math.min(s.maxhp, s.hp + c.heal) end
    if c.energy then s.energy = s.energy + c.energy end
    if c.nextEnergy then s.energyNext = s.energyNext + c.nextEnergy end
    if c.draw then drawCards(s, c.draw) end
    if c.exhaust then s.exhausted[#s.exhausted + 1] = id else s.discard[#s.discard + 1] = id end
    s.log = c.name .. (dealt > 0 and (": " .. dealt .. " damage") or "")
    D.checkFight(s)
    return true
end

function D.checkFight(s)
    if s.state ~= "fight" then return end
    if s.hp <= 0 then s.hp = 0; s.state = "dead"; s.log = "You fell on floor " .. s.floor return end
    if #D.alive(s) == 0 then
        local gold = s.room == "boss" and 100 or s.room == "elite" and 30 or 12
        s.gold = s.gold + gold
        if s.room == "boss" then s.state = "victory"; s.won = true; s.log = "The Ash Hydra is slain!" return end
        s.state = "reward"
        local offer, seen = {}, {}
        while #offer < 3 do
            local c = D.REWARDS[rnd(s, #D.REWARDS)]
            if not seen[c] then seen[c] = true; offer[#offer + 1] = c end
        end
        s.offer = offer
        s.log = "Victory: +" .. gold .. " gold. Take a card?"
    end
end

-- enemies act, then a new player turn
function D.endTurn(s)
    if s.state ~= "fight" then return end
    for _, i in ipairs(D.alive(s)) do
        local e = s.enemies[i]
        e.block = 0
        if e.poison > 0 then e.hp = e.hp - e.poison; e.poison = e.poison - 1 end
        if e.hp > 0 then
            local _, m = D.intent(e)
            if m.b then e.block = m.b end
            if m.a then
                for _ = 1, m.hits or 1 do
                    local dmg = m.a + e.str
                    if s.weakP > 0 then dmg = dmg end
                    local through = math.max(0, dmg - s.block)
                    s.block = math.max(0, s.block - dmg)
                    s.hp = s.hp - through
                end
            end
            if m.poison then s.poison = s.poison + m.poison end
            if m.weakP then s.weakP = s.weakP + m.weakP + 1 end
            if m.str then e.str = e.str + m.str end
            e.move = e.move % #D.ENEMIES[e.kind].moves + 1
        end
        if e.weak > 0 then e.weak = e.weak - 1 end
    end
    if s.weakP > 0 then s.weakP = s.weakP - 1 end
    for _, id in ipairs(s.hand) do s.discard[#s.discard + 1] = id end
    s.hand = {}
    D.checkFight(s)
    if #D.alive(s) == 0 then return end
    if s.state == "fight" then D.startTurn(s); D.checkFight(s) end
end

function D.takeReward(s, i)
    if s.state ~= "reward" then return false end
    if i and s.offer[i] then s.deck[#s.deck + 1] = s.offer[i] end
    s.offer = nil
    D.toMap(s)
    return true
end

function D.toMap(s)
    s.enemies, s.hand, s.draw, s.discard = nil, nil, nil, nil
    s.state = "map"
    D.makeChoices(s)
end

-- camp: rest (heal 30% of max) or train (+6 max hp)
function D.camp(s, choice)
    if s.state ~= "camp" then return false end
    if choice == "rest" then
        local h = math.floor(s.maxhp * 0.3)
        s.hp = math.min(s.maxhp, s.hp + h)
        s.log = "You rest: +" .. h .. " HP"
    else
        s.maxhp = s.maxhp + 6; s.hp = s.hp + 6
        s.log = "You train: +6 max HP"
    end
    D.toMap(s)
    return true
end

-- shrine: buy one of 3 cards for 30 gold (shown like a fight reward)
D.CARD_PRICE = 30
function D.shrineShop(s)
    if s.state ~= "shrine" or s.gold < D.CARD_PRICE then return false end
    s.gold = s.gold - D.CARD_PRICE
    local offer, seen = {}, {}
    while #offer < 3 do
        local c = D.REWARDS[rnd(s, #D.REWARDS)]
        if not seen[c] then seen[c] = true; offer[#offer + 1] = c end
    end
    s.offer = offer
    s.state = "reward"
    s.log = "Choose a card (30 gold paid)"
    return true
end

-- shrine: remove one card from the deck (thins it), or take 25 gold
function D.shrine(s, di)
    if s.state ~= "shrine" then return false end
    if di and s.deck[di] and #s.deck > 5 then
        local id = table.remove(s.deck, di)
        s.log = "The shrine takes your " .. D.CARDS[id].name
    else
        s.gold = s.gold + 25
        s.log = "You find 25 gold at the shrine"
    end
    D.toMap(s)
    return true
end

return D
