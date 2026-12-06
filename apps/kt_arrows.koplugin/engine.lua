-- Arrows: an N×N grid of numbers framed by a ring of border squares. Every border square gets one arrow pointing
-- into the grid; each number counts the arrows that point at its square (along the arrow's whole line).
-- Coordinates: the board is (N+2)×(N+2), rows/cols 0..N+1; the numbers sit in 1..N.
local E = {}
E.DIRS = { { 0, -1 }, { 1, -1 }, { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 } } -- N NE E SE S SW W NW (dx, dy)
E.ARROW = { "↑", "↗", "→", "↘", "↓", "↙", "←", "↖" }
-- the border squares in order round the ring: { x, y }
function E.ring(N)
    local r = {}
    for x = 0, N + 1 do r[#r + 1] = { x, 0 } end
    for y = 1, N + 1 do r[#r + 1] = { N + 1, y } end
    for x = N, 0, -1 do r[#r + 1] = { x, N + 1 } end
    for y = N, 1, -1 do r[#r + 1] = { 0, y } end
    return r
end
-- the interior squares hit by an arrow from (x, y) in direction d (as y*N+x keys), or nil if none
function E.hits(N, x, y, d)
    local dx, dy = E.DIRS[d][1], E.DIRS[d][2]
    local out = {}
    local cx, cy = x + dx, y + dy
    while cx >= 1 and cy >= 1 and cx <= N and cy <= N do
        out[#out + 1] = (cy - 1) * N + cx
        cx, cy = cx + dx, cy + dy
    end
    if #out == 0 then return nil end
    return out
end
-- per ring square: the list of { d, hits } choices
function E.options(N)
    local ring = E.ring(N)
    local opts = {}
    for k, p in ipairs(ring) do
        opts[k] = {}
        for d = 1, 8 do
            local h = E.hits(N, p[1], p[2], d)
            if h then opts[k][#opts[k] + 1] = { d = d, h = h } end
        end
    end
    return ring, opts
end
-- count the arrow assignments that give these numbers (up to limit); clue[i] for i = 1..N*N
function E.solve(N, clue, limit, fixed)
    limit = limit or 2
    local ring, opts = E.options(N)
    local M = #ring
    local need, room = {}, {}
    for i = 1, N * N do need[i] = clue[i]; room[i] = 0 end
    for k = 1, M do
        local seen = {}
        for _, o in ipairs(opts[k]) do for _, i in ipairs(o.h) do seen[i] = true end end
        for i in pairs(seen) do room[i] = room[i] + 1 end
    end
    -- order: ring squares with fewer options first
    local order = {}
    for k = 1, M do order[k] = k end
    table.sort(order, function(a, b) return #opts[a] < #opts[b] end)
    local pick, count, first = {}, 0, nil
    local function rec(n)
        if n > M then
            for i = 1, N * N do if need[i] ~= 0 then return end end
            count = count + 1
            if count == 1 then first = {}; for k = 1, M do first[k] = pick[k] end end
            return
        end
        local k = order[n]
        -- this square no longer counts as room for any of its squares
        local seen = {}
        for _, o in ipairs(opts[k]) do for _, i in ipairs(o.h) do seen[i] = true end end
        for i in pairs(seen) do room[i] = room[i] - 1 end
        for _, o in ipairs(opts[k]) do
            if not fixed or not fixed[k] or fixed[k] == o.d then
                local ok = true
                for _, i in ipairs(o.h) do need[i] = need[i] - 1; if need[i] < 0 then ok = false end end
                if ok then
                    -- every square must still be reachable: need ≤ room left
                    for i in pairs(seen) do if need[i] > room[i] then ok = false break end end
                end
                if ok then
                    pick[k] = o.d
                    rec(n + 1)
                end
                for _, i in ipairs(o.h) do need[i] = need[i] + 1 end
                if count >= limit then break end
            end
        end
        for i in pairs(seen) do room[i] = room[i] + 1 end
    end
    -- squares outside every option still need room checks: start-up test
    for i = 1, N * N do if need[i] > room[i] then return 0 end end
    rec(1)
    return count, first
end
-- the numbers made by an arrow assignment (arrows[k] = direction of ring square k)
function E.numbers(N, arrows)
    local ring = E.ring(N)
    local clue = {}
    for i = 1, N * N do clue[i] = 0 end
    for k, p in ipairs(ring) do
        local d = arrows[k]
        if d then
            local h = E.hits(N, p[1], p[2], d)
            if h then for _, i in ipairs(h) do clue[i] = clue[i] + 1 end end
        end
    end
    return clue
end
-- a puzzle whose numbers have exactly one answer
function E.generate(N)
    local ring, opts = E.options(N)
    for _ = 1, 500 do
        local arrows = {}
        for k = 1, #ring do arrows[k] = opts[k][math.random(#opts[k])].d end
        local clue = E.numbers(N, arrows)
        if E.solve(N, clue, 2) == 1 then return { N = N, clue = clue, sol = arrows } end
    end
end
return E
