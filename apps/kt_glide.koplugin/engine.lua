-- Gem Glide: the ball slides in one of 8 directions until a wall stops it (or a stop square catches it);
-- gems are picked up on the way; a mine ends the slide. Cells: "." blank, "#" wall, "o" stop, "x" mine.
local E = {}
E.DIRS = { { 0, -1 }, { 1, -1 }, { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 } } -- N NE E SE S SW W NW
E.ARROW = { "↑", "↗", "→", "↘", "↓", "↙", "←", "↖" }
local function idx(W, x, y) return (y - 1) * W + x end
E.idx = idx
-- slide from cell i in direction d: returns the cell it rests on (or the mine cell), the cells passed (incl. the end), dead
function E.slide(P, i, d)
    local W, H, g = P.W, P.H, P.g
    local x, y = (i - 1) % W + 1, math.floor((i - 1) / W) + 1
    local dx, dy = E.DIRS[d][1], E.DIRS[d][2]
    local path = {}
    while true do
        local nx, ny = x + dx, y + dy
        if nx < 1 or ny < 1 or nx > W or ny > H then break end
        local j = idx(W, nx, ny)
        local c = g[j]
        if c == "#" then break end
        x, y = nx, ny
        path[#path + 1] = j
        if c == "x" then return j, path, true end
        if c == "o" then break end
    end
    return idx(W, x, y), path, false
end
-- the graph of resting cells reachable from s; edges[i][d] = { to, path } (nil when the slide dies or goes nowhere)
function E.graph(P, s)
    local edges, order = {}, { s }
    edges[s] = {}
    local k = 1
    while k <= #order do
        local i = order[k]; k = k + 1
        for d = 1, 8 do
            local j, path, dead = E.slide(P, i, d)
            if not dead and #path > 0 then
                edges[i][d] = { j, path }
                if not edges[j] then edges[j] = {}; order[#order + 1] = j end
            end
        end
    end
    return edges, order
end
-- resting cells from which s can be reached again (with the forward set: the strongly connected part)
function E.core(edges, s)
    local back = {}
    for i, es in pairs(edges) do
        for d = 1, 8 do local e = es[d]; if e then back[e[1]] = back[e[1]] or {}; table.insert(back[e[1]], i) end end
    end
    local inS, q = { [s] = true }, { s }
    local k = 1
    while k <= #q do
        local i = q[k]; k = k + 1
        for _, p in ipairs(back[i] or {}) do if not inS[p] then inS[p] = true; q[#q + 1] = p end end
    end
    return inS
end
-- size {W,H}: walls, stops and mines at random; gems on squares crossed by safe slides inside the core
function E.generate(W, H, tries)
    for _ = 1, tries or 400 do
        local g = {}
        for i = 1, W * H do
            local r = math.random()
            g[i] = r < 0.12 and "#" or (r < 0.27 and "o" or (r < 0.36 and "x" or "."))
        end
        local blanks = {}
        for i = 1, W * H do if g[i] == "." then blanks[#blanks + 1] = i end end
        local s = blanks[math.random(#blanks)]
        g[s] = "o"
        local P = { W = W, H = H, g = g }
        local edges = E.graph(P, s)
        local core = E.core(edges, s)
        local cand, seen = {}, {}
        local nCore = 0
        for i in pairs(core) do
            nCore = nCore + 1
            for d = 1, 8 do
                local e = edges[i][d]
                if e and core[e[1]] then
                    for _, j in ipairs(e[2]) do
                        if g[j] == "." and not seen[j] then seen[j] = true; cand[#cand + 1] = j end
                    end
                end
            end
        end
        local want = math.floor(W * H / 7)
        if #cand >= want and nCore >= 6 then
            for k = #cand, 2, -1 do local j = math.random(k); cand[k], cand[j] = cand[j], cand[k] end
            local gems = {}
            for k = 1, math.min(#cand, math.floor(W * H / 5)) do gems[cand[k]] = true end
            P.start, P.gems = s, gems
            return P
        end
    end
end
-- the first direction of the shortest way to a slide that picks up a gem still on the board (gems: cell → true)
-- core: the resting cells the ball can always come back from (from E.core); nil when the ball is outside it
function E.hint(P, at, gems, core)
    if not core[at] then return nil end
    local edges = E.graph(P, at)
    local from, q = { [at] = 0 }, { at }
    local k = 1
    while k <= #q do
        local i = q[k]; k = k + 1
        for d = 1, 8 do
            local e = edges[i][d]
            if e and core[e[1]] then
                for _, j in ipairs(e[2]) do
                    if gems[j] then
                        -- walk back to the first move
                        local cur, dir = i, d
                        while cur ~= at do local f = from[cur]; cur, dir = f[1], f[2] end
                        return dir
                    end
                end
                if from[e[1]] == nil then from[e[1]] = { i, d }; q[#q + 1] = e[1] end
            end
        end
    end
end
return E
