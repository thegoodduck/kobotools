-- Yavalath rules on a hex board of side 5 (61 cells, axial coordinates q, r with |q|,|r|,|q+r| <= 4).
-- Four (or more) in a row of your colour wins; three in a row without four loses.
local Y = {}
local R = 4
local cells, index = {}, {}
for r = -R, R do
    for q = math.max(-R, -R - r), math.min(R, R - r) do
        cells[#cells + 1] = { q, r }
        index[q * 16 + r] = #cells
    end
end
Y.cells, Y.index = cells, index
local function at(q, r) return index[q * 16 + r] end
Y.at = at
local AXES = { { 1, 0 }, { 0, 1 }, { 1, -1 } }
-- for each cell and axis: the cells along that line in both directions
local ray = {}
for i, c in ipairs(cells) do
    ray[i] = {}
    for a, d in ipairs(AXES) do
        local fwd, back = {}, {}
        local q, r = c[1] + d[1], c[2] + d[2]
        while at(q, r) do fwd[#fwd + 1] = at(q, r); q, r = q + d[1], r + d[2] end
        q, r = c[1] - d[1], c[2] - d[2]
        while at(q, r) do back[#back + 1] = at(q, r); q, r = q - d[1], r - d[2] end
        ray[i][a] = { fwd, back }
    end
end

-- what placing p at i would make: 4 = a win (4 or more), 3 = a losing three, 0 = neither
function Y.makes(b, i, p)
    local best = 0
    for a = 1, 3 do
        local n = 1
        for _, dir in ipairs(ray[i][a]) do
            for _, j in ipairs(dir) do if b[j] == p then n = n + 1 else break end end
        end
        if n >= 4 then return 4 end
        if n == 3 then best = 3 end
    end
    return best
end

function Y.new() local b = {} for i = 1, #cells do b[i] = 0 end return { b = b, turn = 1, ply = 0 } end

function Y.play(s, m)
    local b = {}
    for i = 1, #cells do b[i] = s.b[i] end
    local k = Y.makes(s.b, m[1], s.turn)
    b[m[1]] = s.turn
    local res
    if k == 4 then res = s.turn elseif k == 3 then res = 3 - s.turn end
    return { b = b, turn = 3 - s.turn, ply = s.ply + 1, res = res, line = k > 0 and m[1] or nil, kind = k }
end

function Y.over(s)
    if s.res then return s.res end
    if s.ply >= #cells then return 0 end
end

-- moves: winning ones first, losing threes last
function Y.moves(s)
    local win, mid, lose = {}, {}, {}
    for i = 1, #cells do
        if s.b[i] == 0 then
            local k = Y.makes(s.b, i, s.turn)
            if k == 4 then win[#win + 1] = { i } elseif k == 3 then lose[#lose + 1] = { i } else mid[#mid + 1] = { i } end
        end
    end
    if #win > 0 then return win end
    for _, m in ipairs(lose) do mid[#mid + 1] = m end
    return mid
end

-- from player 1's side: cells where a player would win next (threats), minus cells only they can't use
function Y.eval(s)
    local score = 0
    for i = 1, #cells do
        if s.b[i] == 0 then
            local k1, k2 = Y.makes(s.b, i, 1), Y.makes(s.b, i, 2)
            if k1 == 4 then score = score + 60 elseif k1 == 3 then score = score - 6 end
            if k2 == 4 then score = score - 60 elseif k2 == 3 then score = score + 6 end
        elseif s.b[i] ~= 0 then
            -- the middle is worth a little
            local c = cells[i]
            local d = math.max(math.abs(c[1]), math.abs(c[2]), math.abs(c[1] + c[2]))
            score = score + (s.b[i] == 1 and 1 or -1) * (4 - d)
        end
    end
    return score
end

-- the cells of the finished line through i (for drawing)
function Y.lineAt(b, i, p)
    local out = {}
    for a = 1, 3 do
        local run = { i }
        for _, dir in ipairs(ray[i][a]) do
            for _, j in ipairs(dir) do if b[j] == p then run[#run + 1] = j else break end end
        end
        if #run >= 3 then for _, j in ipairs(run) do out[#out + 1] = j end end
    end
    return out
end

return Y
