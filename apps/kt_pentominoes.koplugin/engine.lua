-- Pentominoes: the twelve pieces, their orientations, boards, and a solver (first empty square, try every piece)
local E = {}
E.NAMES = { "F", "I", "L", "N", "P", "T", "U", "V", "W", "X", "Y", "Z" }
local SHAPES = {
    { { 0, 1 }, { 0, 2 }, { 1, 0 }, { 1, 1 }, { 2, 1 } }, { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }, { 4, 0 } },
    { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 3, 0 }, { 3, 1 } }, { { 0, 1 }, { 1, 1 }, { 2, 0 }, { 2, 1 }, { 3, 0 } },
    { { 0, 0 }, { 0, 1 }, { 1, 0 }, { 1, 1 }, { 2, 0 } }, { { 0, 0 }, { 0, 1 }, { 0, 2 }, { 1, 1 }, { 2, 1 } },
    { { 0, 0 }, { 0, 2 }, { 1, 0 }, { 1, 1 }, { 1, 2 } }, { { 0, 0 }, { 1, 0 }, { 2, 0 }, { 2, 1 }, { 2, 2 } },
    { { 0, 0 }, { 1, 0 }, { 1, 1 }, { 2, 1 }, { 2, 2 } }, { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, 2 }, { 2, 1 } },
    { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 2, 1 }, { 3, 1 } }, { { 0, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 }, { 2, 2 } },
}
-- normalise a list of points: shift to 0,0, sort row-major, record height/width
local function norm(pts)
    local mr, mc = math.huge, math.huge
    for _, p in ipairs(pts) do mr, mc = math.min(mr, p[1]), math.min(mc, p[2]) end
    local out = {}
    for i, p in ipairs(pts) do out[i] = { p[1] - mr, p[2] - mc } end
    table.sort(out, function(a, b) return a[1] * 10 + a[2] < b[1] * 10 + b[2] end)
    local h, w = 0, 0
    for _, p in ipairs(out) do h, w = math.max(h, p[1]), math.max(w, p[2]) end
    out.h, out.w = h + 1, w + 1
    local key = ""
    for _, p in ipairs(out) do key = key .. p[1] .. p[2] .. "," end
    out.key = key
    return out
end
E.norm = norm
-- shape k turned `rot` quarter turns clockwise, mirrored first if flip
function E.shape(k, rot, flip)
    local pts = {}
    for _, p in ipairs(SHAPES[k]) do
        local r, c = p[1], flip and -p[2] or p[2]
        for _ = 1, rot % 4 do r, c = c, -r end
        pts[#pts + 1] = { r, c }
    end
    return norm(pts)
end
-- distinct orientations of each piece
E.OR = {}
for k = 1, 12 do
    E.OR[k] = {}
    local seen = {}
    for f = 0, 1 do for rot = 0, 3 do
        local o = E.shape(k, rot, f == 1)
        if not seen[o.key] then seen[o.key] = true; E.OR[k][#E.OR[k] + 1] = o end
    end end
end
-- boards: rows, cols and blocked squares
E.BOARDS = {
    { name = "6 × 10", R = 6, C = 10 },
    { name = "5 × 12", R = 5, C = 12 },
    { name = "4 × 15", R = 4, C = 15 },
    { name = "3 × 20", R = 3, C = 20 },
    { name = "8 × 8, hole in the middle", R = 8, C = 8, holes = { { 4, 4 }, { 4, 5 }, { 5, 4 }, { 5, 5 } } },
}
-- cells: b[(r-1)*C + c] = false (free) | "#" (hole) | piece number
function E.blank(bd)
    local b = {}
    for i = 1, bd.R * bd.C do b[i] = false end
    for _, h in ipairs(bd.holes or {}) do b[(h[1] - 1) * bd.C + h[2]] = "#" end
    return b
end
function E.fits(bd, b, o, r, c)
    if r < 1 or c < 1 or r + o.h - 1 > bd.R or c + o.w - 1 > bd.C then return false end
    for _, p in ipairs(o) do if b[(r + p[1] - 1) * bd.C + c + p[2]] then return false end end
    return true
end
function E.put(bd, b, o, r, c, v)
    for _, p in ipairs(o) do b[(r + p[1] - 1) * bd.C + c + p[2]] = v end
end
-- solve from a partly filled board (used[k] = true for placed pieces).
-- returns a list of placements { k, o, r, c } for the remaining pieces, or nil (and true if it gave up)
function E.solve(bd, b0, used0, maxNodes)
    local R, C = bd.R, bd.C
    local b = {}
    for i = 1, R * C do b[i] = b0[i] end
    local used = {}
    for k = 1, 12 do used[k] = used0[k] end
    local nodes, cut = 0, false
    local sol = {}
    -- quick dead-end check: every empty region must be a multiple of 5
    local function regionsOk()
        local seen = {}
        for i = 1, R * C do
            if not b[i] and not seen[i] then
                local stack, n = { i }, 0
                seen[i] = true
                while #stack > 0 do
                    local j = table.remove(stack)
                    n = n + 1
                    local r, c = math.floor((j - 1) / C), (j - 1) % C
                    local nb = {}
                    if r > 0 then nb[#nb + 1] = j - C end
                    if r < R - 1 then nb[#nb + 1] = j + C end
                    if c > 0 then nb[#nb + 1] = j - 1 end
                    if c < C - 1 then nb[#nb + 1] = j + 1 end
                    for _, q in ipairs(nb) do if not b[q] and not seen[q] then seen[q] = true; stack[#stack + 1] = q end end
                end
                if n % 5 ~= 0 then return false end
            end
        end
        return true
    end
    local function rec()
        nodes = nodes + 1
        if nodes > maxNodes then cut = true return false end
        local e
        for i = 1, R * C do if not b[i] then e = i break end end
        if not e then return true end
        local er, ec = math.floor((e - 1) / C) + 1, (e - 1) % C + 1
        for k = 1, 12 do
            if not used[k] then
                for _, o in ipairs(E.OR[k]) do
                    -- the orientation's first square goes on the empty square
                    local r, c = er - o[1][1], ec - o[1][2]
                    if E.fits(bd, b, o, r, c) then
                        E.put(bd, b, o, r, c, k)
                        used[k] = true
                        sol[#sol + 1] = { k, o, r, c }
                        if regionsOk() and rec() then return true end
                        sol[#sol] = nil
                        used[k] = nil
                        E.put(bd, b, o, r, c, false)
                        if cut then return false end
                    end
                end
            end
        end
        return false
    end
    if not regionsOk() then return nil end
    if rec() then return sol end
    return nil, cut
end
return E
