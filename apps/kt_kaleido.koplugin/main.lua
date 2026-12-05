-- Kaleidoscope: Draw with 6- or 8-fold mirror symmetry in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.kaleido = function(on_close)
    local K = require("ktkit")
    local L = K.layout(2)
    local S = math.min(L.bw, L.avail)
    local folds, col, width = 6, 1, 6
    local COLS = K.SEQ
    local G, pad
    local function sym(x, y)
        local cx, cy = S / 2, S / 2
        local dx, dy = x - cx, y - cy
        local r, a = math.sqrt(dx * dx + dy * dy), math.atan2(dy, dx)
        local pts = {}
        for k = 0, folds - 1 do
            local b = a + k * 2 * math.pi / folds
            pts[#pts + 1] = { cx + r * math.cos(b), cy + r * math.sin(b) }
            local m = -a + k * 2 * math.pi / folds
            pts[#pts + 1] = { cx + r * math.cos(m), cy + r * math.sin(m) }
        end
        return pts
    end
    pad = K.drawpad(S, S, K.WHITE, { undo = 4,
        move = function(x0, y0, x1, y1)
            local a, b = sym(x0, y0), sym(x1, y1)
            for i = 1, #a do K.stroke(pad.canvas, a[i][1], a[i][2], b[i][1], b[i][2], width, COLS[col]) end
            return { 0, 0, S, S }
        end,
        tap = function(x, y) for _, p in ipairs(sym(x, y)) do K.circle(pad.canvas, p[1], p[2], width, COLS[col]) end pad:refreshAll() end,
    })
    local function status() G.set(folds .. "-fold   pen " .. width .. "px   colour " .. col) end
    G = K.game{ title = "Kaleidoscope", color = K.C.teal, board_widget = pad, on_close = on_close, rows = {
        { { text = "Colour", callback = function() col = col % #COLS + 1; status() end }, { text = "Pen size", callback = function() width = width == 6 and 12 or (width == 12 and 3 or 6); status() end },
          { text = "6 / 8 / 12", callback = function() folds = folds == 6 and 8 or (folds == 8 and 12 or 6); status() end } },
        { { text = "Clear", callback = function() pad:clear(); G.redraw(true) end }, { text = "↶ Undo", callback = function() if pad:undo() then G.redraw(true) else G.set("Nothing to undo"); G.redraw() end end }, { text = "Black bg", callback = function() pad:clear(K.BLACK); G.redraw(true) end },
          { text = "Save PNG", callback = function() pad:save("kaleido") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_kaleido", is_doc_only = false }
