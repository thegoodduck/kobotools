-- Tartan Maker: Weave plaid and tartan patterns from colour thread stripes; randomise or design your own
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.tartan = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local sett, G, pad
    local PAL = { K.C.red, K.C.navy, K.C.green, K.C.yellow, K.BLACK, K.WHITE, K.C.blue, K.C.brown, K.C.purple, K.C.orange }
    local function randomSett()
        sett = {}
        local n = math.random(4, 7)
        for i = 1, n do sett[i] = { c = math.random(#PAL), w = ({ 4, 8, 12, 16, 24, 32, 48 })[math.random(7)] } end
    end
    local function weave()
        local c = pad.canvas
        -- build the thread sequence (mirrored sett, as in real tartans)
        local seq = {}
        for _, s in ipairs(sett) do for _ = 1, s.w do seq[#seq + 1] = s.c end end
        for i = #sett - 1, 2, -1 do for _ = 1, sett[i].w do seq[#seq + 1] = sett[i].c end end
        local n = #seq
        local cell = 3
        for y = 0, H - 1, cell do
            local ry = seq[(math.floor(y / cell) % n) + 1]
            for x = 0, W - 1, cell do
                local rx = seq[(math.floor(x / cell) % n) + 1]
                -- 2/2 twill: alternate warp and weft in a diagonal pattern
                local t = (math.floor(x / cell) + math.floor(y / cell)) % 4
                K.fill(c, x, y, cell, cell, PAL[t < 2 and rx or ry])
            end
        end
    end
    pad = K.drawpad(W, H, K.WHITE, {})
    local function describe() local t = {} for _, s in ipairs(sett) do t[#t + 1] = ({ "R", "Nv", "G", "Y", "K", "W", "B", "Br", "P", "O" })[s.c] .. s.w end return table.concat(t, " ") end
    local function redo() K.work("Weaving…", weave, function() G.set("Sett: " .. describe()); G.redraw(true) end) end
    G = K.game{ title = "Tartan Maker", color = K.C.red, board_widget = pad, on_close = on_close, rows = {
        { { text = "New tartan", bg = K.C.lred, callback = function() randomSett(); redo() end },
          { text = "Swap colours", callback = function() for _, s in ipairs(sett) do s.c = math.random(#PAL) end redo() end },
          { text = "Wider", callback = function() for _, s in ipairs(sett) do s.w = math.min(64, s.w * 2) end redo() end },
          { text = "Narrower", callback = function() for _, s in ipairs(sett) do s.w = math.max(2, math.floor(s.w / 2)) end redo() end } },
        { { text = "Classic red", callback = function() sett = { { c = 1, w = 48 }, { c = 2, w = 8 }, { c = 5, w = 12 }, { c = 3, w = 16 }, { c = 4, w = 4 } }; redo() end },
          { text = "Classic green", callback = function() sett = { { c = 3, w = 40 }, { c = 2, w = 24 }, { c = 5, w = 8 }, { c = 2, w = 8 }, { c = 1, w = 4 } }; redo() end },
          { text = "Save PNG", callback = function() pad:save("tartan") end } } } }
    randomSett(); weave(); G.set("Sett: " .. describe()); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_tartan", is_doc_only = false }
