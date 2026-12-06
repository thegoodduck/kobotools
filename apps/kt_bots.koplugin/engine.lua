-- Park the Bot: robots on a 5×5 board slide in a straight line until they bump into another robot. With
-- nothing in the way a robot would roll off the board, so that move isn't allowed. Get the red robot (robot 1)
-- onto the centre square. State: a list of squares (1..25) per robot.
local E = {}
E.N = 5
E.CENTRE = 13
local DIRS = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }
E.DIRS = DIRS
local function xy(i) return (i - 1) % 5, math.floor((i - 1) / 5) end
-- where robot k ends up going in direction d, or nil
function E.slide(pos, k, d)
    local occ = {}
    for j, p in ipairs(pos) do if j ~= k then occ[p] = true end end
    local x, y = xy(pos[k])
    local dx, dy = DIRS[d][1], DIRS[d][2]
    local moved = false
    while true do
        local nx, ny = x + dx, y + dy
        if nx < 0 or ny < 0 or nx > 4 or ny > 4 then return nil end -- would fall off
        if occ[ny * 5 + nx + 1] then break end
        x, y = nx, ny
        moved = true
    end
    if not moved then return nil end
    return y * 5 + x + 1
end
local function key(pos)
    -- robot 1 is special; the others are interchangeable helpers, so sort them
    local h = {}
    for j = 2, #pos do h[#h + 1] = pos[j] end
    table.sort(h)
    return pos[1] .. ":" .. table.concat(h, ",")
end
-- breadth-first search: the fewest moves to park robot 1, and the first move of one best line
function E.solve(pos, maxDepth)
    maxDepth = maxDepth or 30
    if pos[1] == E.CENTRE then return 0 end
    local start = { pos = pos, first = nil }
    local seen = { [key(pos)] = true }
    local frontier = { start }
    for depth = 1, maxDepth do
        local nextF = {}
        for _, node in ipairs(frontier) do
            for k = 1, #node.pos do
                for d = 1, 4 do
                    local to = E.slide(node.pos, k, d)
                    if to then
                        local np = {}
                        for j, p in ipairs(node.pos) do np[j] = p end
                        np[k] = to
                        local kk = key(np)
                        if not seen[kk] then
                            seen[kk] = true
                            local first = node.first or { k, d }
                            if np[1] == E.CENTRE then return depth, first end
                            nextF[#nextF + 1] = { pos = np, first = first }
                        end
                    end
                end
            end
        end
        if #nextF == 0 then return nil end
        frontier = nextF
    end
    return nil
end
-- a puzzle needing between lo and hi moves, with nRobots robots
function E.generate(nRobots, lo, hi, tries)
    for _ = 1, tries or 3000 do
        local cells = {}
        for i = 1, 25 do cells[i] = i end
        for i = 25, 2, -1 do local j = math.random(i); cells[i], cells[j] = cells[j], cells[i] end
        local pos = {}
        for k = 1, nRobots do pos[k] = cells[k] end
        local occupied = false
        for k = 1, nRobots do if pos[k] == E.CENTRE then occupied = true end end
        if not occupied then
            local n = E.solve(pos, hi)
            if n and n >= lo and n <= hi then return pos, n end
        end
    end
end
return E
