-- Outpost rules: a turn-based colony on a dusty planet. No KOReader code here, so test.lua can run it.
-- State is a plain table (numbers, strings, tables), saved as is by ktkit's game keeper.
local O = {}

O.SOLS = 40          -- survive this many sols
O.GOAL = 12          -- colonists at the end for a thriving colony
O.LOTS = 16          -- 4 x 4 building lots
O.START = { colonists = 4, o2 = 15, water = 15, food = 18, metal = 16, science = 0, morale = 70 }
O.CAP = 60           -- most of each stock you can keep (o2, water, food, metal)
O.CALM = 70          -- morale drifts back up to this after a sol without shortages (Lounges go higher)

-- kind: what a building does each sol when it has power (and a worker, if it needs one)
-- make = produced, use = consumed, power = + made / - used, workers = colonists needed
O.B = {
    hab   = { name = "Habitat",    cost = 8, power = -1, workers = 0, room = 4, text = "Room for 4 colonists. Uses 1 power." },
    solar = { name = "Solar array", cost = 4, power = 6,  workers = 0, text = "Makes 6 power (3 during a dust storm)." },
    green = { name = "Greenhouse", cost = 6, power = -2, workers = 1, use = { water = 1 }, make = { food = 5 }, text = "1 worker, 2 power, 1 water: 5 food." },
    oxy   = { name = "Oxygenator", cost = 6, power = -3, workers = 1, use = { water = 1 }, make = { o2 = 6 }, text = "1 worker, 3 power, 1 water: 6 oxygen." },
    drill = { name = "Ice drill",  cost = 5, power = -2, workers = 1, make = { water = 6 }, text = "1 worker, 2 power: 6 water." },
    mine  = { name = "Mine",       cost = 3, power = -1, workers = 1, make = { metal = 3 }, text = "1 worker, 1 power: 3 metal." },
    lab   = { name = "Lab",        cost = 8, power = -2, workers = 1, make = { science = 1 }, text = "1 worker, 2 power: 1 science. Research needs science." },
    bar   = { name = "Lounge",     cost = 6, power = -1, workers = 1, morale = 4, text = "1 worker, 1 power: +4 morale each sol." },
}
O.ORDER = { "solar", "hab", "oxy", "drill", "green", "mine", "lab", "bar" }
O.PRIORITY = { "hab", "oxy", "drill", "green", "mine", "bar", "lab" } -- who gets power and workers first

-- Research: each costs science and changes a rule
O.TECH = {
    { id = "panels", name = "Better panels", cost = 6, text = "Solar arrays make 8 power (4 in a storm)." },
    { id = "recycle", name = "Water recycling", cost = 6, text = "Colonists drink half as much water." },
    { id = "hydro", name = "Hydroponics", cost = 8, text = "Greenhouses make 7 food." },
    { id = "shield", name = "Dome shields", cost = 8, text = "Meteors can't damage buildings." },
    { id = "smelter", name = "Smelter", cost = 10, text = "Mines make 5 metal." },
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
local function rnd(s, n) -- deterministic: the seed is in the state, so a saved game goes on the same way
    s.seed = lcg(s.seed % 2147483648)
    return math.floor(s.seed / 65536) % n + 1 -- high bits: the low bits of this generator repeat quickly
end
O.rnd = rnd
O.mixSeed = mixSeed

function O.new(seed)
    local s = { seed = mixSeed(seed or 1), sol = 1, lots = {}, log = {}, techs = {}, storm = 0, state = "play",
                hist = {}, lost = 0, arrived = 0 }
    for k, v in pairs(O.START) do s[k] = v end
    for i = 1, O.LOTS do s.lots[i] = false end
    -- a starter base: a habitat, two solar arrays, an oxygenator and an ice drill
    s.lots[6] = { kind = "hab", on = true }
    s.lots[7] = { kind = "solar", on = true }
    s.lots[10] = { kind = "oxy", on = true }
    s.lots[11] = { kind = "solar", on = true }
    s.lots[15] = { kind = "drill", on = true }
    return s
end

function O.has(s, tech) return s.techs[tech] == true end

function O.room(s)
    local r = 0
    for _, b in ipairs(s.lots) do if b and b.kind == "hab" and not b.broken then r = r + O.B.hab.room end end
    return r
end

local function solarOut(s)
    local full, storm = 6, 3
    if O.has(s, "panels") then full, storm = 8, 4 end
    return s.storm > 0 and storm or full
end

-- What next sol would do, without changing anything: { running = {lot = true}, power = {made, used},
-- delta = {o2 = n, ...}, idle = colonists without work, why = {lot = "no worker" | "no power" | ...} }
function O.plan(s)
    local p = { running = {}, why = {}, delta = { o2 = 0, water = 0, food = 0, metal = 0, science = 0, morale = 0 }, made = 0, used = 0 }
    local workers = s.colonists
    -- power: every working solar array; then consumers in lot order, workers first come first served
    for i, b in ipairs(s.lots) do
        if b and b.kind == "solar" and b.on and not b.broken then p.made = p.made + solarOut(s); p.running[i] = true end
    end
    local power = p.made
    -- life support first: habitats, oxygenators, ice drills, greenhouses; then the rest; lot order within each
    local order = {}
    for _, kind in ipairs(O.PRIORITY) do
        for i, b in ipairs(s.lots) do if b and b.kind == kind then order[#order + 1] = i end end
    end
    local stock = { o2 = s.o2, water = s.water, food = s.food, metal = s.metal }
    for _, i in ipairs(order) do
        local b = s.lots[i]
        local d = O.B[b.kind]
        if b.broken then p.why[i] = "broken"
        elseif not b.on then p.why[i] = "switched off"
        elseif d.workers > workers then p.why[i] = "no free worker"
        elseif -d.power > power then p.why[i] = "not enough power"
        else
            local ok = true
            for r, n in pairs(d.use or {}) do if stock[r] < n then ok = false end end
            if not ok then p.why[i] = "no water" else
                p.running[i] = true
                workers = workers - d.workers
                power = power + d.power
                p.used = p.used - d.power
                for r, n in pairs(d.use or {}) do stock[r] = stock[r] - n; p.delta[r] = p.delta[r] - n end
                for r, n in pairs(d.make or {}) do
                    if b.kind == "green" and O.has(s, "hydro") then n = 7 end
                    if b.kind == "mine" and O.has(s, "smelter") then n = 5 end
                    p.delta[r] = p.delta[r] + n
                end
                if d.morale then p.delta.morale = p.delta.morale + d.morale end
            end
        end
    end
    p.idle = workers
    -- colonists breathe, drink and eat
    local c = s.colonists
    p.delta.o2 = p.delta.o2 - c
    p.delta.water = p.delta.water - (O.has(s, "recycle") and math.ceil(c / 2) or c)
    p.delta.food = p.delta.food - c
    -- crowding
    local room = O.room(s)
    if c > room then p.delta.morale = p.delta.morale - 5 * (c - room) end
    return p
end

local events -- what happened during the current nextSol, for its return value
local function say(s, t)
    table.insert(s.log, 1, "Sol " .. s.sol .. ": " .. t)
    while #s.log > 30 do table.remove(s.log) end
    if events then events[#events + 1] = t end
end
O.say = say

function O.canBuild(s, lot, kind)
    return s.state == "play" and s.lots[lot] == false and O.B[kind] ~= nil and s.metal >= O.B[kind].cost
end

function O.build(s, lot, kind)
    if not O.canBuild(s, lot, kind) then return false end
    s.metal = s.metal - O.B[kind].cost
    s.lots[lot] = { kind = kind, on = true }
    return true
end

function O.toggle(s, lot)
    local b = s.lots[lot]
    if not b or s.state ~= "play" then return false end
    b.on = not b.on
    return true
end

O.REPAIR = 2
function O.repair(s, lot)
    local b = s.lots[lot]
    if not b or not b.broken or s.metal < O.REPAIR or s.state ~= "play" then return false end
    s.metal = s.metal - O.REPAIR
    b.broken = nil
    return true
end

function O.demolish(s, lot) -- half the metal back
    local b = s.lots[lot]
    if not b or s.state ~= "play" then return false end
    s.metal = math.min(O.CAP, s.metal + math.floor(O.B[b.kind].cost / 2))
    s.lots[lot] = false
    return true
end

function O.canResearch(s, k)
    local t = O.TECH[k]
    return t and s.state == "play" and not O.has(s, t.id) and s.science >= t.cost
end

function O.research(s, k)
    if not O.canResearch(s, k) then return false end
    local t = O.TECH[k]
    s.science = s.science - t.cost
    s.techs[t.id] = true
    say(s, "Researched " .. t.name .. ".")
    return true
end

local function clampStocks(s)
    for _, r in ipairs({ "o2", "water", "food", "metal" }) do s[r] = math.max(0, math.min(O.CAP, s[r])) end
    s.morale = math.max(0, math.min(100, s.morale))
end

-- End the sol: run the colony, then the night's event. Returns the list of things that happened.
function O.nextSol(s)
    if s.state ~= "play" then return {} end
    events = {}
    local p = O.plan(s)
    for r, n in pairs(p.delta) do s[r] = s[r] + n end
    if p.idle > 0 and p.idle >= s.colonists then s.morale = s.morale - 2 end
    -- shortages
    if s.o2 < 0 then
        local die = math.min(s.colonists, math.ceil(-s.o2 / 2))
        s.colonists = s.colonists - die; s.lost = s.lost + die
        say(s, die .. " colonist" .. (die > 1 and "s" or "") .. " lost: the air ran out.")
        s.morale = s.morale - 20
    end
    local short = s.o2 < 0
    if s.water < 0 then short = true; s.morale = s.morale - 12; say(s, "No water. Everyone is thirsty (morale −12).") end
    if s.food < 0 then short = true; s.morale = s.morale - 12; say(s, "No food. Everyone is hungry (morale −12).") end
    if not short and s.morale < O.CALM then s.morale = math.min(O.CALM, s.morale + 2) end -- a quiet sol helps
    clampStocks(s)
    if s.morale <= 0 and s.colonists > 0 then
        s.colonists = s.colonists - 1; s.lost = s.lost + 1; s.morale = 25
        say(s, "A colonist gave up and took the shuttle home.")
    end
    if s.storm > 0 then s.storm = s.storm - 1; if s.storm == 0 then say(s, "The dust storm is over.") end end
    -- events
    if s.colonists > 0 then
        local roll = rnd(s, 100)
        if s.sol % 10 == 0 then
            local metal, food = 10, 8
            s.metal = s.metal + metal; s.food = s.food + food
            local room = O.room(s) - s.colonists
            local come = s.morale >= 50 and math.min(3, room) or 0
            if come > 0 then s.colonists = s.colonists + come; s.arrived = s.arrived + come end
            say(s, "Supply ship: +" .. metal .. " metal, +" .. food .. " food" ..
                (come > 0 and (", and " .. come .. " new colonist" .. (come > 1 and "s" or "")) or
                 (s.morale < 50 and " (nobody wants to move here: morale under 50)" or " (no room for newcomers: build a habitat)")) .. ".")
        elseif roll <= 8 and s.storm == 0 and s.sol > 2 then
            s.storm = 3
            say(s, "A dust storm rolls in: solar power is low for 3 sols.")
        elseif roll <= 15 and s.sol > 3 then
            if O.has(s, "shield") then say(s, "A meteor shower: the dome shields held.")
            else
                local built = {}
                for i, b in ipairs(s.lots) do if b and not b.broken then built[#built + 1] = i end end
                if #built > 0 then
                    local i = built[rnd(s, #built)]
                    s.lots[i].broken = true
                    say(s, "A meteor hit the " .. O.B[s.lots[i].kind].name .. ". Repair it for " .. O.REPAIR .. " metal.")
                end
            end
        elseif roll <= 22 then
            local n = 4 + rnd(s, 4)
            s.metal = s.metal + n
            say(s, "Rovers found a meteorite: +" .. n .. " metal.")
        elseif roll <= 27 and s.morale >= 60 and O.room(s) > s.colonists then
            s.colonists = s.colonists + 1; s.arrived = s.arrived + 1
            say(s, "A baby was born in the colony!")
        end
        clampStocks(s)
    end
    s.hist[#s.hist + 1] = s.colonists
    s.sol = s.sol + 1
    if s.colonists <= 0 then s.state = "lost"; say(s, "The outpost is empty.")
    elseif s.sol > O.SOLS then s.state = s.colonists >= O.GOAL and "won" or "ended" end
    local happened = events
    events = nil
    return happened
end

-- A saved colony, checked (the file may be damaged or from another version): a copy with only what the
-- rules can use, or nil when anything the colony runs on is missing or of the wrong kind (the app then
-- lands a fresh colony). The log, the head-count history and the research list keep their good entries.
function O.restore(t)
    if type(t) ~= "table" or t.state ~= "play" then return nil end
    local function int(v, lo, hi)
        return type(v) == "number" and v == v and v >= lo and v <= hi and v == math.floor(v)
    end
    if not (int(t.sol, 1, O.SOLS) and int(t.colonists, 1, 9999) and int(t.storm, 0, 99)
        and int(t.lost, 0, 9999) and int(t.arrived, 0, 9999) and int(t.science, 0, 1e6)
        and int(t.morale, 0, 100) and type(t.seed) == "number" and t.seed == t.seed and t.seed >= 0 and t.seed < 2 ^ 53) then return nil end
    local s = { seed = t.seed, sol = t.sol, state = "play", colonists = t.colonists, storm = t.storm, lost = t.lost,
                arrived = t.arrived, science = t.science, morale = t.morale, counted = t.counted == true or nil }
    for _, r in ipairs({ "o2", "water", "food", "metal" }) do
        if not int(t[r], 0, O.CAP) then return nil end
        s[r] = t[r]
    end
    if type(t.lots) ~= "table" then return nil end
    s.lots = {}
    for i = 1, O.LOTS do
        local b = t.lots[i]
        if b == false then s.lots[i] = false
        elseif type(b) == "table" and type(b.kind) == "string" and O.B[b.kind] and type(b.on) == "boolean"
            and (b.broken == nil or b.broken == true) then
            s.lots[i] = { kind = b.kind, on = b.on, broken = b.broken }
        else return nil end
    end
    for k in pairs(t.lots) do if not (type(k) == "number" and k >= 1 and k <= O.LOTS and k == math.floor(k)) then return nil end end
    s.techs = {}
    if type(t.techs) == "table" then
        for _, tech in ipairs(O.TECH) do if t.techs[tech.id] == true then s.techs[tech.id] = true end end
    end
    s.log = {}
    if type(t.log) == "table" then
        for _, l in ipairs(t.log) do if type(l) == "string" and #s.log < 30 then s.log[#s.log + 1] = l end end
    end
    s.hist = {}
    if type(t.hist) == "table" then
        for _, v in ipairs(t.hist) do if int(v, 0, 9999) then s.hist[#s.hist + 1] = v end end
    end
    return s
end

function O.score(s)
    local b = 0
    for _, l in ipairs(s.lots) do if l then b = b + 1 end end
    local t = 0
    for _ in pairs(s.techs) do t = t + 1 end
    return s.colonists * 10 + b * 2 + t * 5 + math.floor(s.morale / 10) - s.lost * 5
end

return O
