-- Symbol Stamps: Stamp colourful symbols and shapes to make pictures and patterns
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.stamps = function(on_close)
    local K = require("ktkit")
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local SYMS = { "★", "♥", "●", "■", "▲", "◆", "✿", "☀", "☾", "♪", "✈", "⌂", "♞", "☁", "❄", "✚" }
    local sym, col, size, mirror = 1, 1, 70, false
    local G, pad
    local function stamp(x, y)
        local s = SYMS[sym]
        K.drawText(pad.canvas, s, size, x - size, y - size, size * 2, size * 2, K.SEQ[col], true)
        if mirror then K.drawText(pad.canvas, s, size, W - x - size, y - size, size * 2, size * 2, K.SEQ[col], true) end
    end
    pad = K.drawpad(W, H, K.WHITE, { undo = 4, tap = function(x, y) stamp(x, y); pad:refreshAll() end })
    local function status() G.set("Stamp " .. SYMS[sym] .. "  size " .. size .. (mirror and "  mirror on" or "")) end
    G = K.game{ title = "Symbol Stamps", color = K.C.pink, board_widget = pad, on_close = on_close, rows = {
        { { text = "Symbol", callback = function() K.choose("Symbol", SYMS, function(i) sym = i; status() end) end }, { text = "Colour", callback = function() col = col % #K.SEQ + 1; status() end },
          { text = "Size", callback = function() size = size == 70 and 120 or (size == 120 and 40 or 70); status() end }, { text = "Mirror", callback = function() mirror = not mirror; status() end } },
        { { text = "Clear", callback = function() pad:clear(); G.redraw(true) end }, { text = "↶ Undo", callback = function() if pad:undo() then G.redraw(true) else G.set("Nothing to undo"); G.redraw() end end }, { text = "Sky bg", callback = function() pad:clear(K.C.sky); G.redraw(true) end }, { text = "Save PNG", callback = function() pad:save("stamps") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_stamps", is_doc_only = false }
