-- Pointillism: Generated scenes painted Seurat-style in thousands of coloured dots; choose the dot size
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pointillism = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("pointillism")
    local scene = st:readSetting("scene", 1)
    local dot = st:readSetting("dot", 10)
    local seed = os.time()
    local SCENES = { "Sunday on the lake", "Poppy field", "Harbour at dusk", "Lavender rows" }
    local G
    local function colAt(u, v)
        if scene == 1 then
            if (u - 0.75) ^ 2 + (v - 0.2) ^ 2 < 0.006 then return 255, 230, 120 end
            if v < 0.45 then return 150 + v * 150, 200 + v * 50, 245 end
            if v < 0.5 then return 60, 140, 70 end
            if v < 0.75 then return 50 + u * 40, 120 + v * 80, 200 end
            return 70, 160 + u * 40, 70
        elseif scene == 2 then
            if v < 0.4 then return 170 + v * 150, 210, 250 end
            local poppy = math.sin(u * 37 + v * 13) * math.sin(u * 11 - v * 29) > 0.55
            if poppy and v > 0.5 then return 230, 40, 30 end
            return 80 + v * 60, 160 - v * 40, 50
        elseif scene == 3 then
            if v < 0.55 then local t = v / 0.55; return 250 - t * 120, 140 - t * 60, 120 + t * 40 end
            if u > 0.3 and u < 0.36 and v > 0.3 and v < 0.6 then return 60, 40, 30 end
            local ref = math.sin(u * 40) * 0.5 + 0.5
            return 40 + ref * 80, 60 + ref * 40, 120 + ref * 60
        else
            if v < 0.35 then return 255, 220 - v * 200, 170 end
            local row = math.sin((u - 0.5) / (v + 0.1) * 30) > 0
            if row then return 140, 90, 200 end
            return 90, 140, 60
        end
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xFA, 0xF6, 0xEC))
        math.randomseed(seed)
        local n = math.floor(w * h / (dot * dot) * 1.2)
        for _ = 1, n do
            local px, py = math.random() * w, math.random() * h
            local r, g, b = colAt(px / w, py / h)
            local j = math.random(-30, 30)
            K.circle(bb, x + px, y + py, dot / 2, K.rgb(K.clamp(math.floor(r + j), 0, 255), K.clamp(math.floor(g + j * 0.8), 0, 255), K.clamp(math.floor(b - j * 0.5), 0, 255)))
        end
        K.seed()
    end
    G = K.game{ title = "Pointillism", color = K.C.teal, paint = paint, on_close = on_close, rows = {
        { { text = "Scene…", callback = function() K.choose("Scene", SCENES, function(i) scene = i; st:saveSetting("scene", i); st:flush(); G.set(SCENES[i]); G.redraw(true) end) end },
          { text = "Finer", callback = function() dot = math.max(6, dot - 2); st:saveSetting("dot", dot); st:flush(); G.redraw(true) end },
          { text = "Bolder", callback = function() dot = math.min(30, dot + 3); st:saveSetting("dot", dot); st:flush(); G.redraw(true) end },
          { text = "Repaint", callback = function() seed = os.time() + math.random(1, 999); G.redraw(true) end } } } }
    G.set(SCENES[scene]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pointillism", is_doc_only = false }
