-- Circuit Art: Generative printed-circuit-board art: traces, vias and chips on green, blue or black boards
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.circuitart = function(on_close)
    local K = require("ktkit")
    local st = K.settings("circuitart")
    local pal = st:readSetting("pal", 1)
    local seed = os.time()
    local PALS = { { "Classic green", K.rgb(0x1E, 0x5A, 0x32), K.rgb(0xE0, 0xC0, 0x60) }, { "Blue", K.rgb(0x14, 0x2C, 0x6A), K.rgb(0xD8, 0xD8, 0xE8) }, { "Matte black", K.rgb(0x18, 0x18, 0x1C), K.rgb(0xD8, 0xA0, 0x50) }, { "Red", K.rgb(0x7A, 0x14, 0x18), K.rgb(0xF0, 0xD0, 0x80) } }
    local G
    local function paint(bb, x, y, w, h)
        math.randomseed(seed)
        local P = PALS[pal]
        K.fill(bb, x, y, w, h, P[2])
        local g = 24
        local cols, rows = math.floor(w / g), math.floor(h / g)
        local used = {}
        -- chips
        for _ = 1, 4 do
            local cw, ch = math.random(3, 6), math.random(2, 4)
            local cx, cy = math.random(2, cols - cw - 2), math.random(2, rows - ch - 2)
            for r = cy - 1, cy + ch do for c = cx - 1, cx + cw do used[r * 1000 + c] = true end end
            K.rrect(bb, x + cx * g, y + cy * g, cw * g, ch * g, K.rgb(0x20, 0x20, 0x24), 4)
            for k = 0, cw - 1 do K.fill(bb, x + (cx + k) * g + g / 2 - 3, y + cy * g - 8, 6, 8, P[3]); K.fill(bb, x + (cx + k) * g + g / 2 - 3, y + (cy + ch) * g, 6, 8, P[3]) end
        end
        -- traces: random walks with 45° turns
        for _ = 1, 70 do
            local c, r = math.random(1, cols - 1), math.random(1, rows - 1)
            if not used[r * 1000 + c] then
                local dirs = { { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 }, { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } }
                local d = dirs[math.random(4)]
                K.circle(bb, x + c * g, y + r * g, 7, P[3]); K.circle(bb, x + c * g, y + r * g, 3, P[2])
                for _ = 1, math.random(4, 18) do
                    local nc, nr = c + d[1], r + d[2]
                    if nc < 1 or nc >= cols or nr < 1 or nr >= rows or used[nr * 1000 + nc] then break end
                    K.line(bb, x + c * g, y + r * g, x + nc * g, y + nr * g, 4, P[3])
                    used[nr * 1000 + nc] = true
                    c, r = nc, nr
                    if math.random() < 0.25 then
                        local i
                        for k, dd in ipairs(dirs) do if dd[1] == d[1] and dd[2] == d[2] then i = k end end
                        local turnTo = { [1] = { 5, 7 }, [2] = { 5, 6 }, [3] = { 6, 8 }, [4] = { 7, 8 }, [5] = { 1, 2 }, [6] = { 2, 3 }, [7] = { 1, 4 }, [8] = { 3, 4 } }
                        d = dirs[turnTo[i][math.random(2)]]
                    end
                end
                K.circle(bb, x + c * g, y + r * g, 9, P[3]); K.circle(bb, x + c * g, y + r * g, 4, P[2])
            end
        end
        K.seed()
    end
    G = K.game{ title = "Circuit Art", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "New board", callback = function() seed = os.time() + math.random(1, 9999); G.redraw(true) end },
          { text = "Colour ▶", callback = function() pal = pal % #PALS + 1; st:saveSetting("pal", pal); st:flush(); G.set(PALS[pal][1]); G.redraw(true) end } } } }
    G.set(PALS[pal][1]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_circuitart", is_doc_only = false }
