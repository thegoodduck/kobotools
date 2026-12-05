-- Shikaku: Divide the grid into rectangles: each holds one number equal to its area. Levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.shikaku = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("shikaku")
    local level = st:readSetting("level", 1)
    local N, clues, rects, corner, G
    local function setup()
        N = math.min(10, 4 + math.floor((level + 1) / 2))
        -- random rectangle partition by recursive splitting
        local parts = {}
        local function split(r, c, h, w)
            local area = h * w
            if area <= 2 or (area <= 9 and math.random() < 0.45) or (h == 1 and w == 1) then parts[#parts + 1] = { r, c, h, w } return end
            if (w > h or (w == h and math.random(2) == 1)) and w > 1 then
                local cut = math.random(1, w - 1); split(r, c, h, cut); split(r, c + cut, h, w - cut)
            elseif h > 1 then
                local cut = math.random(1, h - 1); split(r, c, cut, w); split(r + cut, c, h - cut, w)
            else parts[#parts + 1] = { r, c, h, w } end
        end
        split(1, 1, N, N)
        clues = {}
        for _, p in ipairs(parts) do
            local rr, cc = p[1] + math.random(0, p[3] - 1), p[2] + math.random(0, p[4] - 1)
            clues[rr * 100 + cc] = p[3] * p[4]
        end
        rects, corner = {}, nil
    end
    local function owner(r, c) for i, q in ipairs(rects) do if r >= q[1] and r < q[1] + q[3] and c >= q[2] and c < q[2] + q[4] then return i end end end
    local function solved()
        for r = 1, N do for c = 1, N do if not owner(r, c) then return false end end end
        for _, q in ipairs(rects) do
            local n, val = 0, nil
            for r = q[1], q[1] + q[3] - 1 do for c = q[2], q[2] + q[4] - 1 do if clues[r * 100 + c] then n = n + 1; val = clues[r * 100 + c] end end end
            if n ~= 1 or val ~= q[3] * q[4] then return false end
        end
        return true
    end
    local function status() G.set(solved() and ("Level " .. level .. " solved! → Next") or (corner and "Now tap the opposite corner" or ("Level " .. level .. " — tap two corners to draw a rectangle"))) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        K.fill(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, K.WHITE)
        for i, q in ipairs(rects) do
            local ax, ay = gr.xy(q[1], q[2])
            K.rbox(bb, x + ax + 4, y + ay + 4, gr.cell * q[4] - 8, gr.cell * q[3] - 8, K.LSEQ[(i - 1) % #K.LSEQ + 1], K.SEQ[(i - 1) % #K.SEQ + 1], 3, 12)
        end
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            K.border(bb, x + ax, y + ay, gr.cell, gr.cell, 1, K.LIGHT)
            if clues[r * 100 + c] then K.drawText(bb, clues[r * 100 + c], math.floor(gr.cell * 0.5), x + ax, y + ay, gr.cell, gr.cell, K.BLACK, true) end
            if corner and corner[1] == r and corner[2] == c then K.ring(bb, x + ax + gr.cell / 2, y + ay + gr.cell / 2, gr.cell * 0.4, K.C.red, 5) end
        end end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if not corner then
            local o = owner(r, c)
            if o then table.remove(rects, o); status(); G.redraw(); return end
            corner = { r, c }
        else
            local r1, r2, c1, c2 = math.min(corner[1], r), math.max(corner[1], r), math.min(corner[2], c), math.max(corner[2], c)
            corner = nil
            for rr = r1, r2 do for cc = c1, c2 do if owner(rr, cc) then G.set("Overlaps another rectangle"); G.redraw(); return end end end
            rects[#rects + 1] = { r1, c1, r2 - r1 + 1, c2 - c1 + 1 }
            if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        end
        status(); G.redraw(solved())
    end
    setup()
    local U = K.undo(function() return { rects } end)
    G = K.game{ keep = { app = "shikaku",
        get = function() if solved() then return nil end return { level = level, N = N, clues = clues, rects = rects } end,
        set = function(t) if t.level ~= level or type(t.clues) ~= "table" or type(t.rects) ~= "table" then return false end N, clues, rects, corner = t.N, t.clues, t.rects, nil end },
        title = "Shikaku", color = K.C.orange, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for i = #rects, 1, -1 do rects[i] = nil end corner = nil; status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if U.pop() then corner = nil; status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Shikaku", "Split the whole grid into rectangles. Each rectangle contains exactly one number, and that number equals its area (cells). Tap one corner then the opposite corner to draw a rectangle; tap a rectangle to remove it.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_shikaku", is_doc_only = false }
