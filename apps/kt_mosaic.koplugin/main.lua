-- Star Mosaic: Islamic-style geometric star tilings generated in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.mosaic = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(1)
    local W, H = L.bw, L.avail
    local pts, size = 8, 150
    local G, pad
    local function star(c, cx, cy, R, n, col1, col2)
        local p = {}
        for i = 0, 2 * n - 1 do
            local r = (i % 2 == 0) and R or R * 0.55
            local a = i * math.pi / n + math.pi / (2 * n)
            p[#p + 1] = cx + r * math.cos(a); p[#p + 1] = cy + r * math.sin(a)
        end
        K.poly(c, p, col1)
        local q = {}
        for i = 0, n - 1 do local a = i * 2 * math.pi / n + math.pi / n; q[#q + 1] = cx + R * 0.45 * math.cos(a); q[#q + 1] = cy + R * 0.45 * math.sin(a) end
        K.poly(c, q, col2)
    end
    local function make()
        local c = pad.canvas
        local base = math.random(#K.SEQ)
        local bg, c1, c2, c3 = K.LSEQ[(base) % #K.LSEQ + 1], K.SEQ[(base) % #K.SEQ + 1], K.SEQ[(base + 3) % #K.SEQ + 1], K.WHITE
        pad:clear(bg)
        for gy = 0, math.ceil(H / size) do for gx = 0, math.ceil(W / size) do
            local cx, cy = gx * size, gy * size
            star(c, cx, cy, size * 0.5, pts, c1, c2)
            K.circle(c, cx + size / 2, cy + size / 2, size * 0.16, c3)
            K.circle(c, cx + size / 2, cy + size / 2, size * 0.08, c2)
        end end
        for gy = 0, math.ceil(H / size) do K.fill(c, 0, gy * size + size / 2 - 1, W, 2, K.BLACK) end
    end
    pad = K.drawpad(W, H, K.WHITE, { tap = function() make(); pad:refreshAll() end })
    G = K.game{ title = "Star Mosaic", color = K.C.teal, board_widget = pad, on_close = on_close, rows = {
        { { text = "Points", callback = function() pts = pts == 8 and 6 or (pts == 6 and 12 or (pts == 12 and 5 or 8)); make(); G.set(pts .. "-point stars"); G.redraw() end },
          { text = "Tile size", callback = function() size = size == 150 and 220 or (size == 220 and 100 or 150); make(); G.redraw() end },
          { text = "New colours", bg = K.C.lteal, callback = function() make(); G.redraw() end }, { text = "Save", callback = function() pad:save("mosaic") end } } } }
    make(); G.set(pts .. "-point stars — tap for new colours"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_mosaic", is_doc_only = false }
