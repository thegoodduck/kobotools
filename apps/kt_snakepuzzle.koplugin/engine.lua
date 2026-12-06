-- Snake puzzle: shade one snake (a path of squares, head to tail) on an N×N grid. Numbers outside say how many
-- squares of each row and column belong to it. The snake never touches itself, not even diagonally.
local E = {}
local O4 = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
-- may square (x, y) be the k-th square of a path whose squares are at[] (cell → index)?
local function okNext(N, at, x, y, k)
    for dy = -1, 1 do
        for dx = -1, 1 do
            if dx ~= 0 or dy ~= 0 then
                local nx, ny = x + dx, y + dy
                if nx >= 1 and ny >= 1 and nx <= N and ny <= N then
                    local j = at[(ny - 1) * N + nx]
                    if j then
                        if dx ~= 0 and dy ~= 0 then
                            if j < k - 2 then return false end
                        elseif j ~= k - 1 then return false end
                    end
                end
            end
        end
    end
    return true
end
E.okNext = okNext
-- a random snake of length about L
function E.randomSnake(N, L)
    for _ = 1, 400 do
        local x, y = math.random(N), math.random(N)
        local path, at = { { x, y } }, { [(y - 1) * N + x] = 1 }
        local stuck = false
        while #path < L and not stuck do
            local opts = {}
            local cx, cy = path[#path][1], path[#path][2]
            for _, d in ipairs(O4) do
                local nx, ny = cx + d[1], cy + d[2]
                if nx >= 1 and ny >= 1 and nx <= N and ny <= N and not at[(ny - 1) * N + nx] and okNext(N, at, nx, ny, #path + 1) then
                    opts[#opts + 1] = { nx, ny }
                end
            end
            if #opts == 0 then stuck = true
            else
                -- prefer going straight a little, for longer snakes
                local p = opts[math.random(#opts)]
                path[#path + 1] = p
                at[(p[2] - 1) * N + p[1]] = #path
            end
        end
        if #path >= L then return path end
    end
end
function E.counts(N, path)
    local rows, cols = {}, {}
    for k = 1, N do rows[k], cols[k] = 0, 0 end
    for _, p in ipairs(path) do rows[p[2]] = rows[p[2]] + 1; cols[p[1]] = cols[p[1]] + 1 end
    return rows, cols
end
-- count snakes from head to tail matching the counts (up to limit); given[cell] = true squares that must be snake
function E.solve(N, rows, cols, head, tail, limit, budget)
    limit = limit or 2
    local rl, cl = {}, {}
    local total = 0
    for k = 1, N do rl[k], cl[k] = rows[k], cols[k]; total = total + rows[k] end
    local at = {}
    local count, first, nodes = 0, nil, 0
    budget = budget or 2000000
    local path = {}
    local tx, ty = tail[1], tail[2]
    local function rec(x, y, k)
        nodes = nodes + 1
        if nodes > budget then count = limit + 1 return end
        if x == tx and y == ty then
            if k == total then
                for r = 1, N do if rl[r] ~= 0 or cl[r] ~= 0 then return end end
                count = count + 1
                if count == 1 then first = {} for i = 1, k do first[i] = { path[i][1], path[i][2] } end end
            end
            return
        end
        local left = total - k
        if math.abs(x - tx) + math.abs(y - ty) > left then return end
        for _, d in ipairs(O4) do
            local nx, ny = x + d[1], y + d[2]
            if nx >= 1 and ny >= 1 and nx <= N and ny <= N then
                local c = (ny - 1) * N + nx
                if not at[c] and rl[ny] > 0 and cl[nx] > 0 and okNext(N, at, nx, ny, k + 1) then
                    -- the tail is only reached as the last square
                    if not (nx == tx and ny == ty and k + 1 ~= total) then
                        at[c] = k + 1; rl[ny] = rl[ny] - 1; cl[nx] = cl[nx] - 1; path[k + 1] = { nx, ny }
                        rec(nx, ny, k + 1)
                        at[c] = nil; rl[ny] = rl[ny] + 1; cl[nx] = cl[nx] + 1
                        if count >= limit then return end
                    end
                end
            end
        end
    end
    local hx, hy = head[1], head[2]
    at[(hy - 1) * N + hx] = 1; rl[hy] = rl[hy] - 1; cl[hx] = cl[hx] - 1; path[1] = { hx, hy }
    rec(hx, hy, 1)
    return count, first, nodes
end
-- N, length range: a snake with a unique answer
function E.generate(N, lo, hi)
    for _ = 1, 300 do
        local path = E.randomSnake(N, math.random(lo, hi))
        if path then
            local rows, cols = E.counts(N, path)
            local c = E.solve(N, rows, cols, path[1], path[#path], 2, 300000)
            if c == 1 then return { N = N, rows = rows, cols = cols, head = path[1], tail = path[#path], sol = path } end
        end
    end
end
return E
