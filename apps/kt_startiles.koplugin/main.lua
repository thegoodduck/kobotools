-- Star Tiles: Islamic-style geometric tilings of eight-pointed stars and crosses in jewel colours
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.startiles = function(on_close)
    local K = require("ktkit")
    local st = K.settings("startiles")
    local s = st:readSetting("s") or { size = 140, pal = 1 }
    local PALS = { { K.C.navy, K.C.teal, K.C.yellow, K.WHITE }, { K.C.red, K.C.yellow, K.C.green, K.rgb(0xF6, 0xEC, 0xD8) }, { K.C.purple, K.C.pink, K.C.cyan, K.WHITE }, { K.C.brown, K.C.orange, K.C.lime, K.rgb(0xF4, 0xEE, 0xE0) } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function star(bb, cx, cy, r, col, inner)
        local p = {}
        for k = 0, 15 do local a = k * math.pi / 8; local rr = k % 2 == 0 and r or r * inner; p[#p + 1] = cx + rr * math.cos(a); p[#p + 1] = cy + rr * math.sin(a) end
        K.poly(bb, p, col)
    end
    local function paint(bb, x, y, w, h)
        local P = PALS[s.pal]
        K.fill(bb, x, y, w, h, P[4])
        local a = s.size
        local cols, rows = math.ceil(w / a) + 1, math.ceil(h / a) + 1
        for r = 0, rows do for c = 0, cols do
            local cx, cy = x + c * a, y + r * a
            if cx - a * 0.5 >= x - 2 and cx + a * 0.5 <= x + w + 2 and cy - a * 0.5 >= y - 2 and cy + a * 0.5 <= y + h + 2 then
                star(bb, cx, cy, a * 0.5, P[1], 0.62)
                star(bb, cx, cy, a * 0.36, P[2], 0.62)
                K.circle(bb, cx, cy, a * 0.12, P[3])
            end
            -- crosses in the gaps
            local gx, gy = cx + a / 2, cy + a / 2
            if gx - a * 0.25 >= x and gx + a * 0.25 <= x + w and gy - a * 0.25 >= y and gy + a * 0.25 <= y + h then
                local q = a * 0.2
                K.poly(bb, { gx - q, gy, gx, gy - q * 1.4, gx + q, gy, gx, gy + q * 1.4 }, P[3])
                K.poly(bb, { gx - q * 1.4, gy, gx, gy - q, gx + q * 1.4, gy, gx, gy + q }, P[3])
            end
        end end
    end
    G = K.game{ title = "Star Tiles", color = K.C.teal, paint = paint, on_close = on_close, rows = {
        { { text = "Bigger", callback = function() s.size = math.min(300, s.size + 30); save(); G.redraw(true) end },
          { text = "Smaller", callback = function() s.size = math.max(60, s.size - 30); save(); G.redraw(true) end },
          { text = "Colours", callback = function() s.pal = s.pal % #PALS + 1; save(); G.redraw(true) end } } } }
    G.set("Eight-pointed stars and crosses, as on tiled walls from Fez to Isfahan"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_startiles", is_doc_only = false }
