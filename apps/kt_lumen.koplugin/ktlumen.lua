-- Lumen rules: a duel of lamps on a 7x7 board. Pure Lua, no KOReader; used by app.lua and test.lua.
--
-- Squares hold nothing (0), a lamp of player 1 or 2, or a rock (3). A lamp shines along its row and
-- its column, over empty squares, until something stops the light (a lamp, a rock or the edge).
-- An empty square belongs to whoever shines more lamps on it (a tie: nobody's).
-- A turn: put one lamp from your hand on an empty square that your rival doesn't own. A rival lamp
-- caught in a straight line between the new lamp and another of yours (only empty squares between)
-- turns into yours. When the player to move can't place, the other goes on; when neither can, the
-- game ends. Score: your lamps plus the empty squares you own.
local M = {}

M.N = 7
M.SIZE = M.N * M.N
M.LAMPS = 10          -- the first player's lamps; the second has one more
M.TOTAL = 2 * M.LAMPS + 1
M.ROCK = 3
local N, SIZE = M.N, M.SIZE

-- ---------------------------------------------------------------- seeded RNG (exact in doubles)
-- Park-Miller "minimal standard" with multiplier 48271: state * 48271 < 2^47, so no rounding.
local MOD = 2147483647
function M.rng(seed)
    local s = math.floor(tonumber(seed) or 1) % MOD
    if s <= 0 then s = s + MOD - 1 end
    local r = {}
    function r.next() s = (s * 48271) % MOD return s end
    function r.int(n) return math.floor(r.next() / MOD * n) end -- 0..n-1
    function r.state() return s end
    return r
end

-- ---------------------------------------------------------------- geometry
function M.idx(x, y) return (y - 1) * N + x end
function M.xy(i) return (i - 1) % N + 1, math.floor((i - 1) / N) + 1 end
local DX = { 0, 1, 0, -1 }
local DY = { -1, 0, 1, 0 }
M.DX, M.DY = DX, DY
-- step from i in direction d, or nil off the board
local STEP = {}
for i = 1, SIZE do
    STEP[i] = {}
    local x, y = M.xy(i)
    for d = 1, 4 do
        local nx, ny = x + DX[d], y + DY[d]
        if nx >= 1 and nx <= N and ny >= 1 and ny <= N then STEP[i][d] = M.idx(nx, ny) end
    end
end
M.STEP = STEP

-- ---------------------------------------------------------------- set-up
-- Rocks come in pairs mirrored through the centre, so neither side gets a better board.
function M.rocks(seed)
    local r = M.rng(seed)
    for _ = 1, 3 do r.next() end -- the first numbers from a small seed are small too: skip them
    local centre = M.idx(4, 4)
    local pairs_ = 1 + r.int(3) -- 1 to 3 pairs: 2, 4 or 6 rocks
    local rocks, taken = {}, {}
    local tries = 0
    while #rocks < 2 * pairs_ and tries < 200 do
        tries = tries + 1
        local i = 1 + r.int(SIZE)
        local j = SIZE + 1 - i
        local x, y = M.xy(i)
        -- not the centre, not touching another rock, not on the very edge rows' corners
        local ok = i ~= centre and not taken[i] and not taken[j]
        if ok then
            for d = 1, 4 do local n = STEP[i][d] if n and (taken[n] or n == j) then ok = false end end
            if (x == 1 or x == N) and (y == 1 or y == N) then ok = false end
        end
        if ok then
            taken[i], taken[j] = true, true
            rocks[#rocks + 1], rocks[#rocks + 2] = i, j
        end
    end
    table.sort(rocks)
    return rocks
end

function M.new(seed, first)
    local b = {}
    for i = 1, SIZE do b[i] = 0 end
    local rocks = M.rocks(seed)
    for _, i in ipairs(rocks) do b[i] = M.ROCK end
    first = first == 2 and 2 or 1
    -- whoever goes second has one lamp more (and so the last word): that evens out the first move
    local hand = { M.LAMPS, M.LAMPS }
    hand[3 - first] = M.LAMPS + 1
    return { b = b, hand = hand, turn = first, over = false, seed = seed, first = first, ply = 0 }
end

-- ---------------------------------------------------------------- light
-- lit[p][i] = how many lamps of p shine on empty square i
function M.light(b)
    local l1, l2 = {}, {}
    for i = 1, SIZE do l1[i], l2[i] = 0, 0 end
    for i = 1, SIZE do
        local v = b[i]
        if v == 1 or v == 2 then
            local l = v == 1 and l1 or l2
            for d = 1, 4 do
                local j = STEP[i][d]
                while j and b[j] == 0 do l[j] = l[j] + 1 j = STEP[j][d] end
            end
        end
    end
    return l1, l2
end

-- owner of each square: 1, 2 or 0 (nobody / rock); and the two scores
function M.owners(b)
    local l1, l2 = M.light(b)
    local own, sc = {}, { 0, 0 }
    for i = 1, SIZE do
        local v = b[i]
        local o = 0
        if v == 1 or v == 2 then o = v
        elseif v == 0 then
            if l1[i] > l2[i] then o = 1 elseif l2[i] > l1[i] then o = 2 end
        end
        own[i] = o
        if o > 0 then sc[o] = sc[o] + 1 end
    end
    return own, sc, l1, l2
end

function M.score(s)
    if not s.own then s.own, s.sc = M.owners(s.b) end
    return s.sc[1], s.sc[2]
end

-- owners and scores of a state, worked out once and kept with it
local function info(s)
    if not s.own then s.own, s.sc = M.owners(s.b) end
    return s.own, s.sc
end
M.info = info

-- squares where p may put a lamp now (a list, and a set)
function M.legal(s, p)
    p = p or s.turn
    local list, set = {}, {}
    if s.over or (s.hand[p] or 0) <= 0 then return list, set end
    local own = info(s)
    local q = 3 - p
    for i = 1, SIZE do
        if s.b[i] == 0 and own[i] ~= q then list[#list + 1] = i set[i] = true end
    end
    return list, set
end

local function canMove(s, p)
    if s.hand[p] <= 0 then return false end
    local own, b, q = s.own, s.b, 3 - p
    for i = 1, SIZE do if b[i] == 0 and own[i] ~= q then return true end end
    return false
end

-- rival lamps a lamp of p at i would turn
function M.flips(b, i, p)
    local q, out = 3 - p, {}
    for d = 1, 4 do
        local j = STEP[i][d]
        while j and b[j] == 0 do j = STEP[j][d] end
        if j and b[j] == q then
            local k = STEP[j][d]
            while k and b[k] == 0 do k = STEP[k][d] end
            if k and b[k] == p then out[#out + 1] = j end
        end
    end
    return out
end

local function copy(s)
    local b = {}
    for i = 1, SIZE do b[i] = s.b[i] end
    return { b = b, hand = { s.hand[1], s.hand[2] }, turn = s.turn, over = s.over, seed = s.seed, first = s.first, ply = s.ply, last = s.last }
end
M.copy = copy

-- put p's lamp at i (already known to be allowed), then settle whose turn it is
local function place(s, i)
    local p = s.turn
    local t = copy(s)
    local fl = M.flips(t.b, i, p)
    t.b[i] = p
    for _, j in ipairs(fl) do t.b[j] = p end
    t.hand[p] = t.hand[p] - 1
    t.ply = t.ply + 1
    t.last = i
    info(t)
    local q = 3 - p
    if canMove(t, q) then t.turn = q
    elseif not canMove(t, p) then t.over = true end -- else the rival can't place: you go again
    return t, fl
end

-- play a lamp for the player to move at i; returns the new state and the flipped lamps, or nil
function M.play(s, i)
    if s.over or type(i) ~= "number" or i < 1 or i > SIZE or i ~= math.floor(i) then return nil end
    local _, set = M.legal(s, s.turn)
    if not set[i] then return nil end
    return place(s, i)
end

-- winner of a finished game: 1, 2 or 0 (a draw)
function M.winner(s)
    local _, sc = info(s)
    if sc[1] > sc[2] then return 1 elseif sc[2] > sc[1] then return 2 end
    return 0
end

-- ---------------------------------------------------------------- the computer
-- Value of a position for player p: score difference, plus the lamps still in hand weighed by how
-- many squares each side can still use (lamps you can't place are worth nothing).
local function value(s, p)
    local own, sc = info(s)
    local q = 3 - p
    local v = (sc[p] - sc[q]) * 10
    if s.over then return v * 100 end
    local room = { 0, 0 }
    for i = 1, SIZE do
        if s.b[i] == 0 then
            if own[i] ~= 2 then room[1] = room[1] + 1 end
            if own[i] ~= 1 then room[2] = room[2] + 1 end
        end
    end
    local function hv(x) return math.min(s.hand[x], room[x]) end
    return v + (hv(p) - hv(q)) * 6 + (room[p] - room[q])
end
M.value = value

-- the moves of the player to move, best first by a one-move look: list, children, values
local function ordered(s)
    local list = M.legal(s)
    local p = s.turn
    local sc, kid = {}, {}
    for _, i in ipairs(list) do
        local t = place(s, i)
        kid[i], sc[i] = t, value(t, p)
    end
    table.sort(list, function(a, b) if sc[a] ~= sc[b] then return sc[a] > sc[b] end return a < b end)
    return list, kid, sc
end

-- negamax with alpha-beta over the best `width` moves at each turn
local function search(s, depth, alpha, beta, width)
    local p = s.turn
    if s.over then return value(s, p) end
    local list, kid, sc = ordered(s)
    if depth <= 1 then return sc[list[1]] end
    local best = -math.huge
    for k = 1, math.min(#list, width) do
        local t = kid[list[k]]
        local v
        if t.over then v = value(t, p)
        elseif t.turn == p then v = search(t, depth - 1, alpha, beta, width)
        else v = -search(t, depth - 1, -beta, -alpha, width) end
        if v > best then best = v end
        if v > alpha then alpha = v end
        if alpha >= beta then break end
    end
    return best
end
M.search = search

M.LEVELS = { "Easy", "Normal", "Hard" }
M.HARD = { 3, 10 } -- how far ahead and how many moves per turn Hard looks at
-- the computer's move for the player to move at level 1..3; rand(n) -> 0..n-1 breaks ties and,
-- at Easy, makes it slip now and then
function M.choose(s, level, rand)
    rand = rand or function() return 0 end
    local list, kid, sc = ordered(s)
    if #list == 0 then return nil end
    local p = s.turn
    if level <= 1 then
        -- one move ahead, but one time in three it takes one of its five best instead
        if #list > 1 and rand(3) == 0 then return list[1 + rand(math.min(5, #list))] end
        local n = 1
        while n < #list and sc[list[n + 1]] == sc[list[1]] do n = n + 1 end
        return list[1 + rand(n)]
    end
    local depth, width = 2, 49
    if level >= 3 then depth, width = M.HARD[1], M.HARD[2] end
    local bestv, ties = -math.huge, {}
    for k = 1, math.min(#list, width + 4) do
        local t = kid[list[k]]
        -- values are whole numbers: a window one below the best so far still finds equal moves
        local alpha = bestv - 1
        local v
        if t.over then v = value(t, p)
        elseif t.turn == p then v = search(t, depth - 1, alpha, math.huge, width)
        else v = -search(t, depth - 1, -math.huge, -alpha, width) end
        if v > bestv then bestv, ties = v, { list[k] }
        elseif v == bestv then ties[#ties + 1] = list[k] end
    end
    return ties[1 + rand(#ties)]
end

-- ---------------------------------------------------------------- saving
-- a saved game back into a state, or nil when anything in it is off
function M.restore(t)
    if type(t) ~= "table" or type(t.b) ~= "table" or type(t.hand) ~= "table" then return nil end
    local function int(v, lo, hi) return type(v) == "number" and v == math.floor(v) and v >= lo and v <= hi end
    local s = { b = {}, hand = {}, over = t.over == true }
    local count = { 0, 0, 0 }
    for i = 1, SIZE do
        if not int(t.b[i], 0, 3) then return nil end
        s.b[i] = t.b[i]
        if t.b[i] > 0 then count[t.b[i]] = count[t.b[i]] + 1 end
    end
    for p = 1, 2 do if not int(t.hand[p], 0, M.LAMPS + 1) then return nil end s.hand[p] = t.hand[p] end
    if count[1] + count[2] + s.hand[1] + s.hand[2] ~= M.TOTAL then return nil end
    if not int(t.turn, 1, 2) or not int(t.first, 1, 2) or not int(t.ply, 0, M.TOTAL) then return nil end
    if count[1] + count[2] ~= t.ply then return nil end
    if type(t.seed) ~= "number" then return nil end
    s.turn, s.first, s.ply, s.seed = t.turn, t.first, t.ply, t.seed
    if int(t.last, 1, SIZE) then s.last = t.last end
    if not s.over and #M.legal(s, s.turn) == 0 then return nil end
    return s
end

function M.save(s)
    local b = {}
    for i = 1, SIZE do b[i] = s.b[i] end
    return { b = b, hand = { s.hand[1], s.hand[2] }, turn = s.turn, over = s.over, seed = s.seed, first = s.first, ply = s.ply, last = s.last }
end

return M
