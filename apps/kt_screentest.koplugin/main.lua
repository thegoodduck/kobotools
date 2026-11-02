-- Screen Test: Colour palette, greys, ghosting cleaner and touch test for the Kaleido screen
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.screentest = function(on_close)
    local K = require("ktkit")
    local mode = 1
    local touches = {}
    local G
    local names = { "Colours", "Greys", "Gradients", "Black", "White", "Touch test" }
    local function paint(bb, x, y, w, h)
        if mode == 1 then
            local cols = { "red", "orange", "yellow", "lime", "green", "teal", "cyan", "blue", "navy", "purple", "pink", "brown",
                "lred", "lorange", "lyellow", "lgreen", "lteal", "lblue", "lpurple", "lpink", "lbrown", "felt", "wood", "sky" }
            local cw, ch = math.floor(w / 4), math.floor(h / 6)
            for i, c in ipairs(cols) do
                local cx, cy = x + ((i - 1) % 4) * cw, y + math.floor((i - 1) / 4) * ch
                K.fill(bb, cx + 4, cy + 4, cw - 8, ch - 8, K.C[c])
                K.drawText(bb, c, 24, cx, cy + ch - 40, cw, 32, K.BLACK)
            end
        elseif mode == 2 then
            for i = 0, 15 do
                local g = i * 17
                local cy = y + math.floor(i * h / 16)
                K.fill(bb, x, cy, w, math.ceil(h / 16), K.rgb(g, g, g))
                K.drawText(bb, tostring(g), 24, x, cy, 120, math.ceil(h / 16), i < 8 and K.WHITE or K.BLACK)
            end
        elseif mode == 3 then
            local rows = { { 255, 0, 0 }, { 0, 255, 0 }, { 0, 0, 255 }, { 255, 255, 0 }, { 255, 0, 255 }, { 0, 255, 255 } }
            local rh = math.floor(h / #rows)
            for r, c in ipairs(rows) do
                for i = 0, 31 do
                    local f = i / 31
                    K.fill(bb, x + math.floor(i * w / 32), y + (r - 1) * rh, math.ceil(w / 32), rh - 6, K.rgb(math.floor(c[1] * f + 255 * (1 - f)), math.floor(c[2] * f + 255 * (1 - f)), math.floor(c[3] * f + 255 * (1 - f))))
                end
            end
        elseif mode == 4 then K.fill(bb, x, y, w, h, K.BLACK)
        elseif mode == 5 then K.fill(bb, x, y, w, h, K.WHITE)
        else
            K.box(bb, x, y, w, h, K.WHITE, K.GRAY, 2)
            K.drawText(bb, "Tap anywhere", 40, x, y, w, 80, K.DARK)
            for i, t in ipairs(touches) do K.circle(bb, x + t[1], y + t[2], 24, K.SEQ[(i - 1) % #K.SEQ + 1]) end
        end
    end
    G = K.game{ title = "Screen Test", color = K.C.green, paint = paint, on_close = on_close,
        tap = function(tx, ty) if mode == 6 then touches[#touches + 1] = { tx, ty }; G.set(string.format("Touch %d at %d, %d", #touches, tx, ty)); G.redraw() end end,
        rows = { { { text = "◀", callback = function() mode = (mode - 2) % #names + 1; touches = {}; G.set(names[mode]); G.redraw(true) end },
            { text = "Flash clean", callback = function() G.redraw(true) end },
            { text = "▶", callback = function() mode = mode % #names + 1; touches = {}; G.set(names[mode]); G.redraw(true) end } } } }
    G.set(names[mode]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_screentest", is_doc_only = false }
