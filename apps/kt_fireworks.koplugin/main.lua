-- Fireworks: Paint a fireworks show: tap the night sky to burst rockets of colour over the city
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fireworks = function(on_close)
    local K = require("ktkit")
    K.seed()
    local bursts = {}
    local G
    local KINDS = { "Peony", "Ring", "Willow", "Star", "Crossette" }
    local kind = 1
    local function paint(bb, x, y, w, h)
        for py = 0, h - 1, 8 do local t = py / h; K.fill(bb, x, y + py, w, 8, K.rgb(math.floor(5 + 20 * t), math.floor(5 + 15 * t), math.floor(30 + 40 * t))) end
        for _, b0 in ipairs(bursts) do
            local b = { x = x + b0.x, y = y + b0.y, r = b0.r, c = b0.c, k = b0.k, seed = b0.seed }
            local c1, c2 = K.SEQ[b.c], K.SEQ[(b.c % #K.SEQ) + 1]
            math.randomseed(b.seed)
            K.line(bb, b.x, y + h, b.x + (math.random() - 0.5) * 40, b.y + 30, 2, K.rgb(120, 100, 80))
            local n = b.k == 2 and 36 or 28
            for i = 1, n do
                local a = i / n * 2 * math.pi + math.random() * 0.1
                local r = b.r * (b.k == 2 and 1 or (0.6 + math.random() * 0.4))
                local ex, ey = b.x + math.cos(a) * r, b.y + math.sin(a) * r
                if b.k == 3 then
                    local px, py = b.x, b.y
                    for s = 1, 10 do local t = s / 10; local qx, qy = b.x + math.cos(a) * r * t, b.y + math.sin(a) * r * t + (t * t) * r * 0.6; K.line(bb, px, py, qx, qy, 3, s < 6 and c1 or c2); px, py = qx, qy end
                elseif b.k == 4 then
                    if i % 3 == 0 then K.line(bb, b.x, b.y, ex, ey, 2, c2) end
                    local s = 10
                    K.poly(bb, { ex, ey - s, ex + s * 0.3, ey - s * 0.3, ex + s, ey, ex + s * 0.3, ey + s * 0.3, ex, ey + s, ex - s * 0.3, ey + s * 0.3, ex - s, ey, ex - s * 0.3, ey - s * 0.3 }, c1)
                else
                    for s = 0, 5 do local t = 0.35 + s * 0.13; K.circle(bb, b.x + math.cos(a) * r * t, b.y + math.sin(a) * r * t, 2 + s * 0.6, s % 2 == 0 and c1 or c2) end
                    if b.k == 5 then for k = -1, 1, 2 do local a2 = a + k * 0.5; K.line(bb, ex, ey, ex + math.cos(a2) * r * 0.3, ey + math.sin(a2) * r * 0.3, 2, c2) end end
                end
            end
            K.circle(bb, b.x, b.y, 6, K.WHITE)
        end
        K.seed()
        -- city silhouette
        math.randomseed(42)
        local bx = x
        while bx < x + w do local bw, bh = math.random(40, 100), math.random(60, 200); K.fill(bb, bx, y + h - bh, bw, bh, K.rgb(10, 10, 20)); for wy = y + h - bh + 10, y + h - 15, 22 do for wx = bx + 8, bx + bw - 14, 18 do if math.random() < 0.3 then K.fill(bb, wx, wy, 8, 10, K.rgb(250, 220, 120)) end end end bx = bx + bw + 4 end
        K.seed()
    end
    local function tap(tx, ty)
        if ty > G.bh - 200 then ty = G.bh - 220 end
        local rr = math.random(90, 200)
    bursts[#bursts + 1] = { x = tx, y = math.max(ty, rr + 12), r = rr, c = math.random(#K.SEQ), k = kind, seed = math.random(1, 1e6) }
        while #bursts > 25 do table.remove(bursts, 1) end
        G.set(#bursts .. " bursts · " .. KINDS[kind]); G.redraw()
    end
    G = K.game{ title = "Fireworks", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Type…", callback = function() K.choose("Firework type", KINDS, function(i) kind = i; G.set("Next: " .. KINDS[i]) end) end },
          { text = "Finale!", callback = function() for _ = 1, 10 do bursts[#bursts + 1] = { x = math.random(80, G.bw - 80), y = math.random(200, G.bh - 320), r = math.random(80, 190), c = math.random(#K.SEQ), k = math.random(#KINDS), seed = math.random(1, 1e6) } end while #bursts > 25 do table.remove(bursts, 1) end G.redraw(true) end },
          { text = "Clear sky", callback = function() bursts = {}; G.redraw(true) end } } } }
    G.set("Tap the sky to launch a firework"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fireworks", is_doc_only = false }
