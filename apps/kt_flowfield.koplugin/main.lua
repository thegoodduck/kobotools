-- Flow Fields: Generative art: hundreds of coloured lines drifting through an invisible current
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.flowfield = function(on_close)
    local K = require("ktkit")
    K.seed()
    local PAL = {
        { "Aurora", { K.C.green, K.C.teal, K.C.cyan, K.C.purple, K.C.blue } },
        { "Sunset", { K.C.red, K.C.orange, K.C.yellow, K.C.pink, K.C.purple } },
        { "Ink", { K.BLACK, K.DARK, K.GRAY } },
        { "Rainbow", K.SEQ },
    }
    local st = K.settings("flowfield")
    local pal = st:readSetting("pal", 1)
    local p, G
    local function newField() p = { a = 0.002 + math.random() * 0.006, b = 0.002 + math.random() * 0.006, c = math.random() * 3 + 1, d = math.random() * 6.28, lines = st:readSetting("lines", 260), seed = math.random(1, 1e6) } end
    local function angle(x, y)
        return (math.sin(x * p.a + math.sin(y * p.b * 1.3 + p.d) * p.c) + math.cos(y * p.b + math.cos(x * p.a * 0.7) * p.c)) * math.pi
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, pal == 3 and K.WHITE or K.rgb(0xFC, 0xFA, 0xF4))
        math.randomseed(p.seed)
        local cols = PAL[pal][2]
        for i = 1, p.lines do
            local px, py = math.random() * w, math.random() * h
            local col = cols[math.floor(px / w * #cols) % #cols + 1]
            local t = (i % 3 == 0) and 4 or 2
            for _ = 1, 70 do
                local a = angle(px, py)
                local nx, ny = px + math.cos(a) * 7, py + math.sin(a) * 7
                if nx < 0 or ny < 0 or nx >= w or ny >= h then break end
                K.line(bb, x + px, y + py, x + nx, y + ny, t, col)
                px, py = nx, ny
            end
        end
        K.seed()
    end
    newField()
    G = K.game{ title = "Flow Fields", color = K.C.cyan, paint = paint, on_close = on_close, rows = {
        { { text = "New field", callback = function() newField(); G.redraw(true) end },
          { text = "Fewer", callback = function() p.lines = math.max(60, p.lines - 80); st:saveSetting("lines", p.lines); st:flush(); G.set(p.lines .. " lines"); G.redraw(true) end },
          { text = "More", callback = function() p.lines = math.min(700, p.lines + 80); st:saveSetting("lines", p.lines); st:flush(); G.set(p.lines .. " lines"); G.redraw(true) end },
          { text = "Palette…", callback = function() local o = {} for i, q in ipairs(PAL) do o[i] = q[1] end K.choose("Palette", o, function(i) pal = i; st:saveSetting("pal", i); st:flush(); G.set(PAL[i][1]); G.redraw(true) end) end } } } }
    G.set("Each New field is a different current"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_flowfield", is_doc_only = false }
