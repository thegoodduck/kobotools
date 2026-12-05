-- Untangle engine: a planar graph built from random lines (points = crossings of the lines, edges = the
-- stretches of each line between neighbouring crossings), then scattered on a circle
local E = {}
-- n lines in general position -> points and edges
function E.generate(nlines)
    for _ = 1, 50 do
        local L = {}
        for i = 1, nlines do
            local a = math.random() * math.pi
            local d = (math.random() - 0.5) * 0.8
            L[i] = { math.cos(a), math.sin(a), d } -- x cos + y sin = d
        end
        local pts, id = {}, {}
        local ok = true
        local onLine = {}
        for i = 1, nlines do onLine[i] = {} end
        for i = 1, nlines do for j = i + 1, nlines do
            local a1, b1, c1 = L[i][1], L[i][2], L[i][3]
            local a2, b2, c2 = L[j][1], L[j][2], L[j][3]
            local det = a1 * b2 - a2 * b1
            if math.abs(det) < 0.05 then ok = false break end
            local x, y = (c1 * b2 - c2 * b1) / det, (a1 * c2 - a2 * c1) / det
            pts[#pts + 1] = { x, y }
            local k = #pts
            -- position along each line (the direction is (-sin, cos))
            onLine[i][#onLine[i] + 1] = { k, -x * b1 + y * a1 }
            onLine[j][#onLine[j] + 1] = { k, -x * b2 + y * a2 }
        end if not ok then break end end
        if ok then
            local edges, seen = {}, {}
            for i = 1, nlines do
                table.sort(onLine[i], function(p, q) return p[2] < q[2] end)
                for k = 1, #onLine[i] - 1 do
                    local a, b = onLine[i][k][1], onLine[i][k + 1][1]
                    local key = math.min(a, b) * 1000 + math.max(a, b)
                    if not seen[key] then seen[key] = true; edges[#edges + 1] = { a, b } end
                end
            end
            return pts, edges
        end
    end
end
-- do segments p1-p2 and p3-p4 cross (sharing an end doesn't count)?
local function orient(ax, ay, bx, by, cx, cy) local v = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax) if v > 1e-9 then return 1 elseif v < -1e-9 then return -1 end return 0 end
local function onSeg(ax, ay, bx, by, cx, cy) return math.min(ax, bx) - 1e-9 <= cx and cx <= math.max(ax, bx) + 1e-9 and math.min(ay, by) - 1e-9 <= cy and cy <= math.max(ay, by) + 1e-9 end
function E.cross(P, e, f)
    if e[1] == f[1] or e[1] == f[2] or e[2] == f[1] or e[2] == f[2] then return false end
    local a, b, c, d = P[e[1]], P[e[2]], P[f[1]], P[f[2]]
    local o1 = orient(a[1], a[2], b[1], b[2], c[1], c[2])
    local o2 = orient(a[1], a[2], b[1], b[2], d[1], d[2])
    local o3 = orient(c[1], c[2], d[1], d[2], a[1], a[2])
    local o4 = orient(c[1], c[2], d[1], d[2], b[1], b[2])
    if o1 ~= o2 and o3 ~= o4 then return true end
    if o1 == 0 and onSeg(a[1], a[2], b[1], b[2], c[1], c[2]) then return true end
    if o2 == 0 and onSeg(a[1], a[2], b[1], b[2], d[1], d[2]) then return true end
    if o3 == 0 and onSeg(c[1], c[2], d[1], d[2], a[1], a[2]) then return true end
    if o4 == 0 and onSeg(c[1], c[2], d[1], d[2], b[1], b[2]) then return true end
    return false
end
-- crossing edges: set of edge indexes, and the number of crossing pairs
function E.crossings(P, edges)
    local bad, n = {}, 0
    for i = 1, #edges do for j = i + 1, #edges do
        if E.cross(P, edges[i], edges[j]) then bad[i] = true; bad[j] = true; n = n + 1 end
    end end
    return bad, n
end
-- scatter the points on a circle in random order (that is nearly always tangled)
function E.scatter(n)
    local order = {}
    for i = 1, n do order[i] = i end
    for a = n, 2, -1 do local b = math.random(a) order[a], order[b] = order[b], order[a] end
    local P = {}
    for k, i in ipairs(order) do
        local t = 2 * math.pi * (k - 1) / n
        P[i] = { 0.5 + 0.44 * math.cos(t), 0.5 + 0.44 * math.sin(t) }
    end
    return P
end
return E
