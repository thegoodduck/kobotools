-- Flipbook: Draw animation frames with onion-skin and play them back at 1 frame per second
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.flipbook = function(on_close)
    local K = require("ktkit")
    local Blitbuffer = require("ffi/blitbuffer")
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local frames, cur, playing, alive = {}, 1, false, true
    local col = 1
    local COLS = { K.BLACK, K.C.red, K.C.blue, K.C.green, K.C.orange, K.C.purple }
    local G, pad
    local function newFrame()
        local b = Blitbuffer.new(W, H, Blitbuffer.TYPE_BBRGB32)
        b:paintRectRGB32(0, 0, W, H, K.WHITE:getColorRGB32())
        return b
    end
    local function show()
        pad.canvas:blitFrom(frames[cur], 0, 0, 0, 0, W, H)
        G.set(string.format("Frame %d / %d%s", cur, #frames, playing and "  ▶ playing" or ""))
    end
    pad = K.drawpad(W, H, K.WHITE, {
        move = function(x0, y0, x1, y1)
            K.stroke(frames[cur], x0, y0, x1, y1, 5, COLS[col])
            return K.stroke(pad.canvas, x0, y0, x1, y1, 5, COLS[col])
        end,
    })
    local function onion()
        -- show the previous frame faintly under the current one
        show()
        if cur > 1 then
            local prev = frames[cur - 1]
            for y = 0, H - 1, 3 do for x = 0, W - 1, 3 do
                local c = prev:getPixel(x, y)
                if c:getColor8().a < 200 then
                    local mine = frames[cur]:getPixel(x, y)
                    if mine:getColor8().a > 240 then pad.canvas:setPixel(x, y, K.LIGHT) end
                end
            end end
        end
    end
    local function freeAll() for _, f in ipairs(frames) do f:free() end frames = {} end
    frames[1] = newFrame()
    G = K.game{ title = "Flipbook", color = K.C.orange, board_widget = pad, on_close = on_close, on_exit = function() alive = false; playing = false; freeAll() end, rows = {
        { { text = "◀ Frame", callback = function() if cur > 1 then cur = cur - 1; onion(); G.redraw() end end },
          { text = "Frame ▶", callback = function() if cur < #frames then cur = cur + 1; onion(); G.redraw() end end },
          { text = "＋ New frame", bg = K.C.lorange, callback = function()
            if #frames >= 24 then K.info("24 frames max") return end
            table.insert(frames, cur + 1, newFrame()); cur = cur + 1; onion(); G.redraw() end },
          { text = "Copy frame", callback = function()
            if #frames >= 24 then return end
            local b = newFrame(); b:blitFrom(frames[cur], 0, 0, 0, 0, W, H); table.insert(frames, cur + 1, b); cur = cur + 1; onion(); G.redraw() end } },
        { { text = "▶ Play / ■", callback = function() playing = not playing; show(); G.redraw() end },
          { text = "Colour", callback = function() col = col % #COLS + 1 end },
          { text = "Delete frame", callback = function() if #frames > 1 then frames[cur]:free(); table.remove(frames, cur); cur = math.max(1, cur - 1); onion(); G.redraw(true) end end },
          { text = "Clear frame", callback = function() frames[cur]:paintRectRGB32(0, 0, W, H, K.WHITE:getColorRGB32()); onion(); G.redraw(true) end } } } }
    show(); G.show()
    K.every(1, function() if playing and #frames > 1 then cur = cur % #frames + 1; show(); G.redraw() end end, function() return alive end)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_flipbook", is_doc_only = false }
