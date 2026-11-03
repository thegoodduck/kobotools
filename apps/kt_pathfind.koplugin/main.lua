-- Pathfinding: Draw walls and watch BFS, A* and greedy search explore a grid to find the shortest path
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pathfind = function(on_close)
    local K = require("ktkit")
    K.seed()
    local ALGOS = { "Breadth-first (BFS)", "A* (Manhattan)", "Greedy best-first", "Depth-first (DFS)" }
    local st = K.settings("pathfind")
    local algo = st:readSetting("algo", 2)
    local R, C = 22, 18
    local wall, start, goal = {}, { 2, 2 }, { 21, 17 }
    local order, path, visited
    local G
    for r = 1, R do wall[r] = {} end
    local function run()
        order, path, visited = {}, nil, {}
        local key = function(r, c) return r * 100 + c end
        local prev = {}
        local frontier = { { start[1], start[2], 0, 0 } }
        local gcost = { [key(start[1], start[2])] = 0 }
        local seen = { [key(start[1], start[2])] = true }
        local function h(r, c) return math.abs(r - goal[1]) + math.abs(c - goal[2]) end
        while #frontier > 0 do
            local idx = 1
            if algo == 2 or algo == 3 then
                local best = math.huge
                for i, f in ipairs(frontier) do local hh = h(f[1], f[2]); local pr = (algo == 2 and (f[3] + hh) or hh) * 1000 + hh; if pr < best then best, idx = pr, i end end
            elseif algo == 4 then idx = #frontier end
            local cur = table.remove(frontier, idx)
            local r, c = cur[1], cur[2]
            if not visited[key(r, c)] then
                visited[key(r, c)] = #order + 1
                order[#order + 1] = { r, c }
                if r == goal[1] and c == goal[2] then
                    path = {}
                    local k = key(r, c)
                    while k do path[k] = true; k = prev[k] end
                    return
                end
                for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                    local nr, nc = r + d[1], c + d[2]
                    if nr >= 1 and nr <= R and nc >= 1 and nc <= C and not wall[nr][nc] then
                        local k = key(nr, nc)
                        local ng = cur[3] + 1
                        if algo == 2 then
                            if not gcost[k] or ng < gcost[k] then gcost[k] = ng; prev[k] = key(r, c); frontier[#frontier + 1] = { nr, nc, ng } end
                        elseif not seen[k] then seen[k] = true; prev[k] = key(r, c); frontier[#frontier + 1] = { nr, nc, ng } end
                    end
                end
            end
        end
    end
    local function status()
        local plen = 0
        if path then for _ in pairs(path) do plen = plen + 1 end end
        G.set(string.format("%s · explored %d squares · %s", ALGOS[algo], order and #order or 0, path and ("path " .. (plen - 1) .. " steps") or "no path!"))
    end
    local function paint(bb, x, y, w, h)
        local cell = math.floor(math.min(w / C, h / R))
        local ox, oy = x + math.floor((w - cell * C) / 2), y + math.floor((h - cell * R) / 2)
        local n = math.max(1, #order)
        for r = 1, R do for c = 1, C do
            local px, py = ox + (c - 1) * cell, oy + (r - 1) * cell
            local k = r * 100 + c
            local col = K.WHITE
            if wall[r][c] then col = K.DARK
            elseif path and path[k] then col = K.C.yellow
            elseif visited[k] then
                local t = visited[k] / n
                col = K.rgb(math.floor(120 + 120 * t), math.floor(200 - 120 * t), 255)
            end
            K.box(bb, px, py, cell, cell, col, K.rgb(0xDD, 0xDD, 0xDD), 1)
        end end
        K.rrect(bb, ox + (start[2] - 1) * cell + 4, oy + (start[1] - 1) * cell + 4, cell - 8, cell - 8, K.C.green, 8)
        K.rrect(bb, ox + (goal[2] - 1) * cell + 4, oy + (goal[1] - 1) * cell + 4, cell - 8, cell - 8, K.C.red, 8)
    end
    local mode = "wall"
    local function tap(tx, ty)
        local cell = math.floor(math.min(G.bw / C, G.bh / R))
        local ox, oy = math.floor((G.bw - cell * C) / 2), math.floor((G.bh - cell * R) / 2)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > R or c < 1 or c > C then return end
        if mode == "start" then start = { r, c }; wall[r][c] = nil
        elseif mode == "goal" then goal = { r, c }; wall[r][c] = nil
        elseif not (r == start[1] and c == start[2]) and not (r == goal[1] and c == goal[2]) then wall[r][c] = not wall[r][c] or nil end
        run(); status(); G.redraw()
    end
    run()
    G = K.game{ title = "Pathfinding", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Algorithm…", callback = function() K.choose("Search algorithm", ALGOS, function(i) algo = i; st:saveSetting("algo", i); st:flush(); run(); status(); G.redraw(true) end) end },
          { text = "Tap: walls", callback = function() mode = mode == "wall" and "start" or (mode == "start" and "goal" or "wall"); K.setBtn(G.buttons[1][2], "Tap: " .. (mode == "wall" and "walls" or mode)) end },
          { text = "Random walls", callback = function() for r = 1, R do for c = 1, C do wall[r][c] = math.random() < 0.28 or nil end end wall[start[1]][start[2]] = nil; wall[goal[1]][goal[2]] = nil; run(); status(); G.redraw(true) end },
          { text = "Clear", callback = function() for r = 1, R do wall[r] = {} end run(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pathfind", is_doc_only = false }
