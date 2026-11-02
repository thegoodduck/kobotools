-- Pattern Maker: Generative tile patterns: Truchet arcs, triangles, mazes and weaves
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.truchet = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(1)
    local W, H = L.bw, L.avail
    local STYLES = { "Arcs", "Triangles", "Maze", "Circles", "Weave" }
    local style, size = 1, 72
    local G, pad
    local function arc(c, cx, cy, r, a0, a1, t, col)
        local px, py
        for i = 0, 16 do
            local a = a0 + (a1 - a0) * i / 16
            local x, y = cx + r * math.cos(a), cy + r * math.sin(a)
            if px then K.line(c, px, py, x, y, t, col) end
            px, py = x, y
        end
    end
    local function make()
        local c = pad.canvas
        local base = math.random(#K.SEQ)
        local c1, c2 = K.SEQ[base], K.LSEQ[(base + 2) % #K.LSEQ + 1]
        pad:clear(c2)
        for y = 0, math.ceil(H / size) - 1 do for x = 0, math.ceil(W / size) - 1 do
            local X, Y, s = x * size, y * size, size
            local flip = math.random(2) == 1
            if style == 1 then
                if flip then arc(c, X, Y, s / 2, 0, math.pi / 2, 8, c1); arc(c, X + s, Y + s, s / 2, math.pi, math.pi * 1.5, 8, c1)
                else arc(c, X + s, Y, s / 2, math.pi / 2, math.pi, 8, c1); arc(c, X, Y + s, s / 2, -math.pi / 2, 0, 8, c1) end
            elseif style == 2 then
                local k = math.random(4)
                local pts = ({ { X, Y, X + s, Y, X, Y + s }, { X + s, Y, X + s, Y + s, X, Y }, { X + s, Y + s, X, Y + s, X + s, Y }, { X, Y + s, X, Y, X + s, Y + s } })[k]
                K.poly(c, pts, (x + y) % 2 == 0 and c1 or K.SEQ[(base + 4) % #K.SEQ + 1])
            elseif style == 3 then
                if flip then K.line(c, X, Y, X + s, Y + s, 8, c1) else K.line(c, X + s, Y, X, Y + s, 8, c1) end
            elseif style == 4 then
                K.circle(c, X + s / 2, Y + s / 2, math.random(s / 6, s / 2 - 2), K.SEQ[math.random(#K.SEQ)])
            else
                if (x + y) % 2 == 0 then for k = 1, 3 do K.fill(c, X, Y + k * s / 4 - 5, s, 10, c1) end
                else for k = 1, 3 do K.fill(c, X + k * s / 4 - 5, Y, 10, s, K.SEQ[(base + 1) % #K.SEQ + 1]) end end
            end
        end end
    end
    pad = K.drawpad(W, H, K.WHITE, { tap = function() make(); pad:refreshAll() end })
    G = K.game{ title = "Pattern Maker", color = K.C.blue, board_widget = pad, on_close = on_close, rows = {
        { { text = "Style", callback = function() style = style % #STYLES + 1; make(); G.set(STYLES[style]); G.redraw() end },
          { text = "Tile size", callback = function() size = size == 72 and 120 or (size == 120 and 40 or 72); make(); G.redraw() end },
          { text = "New", bg = K.C.lblue, callback = function() make(); G.redraw() end }, { text = "Save", callback = function() pad:save("pattern") end } } } }
    make(); G.set(STYLES[style] .. " — tap for a new pattern"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_truchet", is_doc_only = false }
