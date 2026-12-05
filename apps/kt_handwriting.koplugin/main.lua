-- Handwriting: Practise letters and words: trace grey guides on ruled lines with a pen
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.handwriting = function(on_close)
    local K = require("ktkit")
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local SETS = { "Aa Bb Cc Dd Ee", "Ff Gg Hh Ii Jj", "Kk Ll Mm Nn Oo", "Pp Qq Rr Ss Tt", "Uu Vv Ww Xx Yy Zz", "0 1 2 3 4 5 6 7 8 9", "the quick brown fox", "Hello, my name is" }
    local cur, col = 1, 1
    local COLS = { K.C.blue, K.BLACK, K.C.red, K.C.green, K.C.purple }
    local G, pad
    local function guides()
        local c = pad.canvas
        pad:clear(K.WHITE)
        local lh = math.floor(H / 4)
        for i = 0, 3 do
            local base = i * lh + math.floor(lh * 0.75)
            K.fill(c, 0, base, W, 3, K.C.blue)
            K.fill(c, 0, base - math.floor(lh * 0.5), W, 1, K.C.lblue)
            K.fill(c, 0, base - math.floor(lh * 0.25), W, 1, K.C.lred)
            K.drawTextL(c, SETS[cur], math.floor(lh * 0.42), 20, base - math.floor(lh * 0.62), i == 0 and K.GRAY or K.GRAY_E)
        end
    end
    pad = K.drawpad(W, H, K.WHITE, { undo = 4, move = function(x0, y0, x1, y1) return K.stroke(pad.canvas, x0, y0, x1, y1, 5, COLS[col]) end })
    G = K.game{ title = "Handwriting", color = K.C.blue, board_widget = pad, on_close = on_close, rows = {
        { { text = "◀", callback = function() cur = (cur - 2) % #SETS + 1; guides(); G.redraw(true) end }, { text = "▶", callback = function() cur = cur % #SETS + 1; guides(); G.redraw(true) end },
          { text = "Own text…", callback = function() K.input("Practice text", "", function(t) if t ~= "" then SETS[#SETS + 1] = t; cur = #SETS; guides(); G.redraw(true) end end) end } },
        { { text = "Pen colour", callback = function() col = col % #COLS + 1 end }, { text = "Clear", callback = function() pad:snapshot(); guides(); G.redraw(true) end }, { text = "↶ Undo", callback = function() if pad:undo() then G.redraw(true) else G.set("Nothing to undo"); G.redraw() end end }, { text = "Save", callback = function() pad:save("handwriting") end } } } }
    guides(); G.set("Trace the grey letters on the first line, then copy below"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_handwriting", is_doc_only = false }
