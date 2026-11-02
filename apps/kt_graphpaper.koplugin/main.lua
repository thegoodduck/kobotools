-- Drawing Pad: Freehand colour drawing on plain, grid, dot or lined paper
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.graphpaper = function(on_close)
    local K = require("ktkit")
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local PAPERS = { "Plain", "Grid", "Dots", "Lined", "Isometric" }
    local paper, col, width, eraser = 2, 1, 5, false
    local COLS = { K.BLACK, K.C.red, K.C.blue, K.C.green, K.C.orange, K.C.purple, K.C.brown, K.C.pink }
    local CN = { "black", "red", "blue", "green", "orange", "purple", "brown", "pink" }
    local G, pad
    local function background()
        local c = pad.canvas
        pad:clear(K.WHITE)
        local s = 48
        if paper == 2 then for x = 0, W, s do K.fill(c, x, 0, 1, H, K.C.lblue) end for y = 0, H, s do K.fill(c, 0, y, W, 1, K.C.lblue) end
        elseif paper == 3 then for x = s, W, s do for y = s, H, s do K.circle(c, x, y, 2, K.GRAY) end end
        elseif paper == 4 then for y = 2 * s, H, s do K.fill(c, 0, y, W, 2, K.C.lblue) end K.fill(c, 90, 0, 2, H, K.C.lred)
        elseif paper == 5 then
            for k = -H, W, s do K.line(c, k, 0, k + H / math.tan(math.rad(30)) * 0.5, H, 1, K.C.lblue) end
            for x = 0, W, s do K.fill(c, x, 0, 1, H, K.C.lblue) end
        end
    end
    pad = K.drawpad(W, H, K.WHITE, {
        move = function(x0, y0, x1, y1) return K.stroke(pad.canvas, x0, y0, x1, y1, eraser and 30 or width, eraser and K.WHITE or COLS[col]) end,
        tap = function(x, y) K.circle(pad.canvas, x, y, math.floor(width / 2) + 1, COLS[col]); pad:dirty(x - 10, y - 10, 20, 20) end,
    })
    local function status() G.set(eraser and "Eraser" or (CN[col] .. " pen, " .. width .. " px  ·  " .. PAPERS[paper] .. " paper")) end
    G = K.game{ title = "Drawing Pad", color = K.C.blue, board_widget = pad, on_close = on_close, rows = {
        { { text = "Colour", callback = function() eraser = false; col = col % #COLS + 1; status() end }, { text = "Size", callback = function() width = width == 5 and 10 or (width == 10 and 2 or 5); status() end },
          { text = "Eraser", callback = function() eraser = not eraser; status() end } },
        { { text = "Paper", callback = function() K.confirm("Change paper? This clears the page.", function() paper = paper % #PAPERS + 1; background(); status(); G.redraw(true) end) end },
          { text = "Clear", callback = function() K.confirm("Clear the page?", function() background(); G.redraw(true) end) end },
          { text = "Save PNG", callback = function() pad:save("drawingpad") end } } } }
    background(); status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_graphpaper", is_doc_only = false }
