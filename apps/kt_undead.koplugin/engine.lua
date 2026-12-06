-- Undead: mirrors "/" and "\" and monsters 1 ghost, 2 vampire, 3 zombie in the other squares.
-- From each edge square, look in: a ghost is seen only in a mirror (after a bounce), a vampire only directly
-- (before any bounce), a zombie always. A clue = monsters seen along that line.
local E = {}
-- the sight lines: for each edge entry k, a list of { cell, bounced }
function E.paths(N, grid)
    local paths = {}
    -- entries: top (down), right (left), bottom (up), left (right), each 1..N
    local starts = {}
    for c = 1, N do starts[#starts + 1] = { 0, c, 1, 0 } end
    for r = 1, N do starts[#starts + 1] = { r, N + 1, 0, -1 } end
    for c = N, 1, -1 do starts[#starts + 1] = { N + 1, c, -1, 0 } end
    for r = N, 1, -1 do starts[#starts + 1] = { r, 0, 0, 1 } end
    for k, s0 in ipairs(starts) do
        local r, c, dr, dc = s0[1], s0[2], s0[3], s0[4]
        local bounced = false
        local p = {}
        while true do
            r, c = r + dr, c + dc
            if r < 1 or r > N or c < 1 or c > N then break end
            local g = grid[(r - 1) * N + c]
            if g == "/" then dr, dc = -dc, -dr; bounced = true
            elseif g == "\\" then dr, dc = dc, dr; bounced = true
            else p[#p + 1] = { (r - 1) * N + c, bounced } end
        end
        paths[k] = p
    end
    return paths, starts
end
local function sees(m, bounced)
    if m == 3 then return true end
    if m == 1 then return bounced end
    if m == 2 then return not bounced end
    return false
end
E.sees = sees
function E.clues(N, grid, mon)
    local paths = E.paths(N, grid)
    local cl = {}
    for k, p in ipairs(paths) do
        local n = 0
        for _, q in ipairs(p) do if sees(mon[q[1]], q[2]) then n = n + 1 end end
        cl[k] = n
    end
    return cl
end
-- count solutions (monsters for the empty squares) up to limit
function E.solve(N, grid, clue, counts, limit, maxNodes)
    limit, maxNodes = limit or 2, maxNodes or 300000
    local paths = E.paths(N, grid)
    local cells = {}
    for i = 1, N * N do if grid[i] ~= "/" and grid[i] ~= "\\" then cells[#cells + 1] = i end end
    -- the path entries each cell is in
    local inPath = {}
    for _, i in ipairs(cells) do inPath[i] = {} end
    for k, p in ipairs(paths) do for _, q in ipairs(p) do table.insert(inPath[q[1]], { k, q[2] }) end end
    local seen, open = {}, {}
    for k, p in ipairs(paths) do seen[k] = 0; open[k] = #p end
    local left = { counts[1], counts[2], counts[3] }
    local mon = {}
    local count, sol, nodes, aborted = 0, nil, 0, false
    -- order cells by how many paths cross them (most constrained first)
    table.sort(cells, function(a, b) return #inPath[a] > #inPath[b] end)
    local function rec(ci)
        if count >= limit or aborted then return end
        if ci > #cells then
            count = count + 1
            if not sol then sol = {} for i, v in pairs(mon) do sol[i] = v end end
            return
        end
        nodes = nodes + 1
        if nodes > maxNodes then aborted = true return end
        local i = cells[ci]
        for m = 1, 3 do
            if left[m] > 0 then
                local ok = true
                for _, e in ipairs(inPath[i]) do
                    local k = e[1]
                    open[k] = open[k] - 1
                    if sees(m, e[2]) then seen[k] = seen[k] + 1 end
                end
                for _, e in ipairs(inPath[i]) do
                    local k = e[1]
                    if seen[k] > clue[k] or seen[k] + open[k] < clue[k] then ok = false end
                end
                if ok then left[m] = left[m] - 1; mon[i] = m; rec(ci + 1); mon[i] = nil; left[m] = left[m] + 1 end
                for _, e in ipairs(inPath[i]) do
                    local k = e[1]
                    open[k] = open[k] + 1
                    if sees(m, e[2]) then seen[k] = seen[k] - 1 end
                end
                if count >= limit or aborted then return end
            end
        end
    end
    rec(1)
    return count, sol, not aborted
end
function E.generate(N, tries)
    for _ = 1, tries or 400 do
        local grid, mon = {}, {}
        local counts = { 0, 0, 0 }
        for i = 1, N * N do
            local x = math.random()
            if x < 0.2 then grid[i] = "/" elseif x < 0.4 then grid[i] = "\\" else
                grid[i] = "."
                local m = math.random(3)
                mon[i] = m
                counts[m] = counts[m] + 1
            end
        end
        if counts[1] > 0 and counts[2] > 0 and counts[3] > 0 then
            local cl = E.clues(N, grid, mon)
            local n, _, ok = E.solve(N, grid, cl, counts, 2, 60000)
            if n == 1 and ok then return { grid = grid, mon = mon, clue = cl, counts = counts } end
        end
    end
end
return E
