-- Spin Art: Drop paint on a spinning card: each tap flings a colour spiral outwards, like the fairground classic
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.spinart = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("spinart")
    local drops = st:readSetting("drops") or {}
    local col = 1
    local G
    local COLS = { K.C.red, K.C.orange, K.C.yellow, K.C.green, K.C.blue, K.C.purple, K.C.pink, K.C.teal, K.BLACK }
    local function save() st:saveSetting("drops", drops); st:flush() end
    local function paint(bb, x, y, w, h)
        local cx, cy = x + w / 2, y + h / 2
        local R = math.min(w, h) / 2 - 20
        K.fill(bb, x, y, w, h, K.rgb(0x40, 0x40, 0x48))
        K.circle(bb, cx, cy, R, K.WHITE)
        for _, d in ipairs(drops) do
            math.randomseed(d.seed)
            local c = COLS[d.c]
            local r0 = math.sqrt(d.x * d.x + d.y * d.y)
            local a0 = math.atan2(d.y, d.x)
            K.circle(bb, cx + d.x, cy + d.y, 26, c)
            for arm = 1, 9 do
                local a = a0 + (math.random() - 0.5) * 1.2
                local r = r0
                local th = 14
                while r < R - 4 and th > 1 do
                    local px, py = cx + r * math.cos(a), cy + r * math.sin(a)
                    r = r + 3
                    a = a + d.dir * (0.03 + math.random() * 0.015)
                    th = th * 0.993
                    K.circle(bb, px, py, th / 2, c)
                end
            end
        end
        K.seed()
        K.ring(bb, cx, cy, R, K.DARK, 4)
    end
    local function tap(tx, ty)
        local cx, cy = G.bw / 2, G.bh / 2
        local dx, dy = tx - cx, ty - cy
        if dx * dx + dy * dy > (math.min(G.bw, G.bh) / 2 - 30) ^ 2 then return end
        drops[#drops + 1] = { x = dx, y = dy, c = col, seed = math.random(1, 1e6), dir = st:readSetting("dir", 1) }
        save(); G.redraw()
    end
    G = K.game{ title = "Spin Art", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Colour ▶", callback = function() col = col % #COLS + 1; G.set("Next paint: colour " .. col) end },
          { text = "Spin ↻/↺", callback = function() local d = -st:readSetting("dir", 1); st:saveSetting("dir", d); st:flush(); G.set(d > 0 and "Spinning clockwise" or "Spinning anticlockwise") end },
          { text = "Undo", callback = function() table.remove(drops); save(); G.redraw() end },
          { text = "New card", callback = function() drops = {}; save(); G.redraw(true) end } } } }
    G.set("Tap the card to drop paint"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_spinart", is_doc_only = false }
