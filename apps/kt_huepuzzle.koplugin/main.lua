-- Hue Puzzle: Restore a beautiful colour gradient by swapping tiles; dotted tiles are fixed. Bigger grids each level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.huepuzzle = function(on_close)
    local K = require("ktkit")
    local seed = K.seed()
    local st = K.settings("huepuzzle")
    local level = st:readSetting("level", 1)
    local W, H, pos, fixed, cols, sel, moves, G, won
    local CORNERS = {
        { { 230, 40, 60 }, { 250, 200, 40 }, { 40, 80, 200 }, { 40, 180, 120 } },
        { { 120, 40, 160 }, { 250, 120, 160 }, { 20, 140, 180 }, { 240, 230, 120 } },
        { { 250, 120, 30 }, { 250, 240, 200 }, { 120, 20, 60 }, { 60, 120, 200 } },
        { { 30, 170, 90 }, { 230, 230, 60 }, { 20, 40, 120 }, { 230, 60, 130 } },
    }
    local function setup()
        W = math.min(7, 3 + math.floor((level + 1) / 2)); H = math.min(9, W + 1)
        local C = CORNERS[(level - 1) % #CORNERS + 1]
        cols, fixed, pos = {}, {}, {}
        for r = 1, H do for c = 1, W do
            local u, v = (c - 1) / (W - 1), (r - 1) / (H - 1)
            local col = {}
            for k = 1, 3 do col[k] = math.floor(C[1][k] * (1 - u) * (1 - v) + C[2][k] * u * (1 - v) + C[3][k] * (1 - u) * v + C[4][k] * u * v) end
            local i = (r - 1) * W + c
            cols[i] = K.rgb(col[1], col[2], col[3])
            local corner = (r == 1 or r == H) and (c == 1 or c == W)
            local edge = r == 1 or r == H or c == 1 or c == W
            fixed[i] = corner or (level <= 3 and edge) or (level <= 6 and edge and (r + c) % 2 == 0)
            pos[i] = i
        end end
        -- shuffle the free tiles
        local free = {}
        for i = 1, W * H do if not fixed[i] then free[#free + 1] = i end end
        local vals = {}
        for k, i in ipairs(free) do vals[k] = i end
        K.shuffle(vals)
        for k, i in ipairs(free) do pos[i] = vals[k] end
        sel, moves, won = nil, 0, false
    end
    local function solved() for i = 1, W * H do if pos[i] ~= i then return false end end return true end
    local function status()
        local right = 0
        for i = 1, W * H do if pos[i] == i and not fixed[i] then right = right + 1 end end
        local free = 0
        for i = 1, W * H do if not fixed[i] then free = free + 1 end end
        G.set(won and ("Level " .. level .. " restored in " .. moves .. " swaps! ★ Next ▶") or string.format("Level %d · %d×%d · %d swaps · %d/%d tiles home", level, W, H, moves, right, free))
    end
    local function geom(w, h) local cell = math.floor(math.min(w / W, h / H)); return cell, math.floor((w - cell * W) / 2), math.floor((h - cell * H) / 2) end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        for r = 1, H do for c = 1, W do
            local i = (r - 1) * W + c
            local px, py = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            local gap = won and 0 or 3
            K.fill(bb, px + gap, py + gap, cell - 2 * gap, cell - 2 * gap, cols[pos[i]])
            if fixed[i] and not won then K.circle(bb, px + cell / 2, py + cell / 2, 6, K.BLACK) end
            if sel == i then K.border(bb, px + 4, py + 4, cell - 8, cell - 8, 6, K.WHITE); K.border(bb, px + 10, py + 10, cell - 20, cell - 20, 3, K.BLACK) end
        end end
    end
    local function tap(tx, ty)
        if won then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > H or c < 1 or c > W then return end
        local i = (r - 1) * W + c
        if fixed[i] then return end
        if not sel then sel = i
        elseif sel == i then sel = nil
        else
            pos[sel], pos[i] = pos[i], pos[sel]; sel = nil; moves = moves + 1
            if solved() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        end
        status(); G.redraw(won)
    end
    seed = K.seed(); setup()
    G = K.game{ keep = { app = "huepuzzle",
        get = function() if won then return nil end return { p = pos, m = moves, lv = level } end,
        set = function(t) if t.lv ~= level or type(t.p) ~= "table" or #t.p ~= W * H then return false end for i = 1, W * H do if fixed[i] and t.p[i] ~= i then return false end end pos, moves, sel, won = t.p, tonumber(t.m) or 0, nil, false end },
        title = "Hue Puzzle", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() if won then level = level + 1 end seed = K.seed(); setup(); status(); G.redraw(true) end },
          { text = "Restart", callback = function() K.seed(seed); setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Hue Puzzle", "The tiles form a smooth colour gradient between four corner colours — but the free tiles have been shuffled.\n\nTap one tile, then another, to swap them. Tiles with a black dot are fixed in place and help you get your bearings.\n\nEvery level the grid grows and fewer tiles are fixed. Best with the screen in good light.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_huepuzzle", is_doc_only = false }
