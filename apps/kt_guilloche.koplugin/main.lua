-- Guilloche: Intricate banknote-style rosettes from overlapping parametric curves, in up to three colours
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.guilloche = function(on_close)
    local K = require("ktkit")
    local st = K.settings("guilloche")
    local s = st:readSetting("s") or { a = 7, b = 3, c = 0.35, layers = 3, pal = 1 }
    local PALS = { { "Banknote", { K.C.green, K.C.teal, K.C.navy } }, { "Royal", { K.C.purple, K.C.blue, K.C.red } }, { "Gold", { K.C.orange, K.C.brown, K.C.yellow } }, { "Ink", { K.BLACK, K.DARK, K.GRAY } } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xFB, 0xF8, 0xEE))
        local cx, cy = x + w / 2, y + h / 2
        local R = math.min(w, h) / 2 - 30
        for L = 1, s.layers do
            local col = PALS[s.pal][2][(L - 1) % 3 + 1]
            local scale = 1 - (L - 1) * 0.22
            local px, py
            local steps = 2400
            for i = 0, steps do
                local t = i / steps * 2 * math.pi * s.b
                local r = R * scale * (1 - s.c + s.c * math.cos(s.a * t / s.b)) * (0.85 + 0.15 * math.cos((s.a + L) * t))
                local qx, qy = cx + r * math.cos(t), cy + r * math.sin(t)
                if px then K.line(bb, px, py, qx, qy, 2, col) end
                px, py = qx, qy
            end
        end
    end
    local function set(k, v) s[k] = v; save(); G.set(string.format("petals %d · loops %d · depth %s · layers %d", s.a, s.b, K.fmt(s.c, 2), s.layers)); G.redraw(true) end
    G = K.game{ title = "Guilloche", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Petals −", callback = function() set("a", math.max(2, s.a - 1)) end }, { text = "Petals +", callback = function() set("a", math.min(40, s.a + 1)) end },
          { text = "Loops −", callback = function() set("b", math.max(1, s.b - 1)) end }, { text = "Loops +", callback = function() set("b", math.min(15, s.b + 1)) end } },
        { { text = "Depth", callback = function() set("c", s.c >= 0.6 and 0.1 or s.c + 0.1) end }, { text = "Layers", callback = function() set("layers", s.layers % 4 + 1) end },
          { text = "Colours", callback = function() set("pal", s.pal % #PALS + 1) end },
          { text = "Random", callback = function() K.seed(); s.a, s.b, s.c, s.layers = math.random(3, 30), math.random(2, 11), 0.1 + math.random() * 0.5, math.random(1, 4); set("pal", math.random(#PALS)) end } } } }
    G.set("Like the fine engraving on banknotes and watch dials"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_guilloche", is_doc_only = false }
