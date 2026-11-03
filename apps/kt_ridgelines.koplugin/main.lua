-- Ridgelines: Stacked mountain-like ridgelines from random signals, the famous pulsar-plot look, in colour or ink
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.ridgelines = function(on_close)
    local K = require("ktkit")
    local st = K.settings("ridgelines")
    local pal = st:readSetting("pal", 1)
    local seed = os.time()
    local PALS = { { "Ink on black", K.BLACK, { K.WHITE } }, { "Sunset", K.rgb(0x20, 0x10, 0x30), { K.C.yellow, K.C.orange, K.C.red, K.C.pink, K.C.purple } }, { "Ocean", K.rgb(0x05, 0x10, 0x30), { K.C.cyan, K.C.lblue, K.C.blue } }, { "Paper", K.rgb(0xF6, 0xF0, 0xE2), { K.BLACK } } }
    local G
    local function paint(bb, x, y, w, h)
        math.randomseed(seed)
        local P = PALS[pal]
        K.fill(bb, x, y, w, h, P[2])
        local nl = 46
        local gap = (h - 260) / nl
        local mx0, mx1 = x + w * 0.18, x + w * 0.82
        for li = 1, nl do
            local base = y + 230 + li * gap
            local bumps = {}
            for k = 1, 4 do bumps[k] = { 0.35 + math.random() * 0.3, 0.02 + math.random() * 0.05, math.random() * 1.0 + 0.3 } end
            local pts = {}
            for px = mx0, mx1, 4 do
                local t = (px - mx0) / (mx1 - mx0)
                local env = math.exp(-((t - 0.5) / 0.18) ^ 2)
                local v = 0
                for _, b in ipairs(bumps) do v = v + b[3] * math.exp(-((t - b[1]) / b[2]) ^ 2) end
                v = v * env + math.random() * 0.06
                pts[#pts + 1] = { px, math.max(y + 4, base - v * gap * 6) }
            end
            local col = P[3][(li - 1) % #P[3] + 1]
            for i = 2, #pts do
                K.fill(bb, pts[i][1] - 4, pts[i][2], 4, math.min(y + h, base + gap * 2) - pts[i][2], P[2])
                K.line(bb, pts[i - 1][1], pts[i - 1][2], pts[i][1], pts[i][2], 2, col)
            end
        end
        K.seed()
    end
    G = K.game{ title = "Ridgelines", color = K.BLACK, paint = paint, on_close = on_close, rows = {
        { { text = "New", callback = function() seed = os.time() + math.random(1, 9999); G.redraw(true) end },
          { text = "Colours…", callback = function() local o = {} for i, p in ipairs(PALS) do o[i] = p[1] end K.choose("Colours", o, function(i) pal = i; st:saveSetting("pal", i); st:flush(); G.redraw(true) end) end } } } }
    G.set("Each line hides the ones behind it"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_ridgelines", is_doc_only = false }
