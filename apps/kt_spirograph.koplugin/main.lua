-- Spirograph: Draw colourful hypotrochoid curves layer by layer and save them
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.spirograph = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local st = K.settings("spirograph")
    local p = st:readSetting("p") or { R = 120, r = 45, d = 80, col = 1 }
    local COLS = K.SEQ
    local G, pad
    local function gcd(a, b) while b ~= 0 do a, b = b, a % b end return a end
    local function draw()
        local c = pad.canvas
        local cx, cy = W / 2, H / 2
        local scale = math.min(W, H) / 2 / (p.R - p.r + p.d + 5)
        local turns = p.r / gcd(p.R, p.r)
        local steps = math.floor(turns * 360)
        local px, py
        for i = 0, steps do
            local t = i / 180 * math.pi
            local x = (p.R - p.r) * math.cos(t) + p.d * math.cos((p.R - p.r) / p.r * t)
            local y = (p.R - p.r) * math.sin(t) - p.d * math.sin((p.R - p.r) / p.r * t)
            x, y = cx + x * scale, cy + y * scale
            if px then K.line(c, px, py, x, y, 3, COLS[p.col]) end
            px, py = x, y
        end
    end
    local function status() G.set(string.format("R %d  r %d  d %d   colour %d", p.R, p.r, p.d, p.col)) st:saveSetting("p", p); st:flush() end
    pad = K.drawpad(W, H, K.WHITE, {})
    local function chg(k, dlt, mn, mx) return function() p[k] = K.clamp(p[k] + dlt, mn, mx); status() end end
    G = K.game{ title = "Spirograph", color = K.C.purple, board_widget = pad, on_close = on_close, rows = {
        { { text = "r −", callback = chg("r", -5, 5, 200) }, { text = "r +", callback = chg("r", 5, 5, 200) }, { text = "d −", callback = chg("d", -10, 0, 300) }, { text = "d +", callback = chg("d", 10, 0, 300) },
          { text = "Colour", callback = function() p.col = p.col % #COLS + 1; status() end } },
        { { text = "Draw ✎", bg = K.C.lpurple, callback = function() draw(); G.redraw() end },
          { text = "Random", callback = function() p.R = math.random(80, 200); p.r = math.random(10, p.R - 5); p.d = math.random(10, 200); p.col = math.random(#COLS); status(); draw(); G.redraw() end },
          { text = "Clear", callback = function() pad:clear(); G.redraw(true) end }, { text = "Save", callback = function() pad:save("spirograph") end } } } }
    status(); draw(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_spirograph", is_doc_only = false }
