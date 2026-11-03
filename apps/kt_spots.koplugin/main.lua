-- Spot Paintings: Grids of perfectly random coloured spots, gallery style: no colour repeats in a row or column
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.spots = function(on_close)
    local K = require("ktkit")
    local st = K.settings("spots")
    local n = st:readSetting("n", 7)
    local seed = os.time()
    local G
    local function paint(bb, x, y, w, h)
        math.randomseed(seed)
        K.fill(bb, x, y, w, h, K.WHITE)
        local cell = math.floor(math.min(w, h) / (n + 0.5))
        local rows = math.floor(h / cell) - 0
        local cols = math.floor(w / cell)
        local ox, oy = x + (w - cols * cell) / 2, y + (h - rows * cell) / 2
        local grid = {}
        for r = 1, rows do
            grid[r] = {}
            for c = 1, cols do
                local col
                for _ = 1, 30 do
                    col = K.rgb(math.random(20, 245), math.random(20, 245), math.random(20, 245))
                    local clash = false
                    if c > 1 and K.lum(grid[r][c - 1]) == K.lum(col) then clash = true end
                    if not clash then break end
                end
                grid[r][c] = col
                K.circle(bb, ox + (c - 0.5) * cell, oy + (r - 0.5) * cell, cell * 0.32, col)
            end
        end
        K.seed()
    end
    G = K.game{ title = "Spot Paintings", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "New", callback = function() seed = os.time() + math.random(1, 9999); G.redraw(true) end },
          { text = "Fewer", callback = function() n = math.max(3, n - 1); st:saveSetting("n", n); st:flush(); G.redraw(true) end },
          { text = "More", callback = function() n = math.min(16, n + 1); st:saveSetting("n", n); st:flush(); G.redraw(true) end } } } }
    G.set("Every spot a random colour"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_spots", is_doc_only = false }
