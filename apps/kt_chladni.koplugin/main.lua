-- Chladni Patterns: Sand on a vibrating plate gathers on the still lines: explore the beautiful nodal patterns by mode
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chladni = function(on_close)
    local K = require("ktkit")
    local st = K.settings("chladni")
    local s = st:readSetting("s") or { n = 3, m = 5, pal = 1 }
    local PALS = { { "Sand on black", K.rgb(0x18, 0x18, 0x20), K.rgb(0xF0, 0xD8, 0x90) }, { "Blue plate", K.C.navy, K.WHITE }, { "Copper", K.rgb(0x60, 0x30, 0x18), K.rgb(0xFF, 0xB0, 0x60) } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        local P = PALS[s.pal]
        local S = math.min(w, h) - 40
        local ox, oy = x + (w - S) / 2, y + (h - S) / 2
        K.fill(bb, x, y, w, h, K.rgb(0xE0, 0xE0, 0xE6))
        K.fill(bb, ox, oy, S, S, P[2])
        local B = 3
        for py = 0, S - 1, B do
            for px = 0, S - 1, B do
                local u, v = px / S, py / S
                local val = math.cos(s.n * math.pi * u) * math.cos(s.m * math.pi * v) - math.cos(s.m * math.pi * u) * math.cos(s.n * math.pi * v)
                if math.abs(val) < 0.06 then K.fill(bb, ox + px, oy + py, B, B, P[3]) end
            end
        end
        K.border(bb, ox, oy, S, S, 4, K.DARK)
    end
    local function set(k, v) s[k] = v; save(); G.set(string.format("Mode (%d, %d)", s.n, s.m)); G.redraw(true) end
    G = K.game{ title = "Chladni Patterns", color = K.C.brown, paint = paint, on_close = on_close, rows = {
        { { text = "n −", callback = function() set("n", math.max(1, s.n - 1)) end }, { text = "n +", callback = function() set("n", math.min(12, s.n + 1)) end },
          { text = "m −", callback = function() set("m", math.max(1, s.m - 1)) end }, { text = "m +", callback = function() set("m", math.min(14, s.m + 1)) end } },
        { { text = "Colours", callback = function() set("pal", s.pal % #PALS + 1) end },
          { text = "Random", callback = function() K.seed(); local a = math.random(1, 9); local b = a + math.random(1, 5); s.n, s.m = a, b; save(); G.set(string.format("Mode (%d, %d)", s.n, s.m)); G.redraw(true) end } } } }
    G.set(string.format("Mode (%d, %d) · cos(nπx)cos(mπy) − cos(mπx)cos(nπy) = 0", s.n, s.m)); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_chladni", is_doc_only = false }
