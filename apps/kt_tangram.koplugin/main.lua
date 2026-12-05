-- Tangram: Rotate and place the seven colour tans to recreate silhouettes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.tangram = function(on_close)
    local K = require("ktkit")
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    -- unit: square of side 4. pieces as polygons in unit coords
    local BASE = {
        { { 0, 0 }, { 4, 0 }, { 2, 2 } },          -- large triangle
        { { 0, 0 }, { 2, 2 }, { 0, 4 } },          -- large triangle
        { { 4, 2 }, { 4, 4 }, { 2, 4 } },          -- medium triangle
        { { 4, 0 }, { 4, 2 }, { 3, 1 } },          -- small triangle
        { { 2, 2 }, { 3, 3 }, { 1, 3 } },          -- small triangle
        { { 2, 2 }, { 3, 1 }, { 4, 2 }, { 3, 3 } }, -- square
        { { 0, 4 }, { 1, 3 }, { 3, 3 }, { 2, 4 } }, -- parallelogram
    }
    local pieces, sel, G
    local SC = math.floor(math.min(W, H) / 9)
    local function reset()
        pieces = {}
        -- x, y are each piece's centre (see world); laid out around the target square without overlaps,
        -- the right-hand ones anchored to the board's width
        local Wu = W / SC
        local AT = { { Wu - 2.4, 1.0 }, { Wu - 3.6, 5.0 }, { Wu - 0.85, 4.3 }, { Wu - 0.6, 6.8 },
            { 2.0, 6.0 }, { 4.0, 7.8 }, { 1.6, 8.0 } }
        for i, p in ipairs(BASE) do pieces[i] = { poly = p, x = AT[i][1], y = AT[i][2], rot = 0, flip = false } end
        sel = nil
    end
    local function world(pc)
        local cx, cy = 0, 0
        for _, v in ipairs(pc.poly) do cx = cx + v[1]; cy = cy + v[2] end
        cx, cy = cx / #pc.poly, cy / #pc.poly
        local out = {}
        local a = math.rad(pc.rot)
        for _, v in ipairs(pc.poly) do
            local dx, dy = v[1] - cx, v[2] - cy
            if pc.flip then dx = -dx end
            local rx, ry = dx * math.cos(a) - dy * math.sin(a), dx * math.sin(a) + dy * math.cos(a)
            out[#out + 1] = (pc.x + rx) * SC; out[#out + 1] = (pc.y + ry) * SC
        end
        return out
    end
    local function paint(bb, x, y, w, h)
        -- target silhouette: the square outline
        K.border(bb, x + SC * 0.3, y + SC * 0.3, SC * 4, SC * 4, 3, K.GRAY)
        K.drawTextL(bb, "Make a square here ↑, or any shape you like", 24, x + SC * 0.3, y + SC * 4.4, K.DARK)
        for i, pc in ipairs(pieces) do
            local p = world(pc)
            for k = 1, #p, 2 do p[k] = p[k] + x; p[k + 1] = p[k + 1] + y end
            K.poly(bb, p, K.SEQ[i])
            if sel == i then for k = 1, #p, 2 do K.circle(bb, p[k], p[k + 1], 8, K.BLACK) end end
        end
    end
    local function inside(p, px, py)
        local c = false
        local n = #p / 2
        for i = 1, n do
            local j = i % n + 1
            local xi, yi, xj, yj = p[2 * i - 1], p[2 * i], p[2 * j - 1], p[2 * j]
            if ((yi > py) ~= (yj > py)) and (px < (xj - xi) * (py - yi) / (yj - yi) + xi) then c = not c end
        end
        return c
    end
    local function tap(tx, ty)
        for i = #pieces, 1, -1 do if inside(world(pieces[i]), tx, ty) then sel = i; G.set("Piece " .. i .. " selected — tap empty space to move it there"); G.redraw(); return end end
        if sel then pieces[sel].x = tx / SC; pieces[sel].y = ty / SC; G.redraw() end
    end
    reset()
    G = K.game{ title = "Tangram", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Rotate 45°", callback = function() if sel then pieces[sel].rot = (pieces[sel].rot + 45) % 360; G.redraw() end end },
          { text = "Flip", callback = function() if sel then pieces[sel].flip = not pieces[sel].flip; G.redraw() end end },
          { text = "Nudge ←", callback = function() if sel then pieces[sel].x = pieces[sel].x - 0.25; G.redraw() end end },
          { text = "Nudge →", callback = function() if sel then pieces[sel].x = pieces[sel].x + 0.25; G.redraw() end end } },
        { { text = "Nudge ↑", callback = function() if sel then pieces[sel].y = pieces[sel].y - 0.25; G.redraw() end end },
          { text = "Nudge ↓", callback = function() if sel then pieces[sel].y = pieces[sel].y + 0.25; G.redraw() end end },
          { text = "Reset", callback = function() reset(); G.redraw(true) end },
          { text = "Ideas", callback = function() K.viewer("Tangram shapes to try", "• The square (all 7 pieces)\n• A cat sitting\n• A running man\n• A swan\n• A house with a roof\n• A boat with a sail\n• A rabbit\n• A fish\n\nRules: use all seven pieces, they must touch but not overlap.") end } } } }
    G.set("Tap a piece to select it, tap empty space to move it"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_tangram", is_doc_only = false }
