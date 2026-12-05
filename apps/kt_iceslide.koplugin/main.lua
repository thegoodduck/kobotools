-- Ice Slide: Slide across the ice until you hit a rock; reach the goal in few moves. Endless levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.iceslide = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("iceslide")
    local level = st:readSetting("level", 1)
    local N, rocks, px, py, gx, gy, moves, par, G
    local DIRS = { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }
    local function slide(x, y, d)
        while true do
            local nx, ny = x + d[1], y + d[2]
            if nx < 1 or nx > N or ny < 1 or ny > N or rocks[ny][nx] then return x, y end
            x, y = nx, ny
            if x == gx and y == gy then return x, y end
        end
    end
    local function bfs(sx, sy)
        local dist = { [sy * 100 + sx] = 0 }
        local q = { { sx, sy } }
        local h = 1
        while h <= #q do
            local p = q[h]; h = h + 1
            if p[1] == gx and p[2] == gy then return dist[p[2] * 100 + p[1]] end
            for _, d in ipairs(DIRS) do
                local nx, ny = slide(p[1], p[2], d)
                if not dist[ny * 100 + nx] then dist[ny * 100 + nx] = dist[p[2] * 100 + p[1]] + 1; q[#q + 1] = { nx, ny } end
            end
        end
    end
    local function setup()
        N = math.min(12, 6 + math.floor(level / 3))
        local want = math.min(14, 3 + math.floor(level / 2))
        local best
        for _ = 1, 300 do
            rocks = {}
            for r = 1, N do rocks[r] = {} for c = 1, N do rocks[r][c] = math.random() < 0.16 end end
            px, py = math.random(N), math.random(N); gx, gy = math.random(N), math.random(N)
            rocks[py][px] = false; rocks[gy][gx] = false
            if not (px == gx and py == gy) then
                local d = bfs(px, py)
                if d and d >= want then par = d; best = true; break end
                if d and (not best or d > (par or 0)) then par = d end
            end
        end
        moves = 0
    end
    local function status()
        if px == gx and py == gy then G.set(string.format("Level %d done in %d moves (par %d)! → Next", level, moves, par))
        else G.set(string.format("Level %d   moves %d   par %d", level, moves, par or 0)) end
    end
    local function move(d)
        if px == gx and py == gy then return end
        local nx, ny = slide(px, py, d)
        if nx == px and ny == py then return end
        px, py = nx, ny
        moves = moves + 1
        if px == gx and py == gy then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(px == gx and py == gy)
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            ax, ay = x + ax, y + ay
            K.fill(bb, ax, ay, gr.cell, gr.cell, K.C.lblue)
            K.border(bb, ax, ay, gr.cell, gr.cell, 1, K.WHITE)
            if rocks[r][c] then K.circle(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.45, K.rgb(0x70, 0x70, 0x78)); K.circle(bb, ax + gr.cell * 0.4, ay + gr.cell * 0.4, gr.cell * 0.12, K.LIGHT) end
            if r == gy and c == gx then K.fill(bb, ax + 6, ay + 6, gr.cell - 12, gr.cell - 12, K.C.green); K.drawText(bb, "★", math.floor(gr.cell * 0.6), ax, ay, gr.cell, gr.cell, K.C.yellow, true) end
        end end
        local ax, ay = gr.xy(py, px)
        K.disc(bb, x + ax + gr.cell / 2, y + ay + gr.cell / 2, gr.cell * 0.4, K.C.red, K.BLACK, 3)
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local ax, ay = gr.xy(py, px)
        local dx, dy = tx - (ax + gr.cell / 2), ty - (ay + gr.cell / 2)
        if math.abs(dx) > math.abs(dy) then move(dx > 0 and DIRS[4] or DIRS[3]) else move(dy > 0 and DIRS[2] or DIRS[1]) end
    end
    setup()
    local U = K.undo(function() return { px = px, py = py, moves = moves } end, 300, function(t) px, py, moves = t.px, t.py, t.moves end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup) -- new level: fresh history
    move = U.wrap(move)
    G = K.game{ keep = { app = "iceslide",
        get = function() if px == gx and py == gy then return nil end return { level = level, N = N, rocks = rocks, px = px, py = py, gx = gx, gy = gy, moves = moves, par = par } end,
        set = function(t) if t.level ~= level or type(t.rocks) ~= "table" or #t.rocks ~= t.N then return false end N, rocks, px, py, gx, gy, moves, par = t.N, t.rocks, t.px, t.py, t.gx, t.gy, t.moves or 0, t.par end },
        title = "Ice Slide", color = K.C.cyan, square = true, paint = paint, tap = tap, on_close = on_close,
        on_swipe = function(d) if d == "north" then move(DIRS[1]) elseif d == "south" then move(DIRS[2]) elseif d == "west" then move(DIRS[3]) elseif d == "east" then move(DIRS[4]) end end,
        rows = { { { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "Restart", callback = function() local l = level; setup(); level = l; status(); G.redraw(true) end },
            { text = "Next ▶", callback = function() if px == gx and py == gy then level = level + 1 end setup(); status(); G.redraw(true) end },
            { text = "Rules", callback = function() K.viewer("Ice Slide", "Tap on a side of the red puck (or swipe) to push it. It slides until it hits a rock or the edge — or stops on the star. Reach the star in as few moves as possible (par = best possible).") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_iceslide", is_doc_only = false }
