-- Flood It: change the top-left region's colour until the board is one colour. 20 levels.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.flood = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("flood")
    local level = st:readSetting("level", 1)
    local N, NC, grid, moves, limit, won, start
    local hist = {} -- grids before each move (Undo)
    local G

    local function setup()
        N = math.min(6 + math.floor((level - 1) / 2), 16)
        NC = math.min(4 + math.floor((level - 1) / 4), 6)
        grid = {}
        for i = 1, N * N do grid[i] = math.random(NC) end
        start = { unpack(grid) }
        moves, won, hist = 0, nil, {}
        limit = math.floor(N * NC / 3.2 + 3 - level * 0.15)
    end

    local function flood(c)
        local old = grid[1]
        if old == c then return false end
        local stack, seen = { 1 }, {}
        while #stack > 0 do
            local i = table.remove(stack)
            if not seen[i] and grid[i] == old then
                seen[i] = true
                grid[i] = c
                local r, col = math.floor((i - 1) / N), (i - 1) % N
                if r > 0 then stack[#stack + 1] = i - N end
                if r < N - 1 then stack[#stack + 1] = i + N end
                if col > 0 then stack[#stack + 1] = i - 1 end
                if col < N - 1 then stack[#stack + 1] = i + 1 end
            end
        end
        return true
    end
    local function allSame()
        for i = 2, N * N do if grid[i] ~= grid[1] then return false end end
        return true
    end
    local function status()
        if won == true then G.set(string.format("Level %d cleared in %d moves! Tap New", level, moves))
        elseif won == false then G.set(string.format("Out of moves (%d). Tap Retry", limit))
        else G.set(string.format("Level %d   Moves %d / %d", level, moves, limit)) end
    end
    local function pick(c)
        if won ~= nil then return end
        local before = { unpack(grid) }
        if not flood(c) then return end
        hist[#hist + 1] = before
        moves = moves + 1
        if allSame() then
            won = true
            level = level + 1
            st:saveSetting("level", level); st:flush()
        elseif moves >= limit then won = false end
        status(); G.redraw(won ~= nil)
    end

    local palette = { K.C.red, K.C.blue, K.C.green, K.C.yellow, K.C.purple, K.C.orange }
    local function paint(bb, x, y, w, h)
        local g = K.grid(w, h, N, N)
        for i = 1, N * N do
            local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
            local cx, cy = g.xy(r, c)
            K.fill(bb, x + cx, y + cy, g.cell, g.cell, palette[grid[i]])
        end
        K.border(bb, x + g.ox - 3, y + g.oy - 3, g.cell * N + 6, g.cell * N + 6, 3, K.BLACK)
    end
    local function tap(tx, ty)
        local g = K.grid(G.bw, G.bh, N, N)
        local r, c = g.hit(tx, ty)
        if r then pick(grid[(r - 1) * N + c]) end
    end
    setup()
    local colorRow = {}
    for i = 1, 6 do colorRow[i] = { text = " ", bg = palette[i], callback = function() if i <= NC then pick(i) end end } end
    G = K.game{
        keep = { app = "flood",
            get = function() if won ~= nil then return nil end return { g = grid, s = start, m = moves, lv = level } end,
            set = function(t)
                if t.lv ~= level or type(t.g) ~= "table" or #t.g ~= N * N or type(t.s) ~= "table" or #t.s ~= N * N then return false end
                grid, start, moves, hist, won = t.g, t.s, tonumber(t.m) or 0, {}, nil
            end },
        title = "Flood It", color = K.C.teal, square = true, paint = paint, tap = tap, on_close = on_close,
        rows = {
            colorRow,
            { { text = "New", callback = function() setup(); status(); G.redraw(true) end },
              { text = "↶ Undo", callback = function()
                  -- after a win the level has moved on: nothing to take back
                  if won == true or #hist == 0 then G.set("Nothing to undo."); return G.redraw() end
                  grid = table.remove(hist); moves = moves - 1; won = nil
                  status(); G.redraw() end },
              -- the same board again (a won level replays the board just cleared)
              { text = "Retry", callback = function()
                  if won == true then level = math.max(1, level - 1); st:saveSetting("level", level); st:flush() end
                  local same = start
                  setup(); grid = { unpack(same) }; start = same
                  status(); G.redraw(true) end },
              { text = "Level 1", callback = function() level = 1; st:saveSetting("level", 1); setup(); status(); G.redraw(true) end } },
        },
    }
    status()
    G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_flood", is_doc_only = false }
