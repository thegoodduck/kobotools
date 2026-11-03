-- Layered Landscapes: Generative poster landscapes: layered hills fading into a gradient sky, with sun or moon
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.landscapes = function(on_close)
    local K = require("ktkit")
    local st = K.settings("landscapes")
    local seed = st:readSetting("seed") or os.time()
    local pal = st:readSetting("pal", 1)
    local PALS = {
        { "Sunset", { 255, 200, 120 }, { { 240, 120, 90 }, { 200, 70, 90 }, { 140, 40, 90 }, { 80, 20, 70 }, { 40, 10, 40 } } },
        { "Forest", { 220, 240, 220 }, { { 150, 200, 150 }, { 100, 160, 110 }, { 60, 120, 80 }, { 30, 80, 50 }, { 10, 40, 25 } } },
        { "Ocean", { 220, 240, 255 }, { { 150, 200, 235 }, { 100, 160, 220 }, { 50, 110, 190 }, { 20, 60, 140 }, { 10, 25, 80 } } },
        { "Desert", { 255, 235, 190 }, { { 245, 190, 120 }, { 230, 150, 80 }, { 200, 110, 60 }, { 150, 70, 40 }, { 90, 40, 30 } } },
        { "Lavender", { 245, 230, 255 }, { { 210, 180, 240 }, { 170, 130, 220 }, { 130, 90, 190 }, { 90, 50, 150 }, { 50, 20, 90 } } },
    }
    local G
    local function paint(bb, x, y, w, h)
        math.randomseed(seed)
        local P = PALS[pal]
        for py = 0, h - 1, 6 do
            local t = py / h
            local c1, c2 = P[2], P[3][1]
            K.fill(bb, x, y + py, w, 6, K.rgb(math.floor(c1[1] + (c2[1] - c1[1]) * t), math.floor(c1[2] + (c2[2] - c1[2]) * t), math.floor(c1[3] + (c2[3] - c1[3]) * t)))
        end
        K.circle(bb, x + w * (0.2 + math.random() * 0.6), y + h * (0.15 + math.random() * 0.15), 70 + math.random(0, 40), K.rgb(255, 250, 235))
        for li = 1, 5 do
            local c = P[3][li]
            local base = h * (0.35 + li * 0.11)
            local amp = h * (0.08 - li * 0.008)
            local f1, f2, ph1, ph2 = 2 + math.random() * 3, 5 + math.random() * 6, math.random() * 6, math.random() * 6
            local step = 4
            for px = 0, w, step do
                local t = px / w
                local hy = base - amp * (math.sin(t * f1 + ph1) + 0.4 * math.sin(t * f2 + ph2))
                K.fill(bb, x + px, y + hy, step, h - hy, K.rgb(c[1], c[2], c[3]))
            end
            -- tiny trees on the nearer layers
            if li >= 3 and pal ~= 3 and pal ~= 4 then
                for _ = 1, li * 4 do
                    local tx = math.random(0, w)
                    local t = tx / w
                    local ty = base - amp * (math.sin(t * f1 + ph1) + 0.4 * math.sin(t * f2 + ph2))
                    local s = 6 + li * 4
                    K.poly(bb, { x + tx, y + ty - s * 2.2, x + tx - s * 0.6, y + ty + 2, x + tx + s * 0.6, y + ty + 2 }, K.rgb(math.floor(c[1] * 0.7), math.floor(c[2] * 0.7), math.floor(c[3] * 0.7)))
                end
            end
        end
        -- birds
        for _ = 1, math.random(2, 6) do
            local bx, by = x + math.random(w * 0.1, w * 0.9), y + math.random(h * 0.1, h * 0.35)
            K.line(bb, bx - 14, by - 6, bx, by, 3, K.DARK); K.line(bb, bx, by, bx + 14, by - 6, 3, K.DARK)
        end
        K.seed()
    end
    G = K.game{ title = "Layered Landscapes", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "New", callback = function() seed = os.time() + math.random(1, 99999); st:saveSetting("seed", seed); st:flush(); G.redraw(true) end },
          { text = "Palette…", callback = function() local o = {} for i, p in ipairs(PALS) do o[i] = p[1] end K.choose("Palette", o, function(i) pal = i; st:saveSetting("pal", i); st:flush(); G.set(PALS[i][1]); G.redraw(true) end) end } } } }
    G.set(PALS[pal][1]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_landscapes", is_doc_only = false }
