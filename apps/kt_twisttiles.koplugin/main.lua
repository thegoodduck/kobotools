-- Twist Tiles: Rotate the scrambled tiles to restore a colourful picture. More tiles every level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.twisttiles = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("twisttiles")
    local level = st:readSetting("level", 1)
    local N, rot, pic, moves, G, won, peek
    local PICS = {
        function(u, v) -- rings and rays
            local dx, dy = u - 0.5, v - 0.5
            local r = math.sqrt(dx * dx + dy * dy)
            local a = math.atan2(dy, dx)
            local band = math.floor(r * 9)
            local ray = math.floor((a + math.pi) / (math.pi / 6)) % 2
            local P = { { 230, 40, 40 }, { 245, 150, 20 }, { 245, 215, 30 }, { 40, 170, 60 }, { 30, 120, 210 }, { 130, 50, 190 } }
            local c = P[(band + ray) % #P + 1]
            return c[1], c[2], c[3]
        end,
        function(u, v) -- sunset landscape
            if (u - 0.7) ^ 2 + (v - 0.35) ^ 2 < 0.012 then return 250, 220, 60 end
            local hill = 0.62 + 0.08 * math.sin(u * 9) + 0.04 * math.sin(u * 23)
            if v > hill + 0.15 then return 30, 90, 170 end
            if v > hill then return 40 + math.floor(u * 60), 140, 60 end
            local t = v / hill
            return math.floor(90 + 160 * t), math.floor(40 + 90 * t), math.floor(140 - 80 * t)
        end,
        function(u, v) -- checker gradient with diagonal
            local cx, cy = math.floor(u * 6), math.floor(v * 6)
            local base = (cx + cy) % 2 == 0
            if math.abs(u - v) < 0.05 then return 20, 20, 20 end
            if base then return math.floor(255 * u), 80, math.floor(255 * (1 - v)) end
            return 250, math.floor(200 * v + 40), 120
        end,
        function(u, v) -- flower
            local dx, dy = u - 0.5, v - 0.45
            local r = math.sqrt(dx * dx + dy * dy)
            local a = math.atan2(dy, dx)
            if r < 0.09 then return 250, 200, 30 end
            if r < 0.3 + 0.08 * math.cos(a * 5) then return 230, 60 + math.floor(r * 300), 120 end
            if math.abs(u - 0.5) < 0.03 and v > 0.5 then return 40, 140, 50 end
            return 170, 220, math.floor(200 + 50 * v)
        end,
    }
    local function setup()
        N = math.min(8, 2 + math.ceil(level / 2))
        pic = PICS[({ 2, 4, 3, 1 })[(level - 1) % #PICS + 1]]
        rot = {}
        for r = 1, N do rot[r] = {} for c = 1, N do rot[r][c] = math.random(0, 3) end end
        rot[1][1] = rot[1][1] == 0 and 1 or rot[1][1]
        moves, won = 0, false
    end
    local function solved() for r = 1, N do for c = 1, N do if rot[r][c] ~= 0 then return false end end end return true end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        local cell = gr.cell
        local B = math.max(4, math.floor(cell / 24))
        local cache = {}
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local k = peek and 0 or rot[r][c]
            for j = 0, cell - 1, B do
                local i = 0
                while i < cell do
                    -- sample the source point of this (rotated) block
                    local lu, lv = (i + B / 2) / cell, (j + B / 2) / cell
                    local su, sv
                    if k == 0 then su, sv = lu, lv elseif k == 1 then su, sv = lv, 1 - lu elseif k == 2 then su, sv = 1 - lu, 1 - lv else su, sv = 1 - lv, lu end
                    local R, Gc, Bc = pic(((c - 1) + su) / N, ((r - 1) + sv) / N)
                    local key = R * 65536 + Gc * 256 + Bc
                    local col = cache[key]
                    if not col then col = K.rgb(R, Gc, Bc); cache[key] = col end
                    K.fill(bb, ax + i, ay + j, math.min(B, cell - i), math.min(B, cell - j), col)
                    i = i + B
                end
            end
            if not won and not peek then K.border(bb, ax, ay, cell, cell, 2, K.WHITE) end
        end end
        K.border(bb, x + gr.ox - 3, y + gr.oy - 3, cell * N + 6, cell * N + 6, 3, K.BLACK)
    end
    local function status() G.set(won and ("Level " .. level .. " restored in " .. moves .. " turns! ★ Next ▶") or ("Level " .. level .. " · " .. N .. "×" .. N .. " · " .. moves .. " turns · tap a tile to rotate")) end
    local function tap(tx, ty)
        if peek then peek = false; status(); G.redraw(); return end
        if won then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        rot[r][c] = (rot[r][c] + 1) % 4
        moves = moves + 1
        if solved() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    setup()
    local U = K.undo(function() return { rot = rot, moves = moves, won = won } end, 300, function(t) rot, moves, won = t.rot, t.moves, t.won end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup) -- new level: fresh history
    G = K.game{ keep = { app = "twisttiles",
        get = function() if won then return nil end return { level = level, N = N, rot = rot, moves = moves } end,
        set = function(t) if t.level ~= level or type(t.rot) ~= "table" or #t.rot ~= t.N then return false end N, rot, moves, won = t.N, t.rot, t.moves or 0, false end },
        title = "Twist Tiles", color = K.C.orange, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "Next ▶", callback = function() if won then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Peek", callback = function() if won then return end peek = true; G.set("That's the picture — tap anywhere on it to continue"); G.root:refresh(true) end },
          { text = "Rules", callback = function() K.viewer("Twist Tiles", "The picture has been cut into squares and each square turned. Tap a square to rotate it a quarter turn clockwise until the whole picture is restored.\n\nPeek shows the finished picture for a moment. Every level adds more tiles (up to 8×8) and cycles through four pictures.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_twisttiles", is_doc_only = false }
