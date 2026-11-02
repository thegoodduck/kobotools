-- Mandala Maker: Generate unique colourful symmetric mandalas; colour them or save
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.mandala = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(1)
    local S = math.min(L.bw, L.avail)
    local G, pad
    local function petal(c, cx, cy, a, r1, r2, wdt, colr)
        local pts = {}
        for i = 0, 12 do
            local t = i / 12
            local r = r1 + (r2 - r1) * t
            local wv = math.sin(t * math.pi) * wdt
            pts[#pts + 1] = cx + r * math.cos(a) - wv * math.sin(a); pts[#pts + 1] = cy + r * math.sin(a) + wv * math.cos(a)
        end
        for i = 12, 0, -1 do
            local t = i / 12
            local r = r1 + (r2 - r1) * t
            local wv = math.sin(t * math.pi) * wdt
            pts[#pts + 1] = cx + r * math.cos(a) + wv * math.sin(a); pts[#pts + 1] = cy + r * math.sin(a) - wv * math.cos(a)
        end
        K.poly(c, pts, colr)
    end
    local function make()
        local c = pad.canvas
        pad:clear(K.WHITE)
        local cx, cy, R = S / 2, S / 2, S / 2 - 10
        local pal = {}
        local base = math.random(#K.SEQ)
        for i = 1, 6 do pal[i] = (i % 2 == 0) and K.LSEQ[(base + i) % #K.LSEQ + 1] or K.SEQ[(base + i) % #K.SEQ + 1] end
        local rings = math.random(4, 7)
        for ring = rings, 1, -1 do
            local r2 = R * ring / rings
            local r1 = R * (ring - 1) / rings * 0.8
            local n = ({ 6, 8, 10, 12, 16, 24 })[math.random(6)]
            local colr = pal[(ring % #pal) + 1]
            local style = math.random(3)
            for k = 0, n - 1 do
                local a = k * 2 * math.pi / n + (ring % 2) * math.pi / n
                if style == 1 then petal(c, cx, cy, a, r1, r2, r2 * math.pi / n * 0.9, colr)
                elseif style == 2 then K.circle(c, cx + (r1 + r2) / 2 * math.cos(a), cy + (r1 + r2) / 2 * math.sin(a), (r2 - r1) / 2, colr); K.circle(c, cx + (r1 + r2) / 2 * math.cos(a), cy + (r1 + r2) / 2 * math.sin(a), (r2 - r1) / 2, K.BLACK, 3)
                else K.poly(c, { cx + r1 * math.cos(a - math.pi / n), cy + r1 * math.sin(a - math.pi / n), cx + r2 * math.cos(a), cy + r2 * math.sin(a), cx + r1 * math.cos(a + math.pi / n), cy + r1 * math.sin(a + math.pi / n) }, colr) end
            end
            K.ring(c, cx, cy, r2, K.BLACK, 3)
        end
        K.circle(c, cx, cy, R / rings * 0.6, pal[1])
        K.ring(c, cx, cy, R / rings * 0.6, K.BLACK, 3)
    end
    pad = K.drawpad(S, S, K.WHITE, { tap = function() make(); pad:refreshAll() end })
    G = K.game{ title = "Mandala Maker", color = K.C.purple, board_widget = pad, on_close = on_close, rows = {
        { { text = "New mandala", bg = K.C.lpurple, callback = function() make(); G.redraw() end }, { text = "Save PNG", callback = function() pad:save("mandala") end } } } }
    make(); G.set("Tap the mandala for a new one"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_mandala", is_doc_only = false }
