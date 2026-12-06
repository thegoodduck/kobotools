-- Four Stones: 5×5 board, four stones each. Drop all four, then slide one stone a step (any of 8 ways) per turn.
-- Four in a straight line (across, down or diagonal) or four on the corners of a 2×2 square wins.
-- Squares are 0..24 (row * 5 + col); a side is a 25-bit mask.
local bit = require("bit")
local band, bor, bxor, lshift = bit.band, bit.bor, bit.bxor, bit.lshift
local E = {}
E.WINS = {}
local function sq(x, y) return y * 5 + x end
local function add(cells) local m = 0 for _, c in ipairs(cells) do m = bor(m, lshift(1, c)) end E.WINS[#E.WINS + 1] = m end
for y = 0, 4 do for x = 0, 1 do add({ sq(x, y), sq(x + 1, y), sq(x + 2, y), sq(x + 3, y) }) end end
for x = 0, 4 do for y = 0, 1 do add({ sq(x, y), sq(x, y + 1), sq(x, y + 2), sq(x, y + 3) }) end end
for y = 0, 1 do for x = 0, 1 do add({ sq(x, y), sq(x + 1, y + 1), sq(x + 2, y + 2), sq(x + 3, y + 3) }) end end
for y = 0, 1 do for x = 3, 4 do add({ sq(x, y), sq(x - 1, y + 1), sq(x - 2, y + 2), sq(x - 3, y + 3) }) end end
for y = 0, 3 do for x = 0, 3 do add({ sq(x, y), sq(x + 1, y), sq(x, y + 1), sq(x + 1, y + 1) }) end end
-- per square, the win patterns through it
E.THROUGH = {}
for c = 0, 24 do
    E.THROUGH[c] = {}
    for k, m in ipairs(E.WINS) do if band(m, lshift(1, c)) ~= 0 then table.insert(E.THROUGH[c], k) end end
end
E.NEAR = {}
for c = 0, 24 do
    E.NEAR[c] = {}
    local x, y = c % 5, math.floor(c / 5)
    for dy = -1, 1 do for dx = -1, 1 do
        if dx ~= 0 or dy ~= 0 then
            local nx, ny = x + dx, y + dy
            if nx >= 0 and ny >= 0 and nx < 5 and ny < 5 then table.insert(E.NEAR[c], sq(nx, ny)) end
        end
    end end
end
local function count(m) local n = 0 while m ~= 0 do m = band(m, m - 1); n = n + 1 end return n end
E.count = count
function E.won(m)
    for _, w in ipairs(E.WINS) do if band(m, w) == w then return w end end
    return nil
end
-- moves for the side with stones `me` (opponent `op`): { from or -1, to }
function E.moves(me, op)
    local occ = bor(me, op)
    local out = {}
    if count(me) < 4 then
        for c = 0, 24 do if band(occ, lshift(1, c)) == 0 then out[#out + 1] = { -1, c } end end
    else
        for c = 0, 24 do
            if band(me, lshift(1, c)) ~= 0 then
                for _, n in ipairs(E.NEAR[c]) do
                    if band(occ, lshift(1, n)) == 0 then out[#out + 1] = { c, n } end
                end
            end
        end
    end
    return out
end
function E.apply(me, mv)
    if mv[1] >= 0 then me = bxor(me, lshift(1, mv[1])) end
    return bor(me, lshift(1, mv[2]))
end
-- static score for `me`: open patterns weighted by how many stones they hold
local W = { [0] = 0, 1, 4, 24, 0 }
local CENTRE = {}
for c = 0, 24 do local x, y = c % 5, math.floor(c / 5); CENTRE[c] = 4 - math.max(math.abs(x - 2), math.abs(y - 2)) * 1.5 end
local function eval(me, op)
    local s = 0
    for _, w in ipairs(E.WINS) do
        local a, b = band(me, w), band(op, w)
        if b == 0 and a ~= 0 then s = s + W[count(a)] elseif a == 0 and b ~= 0 then s = s - W[count(b)] end
    end
    for c = 0, 24 do
        local bt = lshift(1, c)
        if band(me, bt) ~= 0 then s = s + CENTRE[c] elseif band(op, bt) ~= 0 then s = s - CENTRE[c] end
    end
    return s
end
E.eval = eval
local WIN = 100000
-- negamax with alpha-beta; returns score, best move
local function search(me, op, depth, alpha, beta, ply, TT)
    if E.won(op) then return -WIN + ply end
    if depth == 0 then return eval(me, op) end
    local key = me * 33554432 + op
    local hit = TT[key]
    local best
    if hit and hit[1] >= depth then
        if hit[3] == 0 then return hit[2], hit[4] end
        if hit[3] == 1 and hit[2] >= beta then return hit[2], hit[4] end
        if hit[3] == -1 and hit[2] <= alpha then return hit[2], hit[4] end
    end
    local ms = E.moves(me, op)
    if #ms == 0 then return 0 end
    -- order: the remembered best first, then winning moves, then by a quick score
    local sc = {}
    for i, mv in ipairs(ms) do
        local nm = E.apply(me, mv)
        local v = E.won(nm) and 1e9 or eval(nm, op)
        if hit and hit[4] and hit[4][1] == mv[1] and hit[4][2] == mv[2] then v = 2e9 end
        sc[i] = { mv, v, nm }
    end
    table.sort(sc, function(a, b) return a[2] > b[2] end)
    local a0 = alpha
    local bestV = -math.huge
    for _, e in ipairs(sc) do
        local v = -search(op, e[3], depth - 1, -beta, -alpha, ply + 1, TT)
        if v > bestV then bestV, best = v, e[1] end
        if v > alpha then alpha = v end
        if alpha >= beta then break end
    end
    TT[key] = { depth, bestV, bestV <= a0 and -1 or (bestV >= beta and 1 or 0), best }
    return bestV, best
end
-- level 1..3; random among moves within a small margin on the easy level
function E.choose(me, op, level)
    local depth = ({ 2, 4, 6 })[level] or 4
    local TT = {}
    local best, bv
    for d = 1, depth do
        bv, best = search(me, op, d, -math.huge, math.huge, 0, TT)
        if bv >= WIN - 50 then break end
    end
    if level == 1 and math.random() < 0.35 then
        local ms = E.moves(me, op)
        -- a random move that doesn't hand over an immediate win, unless we can win now
        for _, mv in ipairs(ms) do if E.won(E.apply(me, mv)) then return mv end end
        for _ = 1, 10 do
            local mv = ms[math.random(#ms)]
            local nm = E.apply(me, mv)
            local safe = true
            for _, om in ipairs(E.moves(op, nm)) do if E.won(E.apply(op, om)) then safe = false break end end
            if safe then return mv end
        end
    end
    return best
end
return E
