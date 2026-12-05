-- Dot Art: Pointillist painting: tap or drag to place dots of colour in different sizes and patterns
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.dotart = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local col, size, scatter = 1, 18, false
    local G, pad
    local function dot(x, y)
        local c = pad.canvas
        local n = scatter and 5 or 1
        for _ = 1, n do
            local dx, dy = scatter and math.random(-30, 30) or 0, scatter and math.random(-30, 30) or 0
            local cc = col == 0 and K.SEQ[math.random(#K.SEQ)] or K.SEQ[col]
            K.circle(c, x + dx, y + dy, scatter and math.random(math.floor(size / 2), size) or size, cc)
        end
        return { x - size - 40, y - size - 40, 2 * size + 80, 2 * size + 80 }
    end
    local acc = 0
    pad = K.drawpad(W, H, K.WHITE, { undo = 4,
        start = function(x, y) return dot(x, y) end,
        move = function(x0, y0, x1, y1)
            acc = acc + math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2)
            if acc > size * 1.5 then acc = 0; return dot(x1, y1) end
        end,
    })
    local function status() G.set((col == 0 and "rainbow" or ("colour " .. col)) .. "   size " .. size .. (scatter and "   spray" or "")) end
    G = K.game{ title = "Dot Art", color = K.C.pink, board_widget = pad, on_close = on_close, rows = {
        { { text = "Colour", callback = function() col = (col + 1) % (#K.SEQ + 1); status() end }, { text = "Size", callback = function() size = size == 18 and 32 or (size == 32 and 8 or 18); status() end },
          { text = "Spray", callback = function() scatter = not scatter; status() end } },
        { { text = "Clear", callback = function() pad:clear(); G.redraw(true) end }, { text = "↶ Undo", callback = function() if pad:undo() then G.redraw(true) else G.set("Nothing to undo"); G.redraw() end end }, { text = "Dark canvas", callback = function() pad:clear(K.C.navy); G.redraw(true) end },
          { text = "Save PNG", callback = function() pad:save("dotart") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_dotart", is_doc_only = false }
