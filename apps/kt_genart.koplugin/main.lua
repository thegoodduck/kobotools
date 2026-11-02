-- Generative Art: Algorithmic colour art: circle packing, flow fields, walkers, Voronoi glass
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.genart = function(on_close)
    local K = require("ktkit")
    K.seed()
    local L = K.layout(1)
    local W, H = L.bw, L.avail
    local STY = { "Circle packing", "Flow field", "Random walkers", "Stained glass", "Concentric squares" }
    local sty = 1
    local G, pad
    local function make()
        local c = pad.canvas
        local base = math.random(#K.SEQ)
        local function pal(i) return K.SEQ[(base + i) % #K.SEQ + 1] end
        if sty == 1 then
            pad:clear(K.WHITE)
            local circles = {}
            for _ = 1, 2500 do
                local x, y = math.random(W), math.random(H)
                local r = 80
                for _, q in ipairs(circles) do
                    local d = math.sqrt((q[1] - x) ^ 2 + (q[2] - y) ^ 2) - q[3] - 3
                    if d < r then r = d end
                end
                if r > 4 then circles[#circles + 1] = { x, y, r }; K.circle(c, x, y, r, pal(#circles % 5)) end
            end
        elseif sty == 2 then
            pad:clear(K.WHITE)
            local f1, f2 = math.random() * 0.01 + 0.002, math.random() * 0.01 + 0.002
            for i = 1, 500 do
                local x, y = math.random(W), math.random(H)
                local col = pal(i % 4)
                for _ = 1, 60 do
                    local a = math.sin(x * f1) * 3 + math.cos(y * f2) * 3
                    local nx, ny = x + math.cos(a) * 6, y + math.sin(a) * 6
                    K.line(c, x, y, nx, ny, 2, col)
                    x, y = nx, ny
                    if x < 0 or y < 0 or x > W or y > H then break end
                end
            end
        elseif sty == 3 then
            pad:clear(K.C.navy)
            for k = 1, 8 do
                local x, y = W / 2, H / 2
                local col = pal(k)
                for _ = 1, 1500 do
                    local d = math.random(4)
                    local nx, ny = x + ({ 8, -8, 0, 0 })[d], y + ({ 0, 0, 8, -8 })[d]
                    nx, ny = K.clamp(nx, 0, W), K.clamp(ny, 0, H)
                    K.line(c, x, y, nx, ny, 3, col)
                    x, y = nx, ny
                end
            end
        elseif sty == 4 then
            local seeds = {}
            for i = 1, 40 do seeds[i] = { math.random(W), math.random(H), K.LSEQ[math.random(#K.LSEQ)] } end
            local s = 5
            for y = 0, H - 1, s do for x = 0, W - 1, s do
                local b1, b2, d1, d2 = 1, 1, math.huge, math.huge
                for i, q in ipairs(seeds) do
                    local d = (q[1] - x) ^ 2 + (q[2] - y) ^ 2
                    if d < d1 then b2, d2 = b1, d1; b1, d1 = i, d elseif d < d2 then b2, d2 = i, d end
                end
                K.fill(c, x, y, s, s, (math.sqrt(d2) - math.sqrt(d1) < 6) and K.BLACK or seeds[b1][3])
            end end
        else
            pad:clear(K.WHITE)
            local n = 6
            local cw, ch = W / n, H / math.floor(H / (W / n))
            for gy = 0, math.floor(H / (W / n)) - 1 do for gx = 0, n - 1 do
                local x0, y0 = gx * cw, gy * cw
                local steps = math.random(3, 7)
                local ox, oy = math.random(-1, 1), math.random(-1, 1)
                for k = 0, steps - 1 do
                    local inset = k * cw / (2 * steps)
                    K.fill(c, x0 + inset + ox * k * 2, y0 + inset + oy * k * 2, cw - 2 * inset, cw - 2 * inset, k % 2 == 0 and pal(gx + gy) or K.WHITE)
                end
            end end
        end
    end
    pad = K.drawpad(W, H, K.WHITE, { tap = function() make(); pad:refreshAll() end })
    local function go() K.work("Generating " .. STY[sty] .. "…", make, function() G.set(STY[sty] .. " — tap for another"); G.redraw(true) end) end
    G = K.game{ title = "Generative Art", color = K.C.purple, board_widget = pad, on_close = on_close, rows = {
        { { text = "Style", callback = function() sty = sty % #STY + 1; go() end }, { text = "New", bg = K.C.lpurple, callback = go }, { text = "Save PNG", callback = function() pad:save("genart") end } } } }
    make(); G.set(STY[sty] .. " — tap for another"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_genart", is_doc_only = false }
