-- Senet rules (a modern reconstruction): pure functions, shared by the app and the test sim
local R = {}
R.NP = 5
R.OFF = 31
R.P = { [1] = 4 / 16, [2] = 6 / 16, [3] = 4 / 16, [4] = 1 / 16, [5] = 1 / 16 }
R.AGAIN = { [1] = true, [4] = true, [5] = true }
R.SAFE = { [26] = true, [28] = true, [29] = true, [30] = true }
-- the four throwing sticks: white faces up count 1-4, no white face counts 5
function R.throw()
    local t, n = {}, 0
    for i = 1, 4 do t[i] = math.random() < 0.5 and 1 or 0; n = n + t[i] end
    return t, n == 0 and 5 or n
end
local function copy(a) local b = {} for i = 1, #a do b[i] = a[i] end return b end
function R.clone(s) return { pos = { copy(s.pos[1]), copy(s.pos[2]) }, turn = s.turn, roll = s.roll, sticks = s.sticks } end
function R.at(s, p, q) for i = 1, R.NP do if s.pos[p][i] == q then return i end end end
-- part of a guarded group: a pawn with a friend right before or after it on the path
function R.guarded(s, p, q)
    if q >= 26 then return R.SAFE[q] or false end
    return (R.at(s, p, q - 1) or R.at(s, p, q + 1)) and true or false
end
-- three or more in a row block the way
local function inBlock(s, p, q)
    if not R.at(s, p, q) then return false end
    local a, b = q, q
    while R.at(s, p, a - 1) do a = a - 1 end
    -- pawns already borne off (31) are not on the path and make no wall
    while b + 1 < R.OFF and R.at(s, p, b + 1) do b = b + 1 end
    return b - a + 1 >= 3
end
R.inBlock = inBlock
-- move = { i, from, to, swap = true when it changes places with an enemy pawn }
function R.moves(s)
    local out = {}
    local p, o, d = s.turn, 3 - s.turn, s.roll
    if not d then return out end
    for i = 1, R.NP do
        local f = s.pos[p][i]
        if f < R.OFF then
            local t
            if f == 26 then t = (d == 5) and R.OFF or 26 + d
            elseif f == 28 then t = (d == 3) and R.OFF or nil
            elseif f == 29 then t = (d == 2) and R.OFF or nil
            elseif f == 30 then t = (d == 1) and R.OFF or nil
            else
                t = f + d
                if f < 26 and t > 26 then t = nil end -- every pawn has to stop on 26
            end
            if t and t < R.OFF then
                if R.at(s, p, t) then t = nil
                elseif R.at(s, o, t) and (R.SAFE[t] or R.guarded(s, o, t)) then t = nil
                end
            end
            if t then
                for q = f + 1, math.min(t, 30) - 1 do if inBlock(s, o, q) then t = nil break end end
            end
            if t then out[#out + 1] = { i, f, t, swap = (t < R.OFF and R.at(s, o, t)) and true or nil } end
        end
    end
    return out
end
-- the House of Water sends a pawn back to the House of Rebirth (15), or the nearest free square before it
local function rebirth(n)
    for q = 15, 1, -1 do if not R.at(n, 1, q) and not R.at(n, 2, q) then return q end end
    return 1
end
-- play a move; the same player throws again after a 1, 4 or 5
function R.play(s, m)
    local n = R.clone(s)
    local p, o = s.turn, 3 - s.turn
    if m.swap then
        local j = R.at(s, o, m[3])
        n.pos[o][j] = m[2]
    end
    n.pos[p][m[1]] = m[3]
    if m[3] == 27 then
        n.pos[p][m[1]] = 0
        n.pos[p][m[1]] = rebirth(n)
        n.water = true
    end
    if not R.AGAIN[s.roll] then n.turn = o end
    n.sticks, n.roll = R.throw()
    return n
end
function R.pass(s)
    local n = R.clone(s)
    n.turn = 3 - s.turn
    n.sticks, n.roll = R.throw()
    return n
end
function R.over(s)
    for p = 1, 2 do
        local done = true
        for i = 1, R.NP do if s.pos[p][i] < R.OFF then done = false end end
        if done then return p end
    end
end
function R.new()
    local s = { pos = { {}, {} }, turn = 1 }
    for i = 1, R.NP do s.pos[1][i] = 2 * i - 1; s.pos[2][i] = 2 * i end
    s.sticks, s.roll = R.throw()
    return s
end

-- --------------------------------------------------------------- computer player
-- how good the position is for p: progress, minus the risk of being hit
local function risk(s, p, q)
    if q >= 26 or R.guarded(s, p, q) then return 0 end
    local o = 3 - p
    local r = 0
    for d = 1, 5 do
        local f = q - d
        if f >= 1 and R.at(s, o, f) then
            local blocked = false
            for k = f + 1, q - 1 do if inBlock(s, p, k) then blocked = true break end end
            if not blocked then r = r + R.P[d] end
        end
    end
    return math.min(r, 1)
end
function R.eval(s, p)
    local v = 0
    for side = 1, 2 do
        local sg = side == p and 1 or -1
        for i = 1, R.NP do
            local q = s.pos[side][i]
            local w
            if q == R.OFF then w = 40
            else
                w = q
                if q >= 26 then w = w + 3 end
                w = w - risk(s, side, q) * (q * 0.6 + 3)
                if R.guarded(s, side, q) and q < 26 then w = w + 1 end
                if inBlock(s, side, q) then w = w + 1 end
            end
            v = v + sg * w
        end
    end
    return v
end
local function greedy(s, noise)
    local p = s.turn
    local best, bv
    for _, m in ipairs(R.moves(s)) do
        local n = R.play(s, m)
        local v = R.eval(n, p)
        if R.AGAIN[s.roll] then v = v + 1.5 end
        if noise then v = v + math.random() * noise end
        if not bv or v > bv then best, bv = m, v end
    end
    return best, bv
end
-- level 3: for each move, average over the opponent's five throws (they answer greedily)
function R.ai(s, level)
    if level <= 2 then return (greedy(s, level == 1 and 12 or 0.1)) end
    local p = s.turn
    local best, bv
    for _, m in ipairs(R.moves(s)) do
        local n = R.play(s, m)
        local v
        if n.turn == p or R.over(n) then
            v = R.eval(n, p) + 1.5
        else
            v = 0
            for d = 1, 5 do
                local x = R.clone(n)
                x.roll = d
                local om = greedy(x)
                local y = om and R.play(x, om) or x
                v = v + R.P[d] * R.eval(y, p)
            end
        end
        v = v + math.random() * 0.05
        if not bv or v > bv then best, bv = m, v end
    end
    return best
end
return R
