-- Daily Doodle: A drawing prompt for every day plus a colour sketch pad
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.doodle = function(on_close)
    local K = require("ktkit")
    K.seed()
    local PROMPTS = { "A cat wearing a hat", "Your dream house", "A robot gardener", "The view from your window", "A monster under the bed who is scared of you", "A teapot with legs",
        "Your favourite food as a character", "A tiny island", "A rocket made of fruit", "Your hand", "A snail race", "An owl reading a book", "A city in a bottle",
        "A dragon taking a nap", "Your shoes", "A tree with faces", "A submarine", "A cloud shaped like an animal", "An umbrella in the rain", "A lighthouse at night",
        "A pizza planet", "A bicycle", "A whale in the sky", "Your breakfast", "A castle on a hill", "A mushroom village", "A dancing vegetable", "A key", "A bird nest", "A friendly ghost" }
    local doy = tonumber(os.date("%j"))
    local prompt = PROMPTS[doy % #PROMPTS + 1]
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local col, width = 1, 5
    local COLS = { K.BLACK, K.C.red, K.C.orange, K.C.yellow, K.C.green, K.C.blue, K.C.purple, K.C.brown, K.C.pink }
    local G, pad
    pad = K.drawpad(W, H, K.WHITE, { undo = 4, move = function(x0, y0, x1, y1) return K.stroke(pad.canvas, x0, y0, x1, y1, width, COLS[col]) end })
    G = K.game{ title = "Daily Doodle", color = K.C.orange, board_widget = pad, on_close = on_close, rows = {
        { { text = "Colour", callback = function() col = col % #COLS + 1; G.set("Today: " .. prompt) end }, { text = "Thick/thin", callback = function() width = width == 5 and 12 or (width == 12 and 2 or 5) end },
          { text = "Eraser", callback = function() col = 1; width = 30; COLS[1] = K.WHITE end }, { text = "Pen", callback = function() COLS[1] = K.BLACK; col = 1; width = 5 end } },
        { { text = "Another prompt", callback = function() prompt = PROMPTS[math.random(#PROMPTS)]; G.set("Prompt: " .. prompt) end },
          { text = "Clear", callback = function() pad:clear(); G.redraw(true) end }, { text = "↶ Undo", callback = function() if pad:undo() then G.redraw(true) else G.set("Nothing to undo"); G.redraw() end end }, { text = "Save PNG", callback = function() pad:save("doodle", "doodle-" .. prompt:gsub("%W", "_"):sub(1, 20)) end } } } }
    G.set("Today: " .. prompt); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_doodle", is_doc_only = false }
