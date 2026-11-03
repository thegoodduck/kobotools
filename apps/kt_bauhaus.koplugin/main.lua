-- Bauhaus Posters: Generative geometric posters in the Bauhaus style: circles, quarter-arcs, bars and bold colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bauhaus = function(on_close)
    local K = require("ktkit")
    local st = K.settings("bauhaus")
    local seed = st:readSetting("seed") or os.time()
    local cells = st:readSetting("cells", 4)
    local PALS = { { K.C.red, K.C.blue, K.C.yellow, K.BLACK }, { K.rgb(230, 90, 60), K.rgb(40, 60, 90), K.rgb(240, 190, 80), K.rgb(120, 170, 160) }, { K.C.pink, K.C.teal, K.C.orange, K.C.navy } }
    local pal = st:readSetting("pal", 1)
    local G
    local function paint(bb, x, y, w, h)
        math.randomseed(seed)
        local P = PALS[pal]
        local bg = K.rgb(0xF2, 0xEC, 0xDF)
        K.fill(bb, x, y, w, h, bg)
        local cw = math.floor((w - 40) / cells)
        local rows = math.floor((h - 40) / cw)
        local ox, oy = x + math.floor((w - cw * cells) / 2), y + math.floor((h - cw * rows) / 2)
        for r = 0, rows - 1 do for c = 0, cells - 1 do
            local px, py = ox + c * cw, oy + r * cw
            local c1, c2 = P[math.random(#P)], P[math.random(#P)]
            if math.random() < 0.3 then K.fill(bb, px, py, cw, cw, c1); c1 = c2 == c1 and bg or c2 end
            local k = math.random(7)
            if k == 1 then K.circle(bb, px + cw / 2, py + cw / 2, cw * 0.42, c1)
            elseif k == 2 then -- quarter circle from a corner
                local corner = math.random(4)
                local qx, qy = px + ((corner == 2 or corner == 3) and cw or 0), py + (corner >= 3 and cw or 0)
                local pts = { qx, qy }
                for s = 0, 16 do local a = (corner - 1) * math.pi / 2 + s / 16 * math.pi / 2; pts[#pts + 1] = qx + math.cos(a) * cw; pts[#pts + 1] = qy + math.sin(a) * cw end
                -- keep only points inside the cell by clamping
                for i = 1, #pts, 2 do pts[i] = K.clamp(pts[i], px, px + cw); pts[i + 1] = K.clamp(pts[i + 1], py, py + cw) end
                K.poly(bb, pts, c1)
            elseif k == 3 then K.poly(bb, { px, py + cw, px + cw, py + cw, px + (math.random() < 0.5 and 0 or cw), py }, c1)
            elseif k == 4 then for s = 0, 2 do K.fill(bb, px + cw * 0.1, py + cw * (0.15 + s * 0.28), cw * 0.8, cw * 0.14, c1) end
            elseif k == 5 then K.circle(bb, px + cw / 2, py + cw / 2, cw * 0.42, c1); K.circle(bb, px + cw / 2, py + cw / 2, cw * 0.22, c2 == c1 and bg or c2)
            elseif k == 6 then K.fill(bb, px + cw * 0.5 - cw * 0.08, py, cw * 0.16, cw, c1); K.fill(bb, px, py + cw * 0.5 - cw * 0.08, cw, cw * 0.16, c2)
            else K.circle(bb, px + cw / 2, py + cw, cw / 2, c1) end
        end end
        K.seed()
    end
    G = K.game{ title = "Bauhaus Posters", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "New", callback = function() seed = os.time() + math.random(1, 99999); st:saveSetting("seed", seed); st:flush(); G.redraw(true) end },
          { text = "Bigger", callback = function() cells = math.max(2, cells - 1); st:saveSetting("cells", cells); st:flush(); G.redraw(true) end },
          { text = "Smaller", callback = function() cells = math.min(9, cells + 1); st:saveSetting("cells", cells); st:flush(); G.redraw(true) end },
          { text = "Colours", callback = function() pal = pal % #PALS + 1; st:saveSetting("pal", pal); st:flush(); G.redraw(true) end } } } }
    G.set("Shapes and colours chosen at random from a Bauhaus vocabulary"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bauhaus", is_doc_only = false }
