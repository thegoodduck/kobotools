-- Odd Shade Out: Spot the one tile that's a slightly different colour. Shades get closer and grids bigger every level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.oddshade = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("oddshade")
    local best = st:readSetting("best", 0)
    local level, lives, N, odd, base, oddc, G, over
    local function hsv(h, s, v)
        local i = math.floor(h * 6) % 6
        local f = h * 6 - math.floor(h * 6)
        local p, q, t = v * (1 - s), v * (1 - f * s), v * (1 - (1 - f) * s)
        local r, g, b = ({ { v, t, p }, { q, v, p }, { p, v, t }, { p, q, v }, { t, p, v }, { v, p, q } })[i + 1][1], ({ { v, t, p }, { q, v, p }, { p, v, t }, { p, q, v }, { t, p, v }, { v, p, q } })[i + 1][2], ({ { v, t, p }, { q, v, p }, { p, v, t }, { p, q, v }, { t, p, v }, { v, p, q } })[i + 1][3]
        return math.floor(r * 255), math.floor(g * 255), math.floor(b * 255)
    end
    local function round()
        N = math.min(8, 2 + math.ceil(level / 3))
        odd = math.random(N * N)
        local hh, ss, vv = math.random(), 0.55 + math.random() * 0.4, 0.55 + math.random() * 0.35
        local delta = math.max(0.04, 0.32 - level * 0.018)
        base = K.rgb(hsv(hh, ss, vv))
        local v2 = vv + (vv > 0.7 and -delta or delta)
        oddc = K.rgb(hsv(hh, ss, v2))
    end
    local function status() G.set(over and ("Game over · reached level " .. level .. " · best " .. best) or string.format("Level %d · %d×%d · lives %s · best %d", level, N, N, string.rep("♥", lives), best)) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for i = 1, N * N do
            local r, c = math.floor((i - 1) / N) + 1, (i - 1) % N + 1
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            K.rrect(bb, ax + 5, ay + 5, gr.cell - 10, gr.cell - 10, i == odd and oddc or base, 14)
            if over and i == odd then K.ring(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.3, K.WHITE, 6) end
        end
    end
    local function tap(tx, ty)
        if over then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if (r - 1) * N + c == odd then
            level = level + 1
            if level - 1 > best then best = level - 1; st:saveSetting("best", best); st:flush() end
            round()
        else
            lives = lives - 1
            if lives <= 0 then over = true end
        end
        status(); G.redraw(over)
    end
    level, lives, over = 1, 3, false
    round()
    G = K.game{ title = "Odd Shade Out", color = K.C.teal, paint = paint, tap = tap, square = true, on_close = on_close, rows = {
        { { text = "New game", callback = function() level, lives, over = 1, 3, false; round(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Odd Shade Out", "All the tiles are the same colour except one, which is a little lighter or darker. Tap it!\n\nEvery level the difference shrinks and the grid gets bigger. A wrong tap costs a life (♥).\n\nOn a colour e-ink screen the later levels are a real test of your eyes — tilt the reader towards the light.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_oddshade", is_doc_only = false }
