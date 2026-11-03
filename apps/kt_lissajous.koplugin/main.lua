-- Lissajous: Draw Lissajous and rose curves with adjustable ratios, layered in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lissajous = function(on_close)
    local K = require("ktkit")
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local a, b, delta, mode, col = 3, 2, 90, 1, 1
    local G, pad
    local function draw()
        local c = pad.canvas
        local R = math.min(W, H) / 2 - 20
        local cx, cy = W / 2, H / 2
        local px, py
        for i = 0, 3600 do
            local t = i / 3600 * 2 * math.pi * (mode == 1 and 1 or b)
            local x, y
            if mode == 1 then x, y = math.sin(a * t + math.rad(delta)), math.sin(b * t)
            else local r = math.cos(a / b * t); x, y = r * math.cos(t), r * math.sin(t) end
            x, y = cx + x * R, cy + y * R
            if px then K.line(c, px, py, x, y, 3, K.SEQ[col]) end
            px, py = x, y
        end
    end
    pad = K.drawpad(W, H, K.WHITE, {})
    local function status() G.set(string.format("%s   a=%d  b=%d  %s", mode == 1 and "Lissajous" or "Rose", a, b, mode == 1 and ("phase " .. delta .. "°") or "")) end
    local function chg(k, d) return function() if k == "a" then a = K.clamp(a + d, 1, 12) elseif k == "b" then b = K.clamp(b + d, 1, 12) else delta = (delta + d) % 360 end status() end end
    G = K.game{ title = "Lissajous", color = K.C.pink, board_widget = pad, on_close = on_close, rows = {
        { { text = "a −", callback = chg("a", -1) }, { text = "a +", callback = chg("a", 1) }, { text = "b −", callback = chg("b", -1) }, { text = "b +", callback = chg("b", 1) }, { text = "Phase", callback = chg("d", 15) } },
        { { text = "Draw ✎", bg = K.C.lpink, callback = function() draw(); col = col % #K.SEQ + 1; G.redraw() end }, { text = "Mode", callback = function() mode = 3 - mode; status() end },
          { text = "Clear", callback = function() pad:clear(); G.redraw(true) end }, { text = "Save", callback = function() pad:save("lissajous") end } } } }
    status(); draw(); col = 2; G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lissajous", is_doc_only = false }
