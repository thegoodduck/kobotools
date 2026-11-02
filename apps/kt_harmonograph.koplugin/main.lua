-- Harmonograph: Damped-pendulum drawings: elegant random curves in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.harmonograph = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(1)
    local W, H = L.bw, L.avail
    local G, pad
    local function make()
        local c = pad.canvas
        pad:clear(K.WHITE)
        local p = {}
        for i = 1, 4 do p[i] = { f = math.random(1, 4) + (math.random() - 0.5) * 0.04, ph = math.random() * math.pi * 2, d = 0.0015 + math.random() * 0.003, a = 1 } end
        local cx, cy, R = W / 2, H / 2, math.min(W, H) / 4.2
        local px, py
        local steps = 9000
        local base = math.random(#K.SEQ)
        for i = 0, steps do
            local t = i * 0.05
            local x = 0
            x = x + math.sin(t * p[1].f + p[1].ph) * math.exp(-p[1].d * t) + math.sin(t * p[2].f + p[2].ph) * math.exp(-p[2].d * t)
            local y = math.sin(t * p[3].f + p[3].ph) * math.exp(-p[3].d * t) + math.sin(t * p[4].f + p[4].ph) * math.exp(-p[4].d * t)
            x, y = cx + x * R, cy + y * R
            if px then K.line(c, px, py, x, y, 2, K.SEQ[(base + math.floor(i / steps * 4)) % #K.SEQ + 1]) end
            px, py = x, y
        end
    end
    pad = K.drawpad(W, H, K.WHITE, { tap = function() make(); pad:refreshAll() end })
    G = K.game{ title = "Harmonograph", color = K.C.teal, board_widget = pad, on_close = on_close, rows = {
        { { text = "New drawing", bg = K.C.lteal, callback = function() K.work("Swinging pendulums…", make, function() G.redraw(true) end) end }, { text = "Save PNG", callback = function() pad:save("harmonograph") end } } } }
    make(); G.set("Tap for a new drawing"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_harmonograph", is_doc_only = false }
