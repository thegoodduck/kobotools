-- Quoridor rules. Squares (r, c) 1..9. Walls sit on the 8×8 grid points between squares:
-- h[k] (k = (r-1)*8 + c) blocks between rows r and r+1 under columns c and c+1;
-- v[k] blocks between columns c and c+1 beside rows r and r+1.
local Q = { N = 9 }
local N = 9
local function gk(r, c) return (r - 1) * 8 + c end
Q.gk = gk

-- can a pawn step from (r,c) to the side square (r+dr, c+dc)?
function Q.open(s, r, c, dr, dc)
    local r2, c2 = r + dr, c + dc
    if r2 < 1 or r2 > N or c2 < 1 or c2 > N then return false end
    if dr ~= 0 then
        local rr = math.min(r, r2) -- wall row between rr and rr+1
        if (c <= 8 and s.h[gk(rr, c)]) or (c >= 2 and s.h[gk(rr, c - 1)]) then return false end
    else
        local cc = math.min(c, c2)
        if (r <= 8 and s.v[gk(r, cc)]) or (r >= 2 and s.v[gk(r - 1, cc)]) then return false end
    end
    return true
end

local DIRS = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
-- shortest number of steps to the goal row (walls only; pawns ignored), or nil if cut off
function Q.dist(s, p)
    local goal = p == 1 and 1 or N
    local sr, sc = s.pos[p][1], s.pos[p][2]
    if sr == goal then return 0 end
    local seen = { [sr * 16 + sc] = 0 }
    local q, head = { { sr, sc } }, 1
    while head <= #q do
        local cur = q[head]; head = head + 1
        local d = seen[cur[1] * 16 + cur[2]]
        for _, dd in ipairs(DIRS) do
            if Q.open(s, cur[1], cur[2], dd[1], dd[2]) then
                local r2, c2 = cur[1] + dd[1], cur[2] + dd[2]
                local key = r2 * 16 + c2
                if not seen[key] then
                    if r2 == goal then return d + 1 end
                    seen[key] = d + 1
                    q[#q + 1] = { r2, c2 }
                end
            end
        end
    end
end

-- the squares on one shortest path to goal (for choosing walls worth trying)
function Q.path(s, p)
    local goal = p == 1 and 1 or N
    local sr, sc = s.pos[p][1], s.pos[p][2]
    local prev = { [sr * 16 + sc] = false }
    local q, head = { { sr, sc } }, 1
    while head <= #q do
        local cur = q[head]; head = head + 1
        if cur[1] == goal then
            local out, k = {}, cur[1] * 16 + cur[2]
            while k do out[#out + 1] = { math.floor(k / 16), k % 16 }; k = prev[k] or nil end
            return out
        end
        for _, dd in ipairs(DIRS) do
            if Q.open(s, cur[1], cur[2], dd[1], dd[2]) then
                local key = (cur[1] + dd[1]) * 16 + cur[2] + dd[2]
                if prev[key] == nil then prev[key] = cur[1] * 16 + cur[2]; q[#q + 1] = { cur[1] + dd[1], cur[2] + dd[2] } end
            end
        end
    end
    return {}
end

-- pawn moves for the side to move, with the jump rules
function Q.steps(s)
    local p = s.turn
    local me, op = s.pos[p], s.pos[3 - p]
    local out = {}
    for _, d in ipairs(DIRS) do
        if Q.open(s, me[1], me[2], d[1], d[2]) then
            local r2, c2 = me[1] + d[1], me[2] + d[2]
            if r2 == op[1] and c2 == op[2] then
                -- straight jump if nothing is behind the other pawn, else to its sides
                if Q.open(s, r2, c2, d[1], d[2]) then out[#out + 1] = { r2 + d[1], c2 + d[2] }
                else
                    for _, e in ipairs(DIRS) do
                        if (e[1] ~= 0) ~= (d[1] ~= 0) and Q.open(s, r2, c2, e[1], e[2]) then out[#out + 1] = { r2 + e[1], c2 + e[2] } end
                    end
                end
            else
                out[#out + 1] = { r2, c2 }
            end
        end
    end
    return out
end

-- can a wall go at grid point (r, c), "h" or "v"? (no overlap, no crossing, both players keep a path)
function Q.wallOK(s, kind, r, c)
    if r < 1 or r > 8 or c < 1 or c > 8 then return false end
    if s.walls[s.turn] <= 0 then return false end
    local k = gk(r, c)
    if s.h[k] or s.v[k] then return false end
    if kind == "h" then
        if (c > 1 and s.h[gk(r, c - 1)]) or (c < 8 and s.h[gk(r, c + 1)]) then return false end
    else
        if (r > 1 and s.v[gk(r - 1, c)]) or (r < 8 and s.v[gk(r + 1, c)]) then return false end
    end
    local t = { h = s.h, v = s.v, pos = s.pos }
    local set = kind == "h" and s.h or s.v
    set[k] = true
    local ok = Q.dist(t, 1) ~= nil and Q.dist(t, 2) ~= nil
    set[k] = nil
    return ok
end

function Q.new()
    return { pos = { { 9, 5 }, { 1, 5 } }, walls = { 10, 10 }, h = {}, v = {}, turn = 1, ply = 0 }
end

function Q.play(s, m)
    local h, v = {}, {}
    for k, x in pairs(s.h) do h[k] = x end
    for k, x in pairs(s.v) do v[k] = x end
    local pos = { { s.pos[1][1], s.pos[1][2] }, { s.pos[2][1], s.pos[2][2] } }
    local walls = { s.walls[1], s.walls[2] }
    if m.wall then
        if m.wall == "h" then h[gk(m[1], m[2])] = s.turn else v[gk(m[1], m[2])] = s.turn end
        walls[s.turn] = walls[s.turn] - 1
    else
        pos[s.turn] = { m[1], m[2] }
    end
    return { pos = pos, walls = walls, h = h, v = v, turn = 3 - s.turn, ply = s.ply + 1 }
end

function Q.over(s)
    if s.pos[1][1] == 1 then return 1 end
    if s.pos[2][1] == N then return 2 end
    if s.ply >= 300 then return 0 end
end

-- moves for the search: every pawn move, plus walls near either pawn's shortest path
function Q.moves(s)
    local out = {}
    for _, m in ipairs(Q.steps(s)) do out[#out + 1] = m end
    if s.walls[s.turn] > 0 then
        local seen = {}
        local function try(kind, r, c)
            local key = kind .. (r * 16 + c)
            if seen[key] then return end
            seen[key] = true
            if Q.wallOK(s, kind, r, c) then out[#out + 1] = { r, c, wall = kind } end
        end
        local op = 3 - s.turn
        local path = Q.path(s, op)
        for i = 1, math.min(#path, 4) do
            -- the opponent's next few steps: block between consecutive path squares
            local a, b = path[#path - i + 1], path[#path - i]
            if b then
                if a[1] ~= b[1] then
                    local r = math.min(a[1], b[1])
                    try("h", r, a[2]); try("h", r, a[2] - 1)
                else
                    local c = math.min(a[2], b[2])
                    try("v", a[1], c); try("v", a[1] - 1, c)
                end
            end
        end
    end
    return out
end

-- from player 1's side: the race of shortest paths, walls in hand as a small bonus
function Q.eval(s)
    local d1, d2 = Q.dist(s, 1) or 99, Q.dist(s, 2) or 99
    local tempo = s.turn == 1 and 0.5 or -0.5
    return math.floor(((d2 - d1) + tempo) * 100 + (s.walls[1] - s.walls[2]) * 12)
end

return Q
