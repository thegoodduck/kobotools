-- Hamlet rules: place 36 buildings on a 6 x 6 village so their neighbours score points.
-- One tile is chosen from two offered each turn. No KOReader code here (test.lua runs it).
local H = {}

H.N = 6
H.TURNS = H.N * H.N
H.KINDS = { "house", "park", "shop", "mill", "well", "tower" }
H.INFO = {
    house = { name = "House", letter = "H", text = "+1 for each park or well next to it, −2 for each mill next to it, +1 if a shop is within 2 squares." },
    park  = { name = "Park",  letter = "P", text = "1 point; 2 points each when 3 or more parks touch in one group." },
    shop  = { name = "Shop",  letter = "S", text = "+1 for each house next to it (up to 4); 0 if another shop is next to it." },
    mill  = { name = "Mill",  letter = "M", text = "+2 on the village edge, +1 for each mill next to it." },
    well  = { name = "Well",  letter = "W", text = "+2 if no other well is within 2 squares, else 0." },
    tower = { name = "Tower", letter = "T", text = "+1 for each different kind of building in its row and column (itself included)." },
}
-- how often each kind comes up (out of 20)
local WEIGHTS = { house = 7, park = 4, shop = 3, mill = 3, well = 2, tower = 1 }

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
H.rnd = rnd
H.mixSeed = mixSeed

local function draw(s)
    local r = rnd(s, 20)
    for _, k in ipairs(H.KINDS) do
        r = r - WEIGHTS[k]
        if r <= 0 then return k end
    end
    return "house"
end

function H.new(seed)
    local s = { seed = mixSeed(seed or 1), grid = {}, turn = 1, state = "play", offer = {} }
    s.start_seed = s.seed
    for i = 1, H.TURNS do s.grid[i] = false end
    s.offer = { draw(s), draw(s) }
    return s
end

-- the day's village: everyone gets the same tiles on the same date
function H.daily(ymd)
    local n = 0
    for c in tostring(ymd):gmatch("%d") do n = n * 10 + tonumber(c) end
    local s = H.new(n * 7919 + 17)
    s.daily = tostring(ymd)
    return s
end

local function at(s, x, y)
    if x < 1 or y < 1 or x > H.N or y > H.N then return nil end
    return s.grid[(y - 1) * H.N + x] or nil
end
H.at = at

local function near4(s, x, y)
    return { at(s, x + 1, y), at(s, x - 1, y), at(s, x, y + 1), at(s, x, y - 1) }
end

local function within(s, x, y, d, kind)
    for yy = y - d, y + d do for xx = x - d, x + d do
        if (xx ~= x or yy ~= y) and math.abs(xx - x) + math.abs(yy - y) <= d and at(s, xx, yy) == kind then return true end
    end end
    return false
end

-- park groups: { [index] = size of its group }
local function parkGroups(s)
    local size, seen = {}, {}
    for i = 1, H.TURNS do
        if s.grid[i] == "park" and not seen[i] then
            local stack, members = { i }, {}
            seen[i] = true
            while #stack > 0 do
                local j = table.remove(stack)
                members[#members + 1] = j
                local x, y = (j - 1) % H.N + 1, math.floor((j - 1) / H.N) + 1
                for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                    local nx, ny = x + d[1], y + d[2]
                    if at(s, nx, ny) == "park" then
                        local k = (ny - 1) * H.N + nx
                        if not seen[k] then seen[k] = true; stack[#stack + 1] = k end
                    end
                end
            end
            for _, j in ipairs(members) do size[j] = #members end
        end
    end
    return size
end

-- points of the building at (x, y), with a short reason
function H.points(s, x, y, groups)
    local k = at(s, x, y)
    if not k then return 0, "" end
    local nb = near4(s, x, y)
    local function count(kind) local n = 0 for _, v in pairs(nb) do if v == kind then n = n + 1 end end return n end
    if k == "house" then
        local p = count("park") + count("well") - 2 * count("mill") + (within(s, x, y, 2, "shop") and 1 or 0)
        return p, string.format("%d park/well, %d mill, %s", count("park") + count("well"), count("mill"),
            within(s, x, y, 2, "shop") and "shop near" or "no shop near")
    elseif k == "park" then
        local g = (groups or parkGroups(s))[(y - 1) * H.N + x] or 1
        return g >= 3 and 2 or 1, "group of " .. g
    elseif k == "shop" then
        if count("shop") > 0 then return 0, "next to another shop" end
        return math.min(4, count("house")), count("house") .. " houses next to it"
    elseif k == "mill" then
        local edge = (x == 1 or y == 1 or x == H.N or y == H.N)
        return (edge and 2 or 0) + count("mill"), (edge and "on the edge" or "inside") .. ", " .. count("mill") .. " mills next to it"
    elseif k == "well" then
        return within(s, x, y, 2, "well") and 0 or 2, within(s, x, y, 2, "well") and "another well near" or "no well near"
    elseif k == "tower" then
        local kinds, n = {}, 0
        for i = 1, H.N do
            for _, v in ipairs({ at(s, i, y), at(s, x, i) }) do if v and not kinds[v] then kinds[v] = true; n = n + 1 end end
        end
        return n, n .. " kinds in its row and column"
    end
    return 0, ""
end

-- points by kind of building: { {kind=, n=, points=} } in H.KINDS order, kinds placed only
function H.breakdown(s)
    local groups = parkGroups(s)
    local by = {}
    for y = 1, H.N do for x = 1, H.N do
        local k = at(s, x, y)
        if k then
            by[k] = by[k] or { kind = k, n = 0, points = 0 }
            by[k].n = by[k].n + 1
            by[k].points = by[k].points + (H.points(s, x, y, groups))
        end
    end end
    local out = {}
    for _, k in ipairs(H.KINDS) do if by[k] then out[#out + 1] = by[k] end end
    return out
end

function H.score(s)
    local groups = parkGroups(s)
    local t = 0
    for y = 1, H.N do for x = 1, H.N do t = t + (H.points(s, x, y, groups)) end end
    return t
end

-- place offered tile k (1 or 2) at (x, y)
function H.place(s, k, x, y)
    if s.state ~= "play" or (k ~= 1 and k ~= 2) then return false end
    local i = (y - 1) * H.N + x
    if x < 1 or y < 1 or x > H.N or y > H.N or s.grid[i] then return false end
    s.grid[i] = s.offer[k]
    s.last = i
    s.turn = s.turn + 1
    if s.turn > H.TURNS then s.state = "done"; s.offer = {}
    else
        s.offer[k] = s.offer[3 - k] -- the one you didn't take stays; a new tile joins it
        s.offer[3 - k] = nil
        s.offer = { s.offer[k], draw(s) }
    end
    return true
end

-- how much the total would change if offered tile k went to (x, y)
function H.gain(s, k, x, y)
    local i = (y - 1) * H.N + x
    if s.grid[i] then return nil end
    local before = H.score(s)
    s.grid[i] = s.offer[k]
    local after = H.score(s)
    s.grid[i] = false
    return after - before
end

return H
