-- Push Five: a 5×5 grid of cubes, blank (0) or marked 1 / 2. On your turn take a cube from the edge that is blank
-- or yours, and push it back in at one end of its row or column (not where it came from): the line slides along
-- and the cube shows your mark. Five of your marks in a line wins; make the opponent's five and you lose.
local E = {}
local function idx(x, y) return y * 5 + x + 1 end
E.idx = idx
E.LINES = {}
for y = 0, 4 do local l = {} for x = 0, 4 do l[#l + 1] = idx(x, y) end E.LINES[#E.LINES + 1] = l end
for x = 0, 4 do local l = {} for y = 0, 4 do l[#l + 1] = idx(x, y) end E.LINES[#E.LINES + 1] = l end
E.LINES[#E.LINES + 1] = { idx(0, 0), idx(1, 1), idx(2, 2), idx(3, 3), idx(4, 4) }
E.LINES[#E.LINES + 1] = { idx(4, 0), idx(3, 1), idx(2, 2), idx(1, 3), idx(0, 4) }
-- the moves: { from = cell, to = cell } where to is the end it goes in at
function E.moves(b, me)
    local out = {}
    for y = 0, 4 do
        for x = 0, 4 do
            if x == 0 or y == 0 or x == 4 or y == 4 then
                local v = b[idx(x, y)]
                if v == 0 or v == me then
                    local ends = {}
                    if x ~= 0 then ends[#ends + 1] = idx(0, y) end
                    if x ~= 4 then ends[#ends + 1] = idx(4, y) end
                    if y ~= 0 then ends[#ends + 1] = idx(x, 0) end
                    if y ~= 4 then ends[#ends + 1] = idx(x, 4) end
                    for _, t in ipairs(ends) do
                        -- only ends on the cube's own row or column
                        local tx, ty = (t - 1) % 5, math.floor((t - 1) / 5)
                        if tx == x or ty == y then out[#out + 1] = { from = idx(x, y), to = t } end
                    end
                end
            end
        end
    end
    return out
end
-- a new board after the move
function E.apply(b, m, me)
    local n = {}
    for i = 1, 25 do n[i] = b[i] end
    local fx, fy = (m.from - 1) % 5, math.floor((m.from - 1) / 5)
    local tx, ty = (m.to - 1) % 5, math.floor((m.to - 1) / 5)
    if fy == ty then
        local step = (tx > fx) and 1 or -1
        for x = fx, tx - step, step do n[idx(x, fy)] = b[idx(x + step, fy)] end
    else
        local step = (ty > fy) and 1 or -1
        for y = fy, ty - step, step do n[idx(fx, y)] = b[idx(fx, y + step)] end
    end
    n[m.to] = me
    return n
end
function E.fives(b, p)
    for _, l in ipairs(E.LINES) do
        local ok = true
        for _, i in ipairs(l) do if b[i] ~= p then ok = false break end end
        if ok then return l end
    end
end
-- the winner after `me` moved: the opponent if they now have five (even if me too), else me if me has five
function E.result(b, me)
    local op = 3 - me
    if E.fives(b, op) then return op end
    if E.fives(b, me) then return me end
    return nil
end
local W = { [0] = 0, 1, 3, 9, 30, 0 }
function E.eval(b, me)
    local op = 3 - me
    local s = 0
    for _, l in ipairs(E.LINES) do
        local a, c = 0, 0
        for _, i in ipairs(l) do if b[i] == me then a = a + 1 elseif b[i] == op then c = c + 1 end end
        if c == 0 then s = s + W[a] elseif a == 0 then s = s - W[c] else s = s + (W[a] - W[c]) * 0.3 end
    end
    if b[idx(2, 2)] == me then s = s + 2 elseif b[idx(2, 2)] == op then s = s - 2 end
    return s
end
local WIN = 100000
local function search(b, me, depth, alpha, beta, ply)
    local ms = E.moves(b, me)
    local scored = {}
    for _, m in ipairs(ms) do
        local nb = E.apply(b, m, me)
        local r = E.result(nb, me)
        local v
        if r == me then v = WIN - ply elseif r then v = -WIN + ply else v = nil end
        scored[#scored + 1] = { m, nb, v, v or E.eval(nb, me) }
    end
    if ply == 0 then for i = #scored, 2, -1 do local j = math.random(i); scored[i], scored[j] = scored[j], scored[i] end end
    table.sort(scored, function(a, c) return a[4] > c[4] end)
    local best, bm = -math.huge, nil
    for i, e in ipairs(scored) do
        local v = e[3]
        if not v then
            if depth <= 1 then v = e[4] else v = -search(e[2], 3 - me, depth - 1, -beta, -alpha, ply + 1) end
        end
        if v > best then best, bm = v, e[1] end
        if v > alpha then alpha = v end
        if alpha >= beta then break end
    end
    return best, bm
end
function E.choose(b, me, level)
    local depth = ({ 1, 2, 4 })[level] or 2
    local ms = E.moves(b, me)
    -- shuffle so equal moves vary
    local _, m = search(b, me, depth, -math.huge, math.huge, 0)
    if level == 1 and math.random() < 0.3 then
        local safe = {}
        for _, mv in ipairs(ms) do
            local nb = E.apply(b, mv, me)
            if not E.result(nb, me) then safe[#safe + 1] = mv end
        end
        if #safe > 0 then return safe[math.random(#safe)] end
    end
    return m
end
return E
