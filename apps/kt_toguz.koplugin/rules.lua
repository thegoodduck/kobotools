-- Toguz Korgool rules. Holes 1–9 belong to player 1 (bottom, left to right), 10–18 to player 2
-- (top, right to left), so sowing always goes 1 → 18 → 1. k = stones in each store, tuz[p] = the hole
-- (on the other side) that is p's tuzdik.
local R = {}
local function owner(i) return i <= 9 and 1 or 2 end
R.owner = owner
local function nxt(i) return i % 18 + 1 end
function R.new()
    local h = {}
    for i = 1, 18 do h[i] = 9 end
    return { h = h, k = { 0, 0 }, tuz = {}, turn = 1, ply = 0 }
end
function R.moves(s)
    local out = {}
    local lo = s.turn == 1 and 1 or 10
    for i = lo, lo + 8 do if s.h[i] > 0 then out[#out + 1] = { i } end end
    return out
end
function R.play(s, m)
    local h = {}
    for i = 1, 18 do h[i] = s.h[i] end
    local k = { s.k[1], s.k[2] }
    local tuz = { s.tuz[1], s.tuz[2] }
    local p = s.turn
    local i = m[1]
    local n = h[i]
    h[i] = 0
    local pos = i
    if n == 1 then
        pos = nxt(i)
        if tuz[1] == pos then k[1] = k[1] + 1 elseif tuz[2] == pos then k[2] = k[2] + 1 else h[pos] = h[pos] + 1 end
    else
        for j = 1, n do
            if j > 1 then pos = nxt(pos) end
            if tuz[1] == pos then k[1] = k[1] + 1 elseif tuz[2] == pos then k[2] = k[2] + 1 else h[pos] = h[pos] + 1 end
        end
    end
    local res = {}
    if owner(pos) ~= p and tuz[1] ~= pos and tuz[2] ~= pos then
        if h[pos] % 2 == 0 then
            k[p] = k[p] + h[pos]; res.took = h[pos]; h[pos] = 0
        elseif h[pos] == 3 and not tuz[p] then
            -- not the last hole of a side, and not the same hole number as the other player's tuzdik
            local num = (pos - 1) % 9 + 1
            local otherNum = tuz[3 - p] and ((tuz[3 - p] - 1) % 9 + 1)
            if num ~= 9 and num ~= otherNum then
                tuz[p] = pos; k[p] = k[p] + 3; h[pos] = 0; res.tuz = true
            end
        end
    end
    return { h = h, k = k, tuz = tuz, turn = 3 - p, ply = s.ply + 1, last = pos, res = res }
end
-- final stores: when the side to move has nothing to sow, the other player keeps what is on their side
function R.final(s)
    local k = { s.k[1], s.k[2] }
    if #R.moves(s) == 0 then
        local o = 3 - s.turn
        local lo = o == 1 and 1 or 10
        for i = lo, lo + 8 do k[o] = k[o] + s.h[i] end
    end
    return k
end
function R.over(s)
    if s.k[1] > 81 then return 1 end
    if s.k[2] > 81 then return 2 end
    if #R.moves(s) == 0 then
        local k = R.final(s)
        if k[1] == k[2] then return 0 end
        return k[1] > k[2] and 1 or 2
    end
    if s.ply >= 400 then return s.k[1] > s.k[2] and 1 or (s.k[2] > s.k[1] and 2 or 0) end
end
function R.eval(s)
    local v = (s.k[1] - s.k[2]) * 10
    if s.tuz[1] then v = v + 40 end
    if s.tuz[2] then v = v - 40 end
    return v
end
return R
