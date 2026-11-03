-- Fibonacci Spiral: Squares with Fibonacci sides tile a golden rectangle; the spiral and the ratio approaching φ
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fibonacci = function(on_close)
    local K = require("ktkit")
    local st = K.settings("fibonacci")
    local N = st:readSetting("n", 10)
    local G
    local function paint(bb, x, y, w, h)
        local F = { 1, 1 }
        for i = 3, N do F[i] = F[i - 1] + F[i - 2] end
        -- place squares spiralling: directions right, down, left, up (in the bounding box coordinates)
        local sq = { { 0, 0, 1 } }
        local minx, miny, maxx, maxy = 0, 0, 1, 1
        for i = 2, N do
            local s = F[i]
            local d = (i - 2) % 4
            local px, py
            if d == 0 then px, py = maxx, miny
            elseif d == 1 then px, py = maxx - s, maxy
            elseif d == 2 then px, py = minx - s, maxy - s
            else px, py = minx, miny - s end
            sq[#sq + 1] = { px, py, s, d }
            minx, miny, maxx, maxy = math.min(minx, px), math.min(miny, py), math.max(maxx, px + s), math.max(maxy, py + s)
        end
        local sc = math.min((w - 40) / (maxx - minx), (h * 0.7) / (maxy - miny))
        local ox, oy = x + (w - (maxx - minx) * sc) / 2 - minx * sc, y + 20 - miny * sc
        for i, s in ipairs(sq) do
            K.rbox(bb, ox + s[1] * sc, oy + s[2] * sc, s[3] * sc, s[3] * sc, K.LSEQ[(i - 1) % #K.LSEQ + 1] or K.LIGHT, K.DARK, 2, 2)
            if s[3] * sc > 40 then K.drawText(bb, tostring(s[3]), math.floor(math.min(60, s[3] * sc * 0.25)), ox + s[1] * sc, oy + s[2] * sc, s[3] * sc, s[3] * sc, K.DARK, true) end
        end
        -- quarter-circle arcs: centre at the square corner shared with the previous squares
        for i, s in ipairs(sq) do
            if i >= 2 then
                local d = s[4]
                local cxp, cyp, a0
                if d == 0 then cxp, cyp, a0 = s[1], s[2] + s[3], -math.pi / 2
                elseif d == 1 then cxp, cyp, a0 = s[1], s[2], 0
                elseif d == 2 then cxp, cyp, a0 = s[1] + s[3], s[2], math.pi / 2
                else cxp, cyp, a0 = s[1] + s[3], s[2] + s[3], math.pi end
                local prev
                for k = 0, 24 do
                    local a = a0 + k / 24 * math.pi / 2
                    local qx, qy = ox + (cxp + math.cos(a) * s[3]) * sc, oy + (cyp + math.sin(a) * s[3]) * sc
                    if prev then K.line(bb, prev[1], prev[2], qx, qy, 4, K.C.red) end
                    prev = { qx, qy }
                end
            end
        end
        local ty = y + h * 0.72 + 40
        K.drawText(bb, table.concat(F, ", ", 1, math.min(N, 16)) .. (N > 16 and ", …" or ""), 24, x + 20, ty, w - 40, 34, K.C.navy, true)
        K.drawText(bb, string.format("F(%d)/F(%d) = %.6f   ·   φ = 1.618034", N, N - 1, F[N] / F[N - 1]), 28, x, ty + 46, w, 40, K.C.orange, true)
    end
    G = K.game{ title = "Fibonacci Spiral", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Fewer", callback = function() N = math.max(3, N - 1); st:saveSetting("n", N); st:flush(); G.redraw(true) end },
          { text = "More", callback = function() N = math.min(20, N + 1); st:saveSetting("n", N); st:flush(); G.redraw(true) end } } } }
    G.set("Each square's side is the sum of the two before"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fibonacci", is_doc_only = false }
