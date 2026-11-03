-- Gradient Maker: Create colour gradients (linear, radial, diagonal) and save them as wallpapers
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gradient = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local c1, c2 = { 255, 120, 40 }, { 40, 60, 200 }
    local kind = 1
    local KINDS = { "Vertical", "Horizontal", "Diagonal", "Radial" }
    local G, pad
    local function draw()
        local c = pad.canvas
        local step = 4
        local maxd = math.sqrt((W / 2) ^ 2 + (H / 2) ^ 2)
        for y = 0, H - 1, step do for x = 0, W - 1, step do
            local t
            if kind == 1 then t = y / H elseif kind == 2 then t = x / W elseif kind == 3 then t = (x / W + y / H) / 2
            else t = math.sqrt((x - W / 2) ^ 2 + (y - H / 2) ^ 2) / maxd end
            K.fill(c, x, y, step, step, K.rgb(math.floor(c1[1] + (c2[1] - c1[1]) * t), math.floor(c1[2] + (c2[2] - c1[2]) * t), math.floor(c1[3] + (c2[3] - c1[3]) * t)))
        end end
    end
    local function rnd() return { math.random(0, 255), math.random(0, 255), math.random(0, 255) } end
    local function hexset(which)
        K.input("Hex colour (#RRGGBB)", "", function(t)
            local r, g, b = t:match("#?(%x%x)(%x%x)(%x%x)")
            if r then local v = { tonumber(r, 16), tonumber(g, 16), tonumber(b, 16) }; if which == 1 then c1 = v else c2 = v end draw(); G.redraw() end
        end)
    end
    pad = K.drawpad(W, H, K.WHITE, {})
    G = K.game{ title = "Gradient Maker", color = K.C.orange, board_widget = pad, on_close = on_close, rows = {
        { { text = "Type", callback = function() kind = kind % #KINDS + 1; draw(); G.set(KINDS[kind]); G.redraw() end }, { text = "Random", bg = K.C.lorange, callback = function() c1, c2 = rnd(), rnd(); draw(); G.redraw() end },
          { text = "Swap", callback = function() c1, c2 = c2, c1; draw(); G.redraw() end } },
        { { text = "Colour 1…", callback = function() hexset(1) end }, { text = "Colour 2…", callback = function() hexset(2) end }, { text = "Save PNG", callback = function() pad:save("gradient") end } } } }
    draw(); G.set(KINDS[kind]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gradient", is_doc_only = false }
