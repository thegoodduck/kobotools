-- Roll the Block: Tip a 1×1×2 block across floating tiles and drop it upright into the hole. Generated levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.rollblock = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("rollblock")
    local level = st:readSetting("level", 1)
    local W, H, tile, hole, start, blk, moves, best, G, won, fell
    -- block state: x, y, o  (o: 0 standing, 1 lying along x (x..x+1), 2 lying along y (y..y+1))
    local function cells(b)
        if b.o == 0 then return { { b.x, b.y } } elseif b.o == 1 then return { { b.x, b.y }, { b.x + 1, b.y } } end
        return { { b.x, b.y }, { b.x, b.y + 1 } }
    end
    local function roll(b, dx, dy)
        local x, y, o = b.x, b.y, b.o
        if o == 0 then
            if dx == 1 then return { x = x + 1, y = y, o = 1 } elseif dx == -1 then return { x = x - 2, y = y, o = 1 }
            elseif dy == 1 then return { x = x, y = y + 1, o = 2 } else return { x = x, y = y - 2, o = 2 } end
        elseif o == 1 then
            if dx == 1 then return { x = x + 2, y = y, o = 0 } elseif dx == -1 then return { x = x - 1, y = y, o = 0 }
            else return { x = x, y = y + dy, o = 1 } end
        else
            if dy == 1 then return { x = x, y = y + 2, o = 0 } elseif dy == -1 then return { x = x, y = y - 1, o = 0 }
            else return { x = x + dx, y = y, o = 2 } end
        end
    end
    local function onBoard(b)
        for _, c in ipairs(cells(b)) do if c[1] < 1 or c[1] > W or c[2] < 1 or c[2] > H or not tile[c[2]][c[1]] then return false end end
        return true
    end
    local function solve()
        local key = function(b) return b.x * 1000 + b.y * 10 + b.o end
        local seen, q, qi = { [key(start)] = 0 }, { start }, 1
        while qi <= #q do
            local b = q[qi]; qi = qi + 1
            local d = seen[key(b)]
            if b.o == 0 and b.x == hole[1] and b.y == hole[2] then return d end
            for _, m in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local nb = roll(b, m[1], m[2])
                if onBoard(nb) and not seen[key(nb)] then seen[key(nb)] = d + 1; q[#q + 1] = nb end
            end
        end
    end
    local function setup()
        W = math.min(14, 8 + math.floor(level / 2)); H = math.min(10, 6 + math.floor(level / 3))
        local minMoves = math.min(30, 6 + level * 2)
        local bestMap
        for _ = 1, 300 do
            tile = {}
            for y = 1, H do tile[y] = {} end
            -- random blobs of tiles
            local cx, cy = math.random(2, W - 1), math.random(2, H - 1)
            local count, target = 0, math.floor(W * H * (0.45 + math.random() * 0.15))
            for _ = 1, W * H * 6 do
                if count >= target then break end
                local x2, y2 = cx + math.random(-1, 1), cy + math.random(-1, 1)
                if x2 >= 1 and x2 <= W and y2 >= 1 and y2 <= H then
                    cx, cy = x2, y2
                    if not tile[cy][cx] then tile[cy][cx] = true; count = count + 1 end
                end
            end
            local cand = {}
            for y = 1, H do for x = 1, W do if tile[y][x] then cand[#cand + 1] = { x, y } end end end
            local s = cand[math.random(#cand)]
            local hh = cand[math.random(#cand)]
            start = { x = s[1], y = s[2], o = 0 }
            hole = hh
            if not (s[1] == hh[1] and s[2] == hh[2]) then
                local d = solve()
                if d and (not bestMap or d > bestMap.d) then
                    local copy = {}
                    for y = 1, H do copy[y] = {} for x = 1, W do copy[y][x] = tile[y][x] end end
                    bestMap = { tile = copy, start = start, hole = hole, d = d }
                end
                if d and d >= minMoves then break end
            end
        end
        tile, start, hole, best = bestMap.tile, bestMap.start, bestMap.hole, bestMap.d
        blk = { x = start.x, y = start.y, o = 0 }
        moves, won, fell = 0, false, false
    end
    local function status()
        if won then G.set("Level " .. level .. " · in the hole in " .. moves .. " moves (best possible " .. best .. ")! ★ Next ▶")
        elseif fell then G.set("The block fell off! Tap Undo or Restart.")
        else G.set("Level " .. level .. " · moves " .. moves .. " · can be done in " .. best) end
    end
    -- undo rolls (a fall too); a solved level stays solved
    local U = K.undo(function() return { blk = blk, moves = moves, fell = fell } end, 300,
        function(t) blk, moves, fell = t.blk, t.moves, t.fell end)
    local move
    move = U.wrap(function(dx, dy)
        if won or fell then return end
        local nb = roll(blk, dx, dy)
        moves = moves + 1
        blk = nb
        if not onBoard(nb) then fell = true
        elseif nb.o == 0 and nb.x == hole[1] and nb.y == hole[2] then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end)
    local function paint(bb, x, y, w, h)
        local cell = math.floor(math.min(w / W, h / H))
        local ox, oy = x + math.floor((w - cell * W) / 2), y + math.floor((h - cell * H) / 2)
        K.fill(bb, x, y, w, h, K.rgb(0x1C, 0x22, 0x38))
        for yy = 1, H do for xx = 1, W do
            if tile[yy][xx] then
                local cx, cy = ox + (xx - 1) * cell, oy + (yy - 1) * cell
                K.fill(bb, cx + 2, cy + 2, cell - 4, cell - 4, K.rgb(0xC8, 0xCC, 0xD8))
                K.fill(bb, cx + 2, cy + cell - 8, cell - 4, 6, K.rgb(0x80, 0x84, 0x98))
                if xx == hole[1] and yy == hole[2] then K.rrect(bb, cx + 8, cy + 8, cell - 16, cell - 16, K.BLACK, 6) end
            end
        end end
        local cs = cells(blk)
        local col = won and K.C.green or (fell and K.C.red or K.C.orange)
        if blk.o == 0 then
            local c = cs[1]
            local cx, cy = ox + (c[1] - 1) * cell, oy + (c[2] - 1) * cell
            K.rrect(bb, cx + 6, cy + 6, cell - 12, cell - 12, col, 8)
            K.border(bb, cx + 6, cy + 6, cell - 12, cell - 12, 4, K.rgb(0x90, 0x40, 0x00), 8)
            K.rrect(bb, cx + cell * 0.3, cy + cell * 0.3, cell * 0.4, cell * 0.4, K.C.yellow, 6)
        else
            local a, b = cs[1], cs[2]
            local x1, y1 = ox + (a[1] - 1) * cell, oy + (a[2] - 1) * cell
            local bw2 = (b[1] - a[1] + 1) * cell
            local bh2 = (b[2] - a[2] + 1) * cell
            K.rrect(bb, x1 + 6, y1 + 6, bw2 - 12, bh2 - 12, col, 8)
            K.border(bb, x1 + 6, y1 + 6, bw2 - 12, bh2 - 12, 4, K.rgb(0x90, 0x40, 0x00), 8)
        end
    end
    setup()
    G = K.game{ keep = { app = "rollblock",
        get = function() if won then return nil end return { level = level, W = W, H = H, tile = tile, hole = hole, start = start, blk = blk, moves = moves, best = best, fell = fell } end,
        set = function(t) if t.level ~= level or type(t.tile) ~= "table" or type(t.blk) ~= "table" or #t.tile ~= t.H then return false end W, H, tile, hole, start, blk, moves, best, won, fell = t.W, t.H, t.tile, t.hole, t.start, t.blk, t.moves or 0, t.best or best, false, t.fell == true end },
        title = "Roll the Block", color = K.C.orange, paint = paint, on_close = on_close,
        on_swipe = function(dir) if dir == "east" then move(1, 0) elseif dir == "west" then move(-1, 0) elseif dir == "north" then move(0, -1) elseif dir == "south" then move(0, 1) end end, rows = {
        { { text = "◀", callback = function() move(-1, 0) end }, { text = "▲", callback = function() move(0, -1) end }, { text = "▼", callback = function() move(0, 1) end }, { text = "▶", callback = function() move(1, 0) end } },
        { { text = "↶ Undo", callback = function()
              if won or not U.pop() then G.set(won and "Solved! Tap Next ▶" or "Nothing to undo"); return G.redraw() end
              status(); G.redraw() end },
          { text = "Restart", callback = function() blk = { x = start.x, y = start.y, o = 0 }; moves, won, fell = 0, false, false; U.reset(); status(); G.redraw() end },
          { text = "Next ▶", callback = function() if won then level = level + 1 end setup(); U.reset(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Roll the Block", "Roll the orange block with the arrow buttons. It is two squares tall: standing up it covers one tile, lying down it covers two.\n\nGet it to stand upright on the black hole. If any part of the block goes off the tiles, it falls and you restart.\n\nEvery level is generated and checked to be solvable; the status line shows the fewest moves possible.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_rollblock", is_doc_only = false }
