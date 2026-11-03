-- Tessellations: Colourful tilings of the plane: triangles, hexagons, rhombille cubes, Cairo pentagons and more
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.tessellations = function(on_close)
    local K = require("ktkit")
    local st = K.settings("tessellations")
    local kind = st:readSetting("kind", 1)
    local pal = st:readSetting("pal", 1)
    local size = st:readSetting("size", 70)
    local KINDS = { "Hexagons", "Triangles", "Rhombille (cubes)", "Squares & octagons", "Herringbone", "Basketweave" }
    local PALS = { { K.C.red, K.C.yellow, K.C.blue }, { K.C.teal, K.C.lyellow, K.C.navy }, { K.C.purple, K.C.pink, K.C.lpurple }, { K.C.green, K.C.lime, K.C.brown }, { K.BLACK, K.WHITE, K.GRAY } }
    local G
    local function paint(bb, x, y, w, h)
        local P = PALS[pal]
        K.fill(bb, x, y, w, h, K.WHITE)
        local s = size
        local function poly(pts, c)
            local ok = false
            for i = 1, #pts, 2 do if pts[i] >= -s and pts[i] <= w + s and pts[i + 1] >= -s and pts[i + 1] <= h + s then ok = true break end end
            if not ok then return end
            local q = {}
            for i = 1, #pts, 2 do q[#q + 1] = x + K.clamp(pts[i], 0, w); q[#q + 1] = y + K.clamp(pts[i + 1], 0, h) end
            K.poly(bb, q, c)
        end
        if kind == 1 or kind == 3 then
            local hw, hh = math.sqrt(3) * s, 1.5 * s
            for r = -1, math.ceil(h / hh) + 1 do for c = -1, math.ceil(w / hw) + 1 do
                local cx, cy = c * hw + (r % 2) * hw / 2, r * hh
                if kind == 1 then
                    local pts = {}
                    for k = 0, 5 do local a = math.rad(60 * k - 30); pts[#pts + 1] = cx + (s - 2) * math.cos(a); pts[#pts + 1] = cy + (s - 2) * math.sin(a) end
                    poly(pts, P[((c + r * 2) % 3) + 1])
                else
                    local v = {}
                    for k = 0, 5 do local a = math.rad(60 * k - 30); v[k] = { cx + s * math.cos(a), cy + s * math.sin(a) } end
                    poly({ cx, cy, v[5][1], v[5][2], v[0][1], v[0][2], v[1][1], v[1][2] }, P[1])
                    poly({ cx, cy, v[1][1], v[1][2], v[2][1], v[2][2], v[3][1], v[3][2] }, P[2])
                    poly({ cx, cy, v[3][1], v[3][2], v[4][1], v[4][2], v[5][1], v[5][2] }, P[3])
                end
            end end
        elseif kind == 2 then
            local th = s * math.sqrt(3) / 2 * 2
            for r = 0, math.ceil(h / th) do for c = -1, math.ceil(w / s) + 1 do
                local x0, y0 = c * s + (r % 2) * s / 2, r * th
                poly({ x0, y0 + th, x0 + s / 2, y0, x0 + s, y0 + th }, P[(c + r) % 3 + 1])
                poly({ x0 + s / 2, y0, x0 + s * 1.5, y0, x0 + s, y0 + th }, P[(c + r + 1) % 3 + 1])
            end end
        elseif kind == 4 then
            local a = s * 2
            local cut = a * 0.2929
            for r = 0, math.ceil(h / a) do for c = 0, math.ceil(w / a) do
                local x0, y0 = c * a, r * a
                poly({ x0 + cut, y0, x0 + a - cut, y0, x0 + a, y0 + cut, x0 + a, y0 + a - cut, x0 + a - cut, y0 + a, x0 + cut, y0 + a, x0, y0 + a - cut, x0, y0 + cut }, P[(r + c) % 2 + 1])
                poly({ x0 + a - cut, y0 + a, x0 + a, y0 + a - cut, x0 + a + cut, y0 + a, x0 + a, y0 + a + cut }, P[3])
            end end
        elseif kind == 5 then
            -- herringbone: lattice u=(1,1), v=(2,-2) in brick-width units; H brick at 0, V brick at (-2,-1)
            local R = math.ceil((w + h) / s) + 4
            local gap = 2
            for n = -R, R do for m = -R, R do
                local bx, by = (n + 2 * m) * s, (n - 2 * m) * s
                if bx > -3 * s and bx < w + 3 * s and by > -3 * s and by < h + 3 * s then
                    poly({ bx + gap, by + gap, bx + 2 * s - gap, by + gap, bx + 2 * s - gap, by + s - gap, bx + gap, by + s - gap }, P[n % 3 + 1])
                    local vx, vy = bx - 2 * s, by - s
                    poly({ vx + gap, vy + gap, vx + s - gap, vy + gap, vx + s - gap, vy + 2 * s - gap, vx + gap, vy + 2 * s - gap }, P[(n + 1) % 3 + 1])
                end
            end end
        else
            -- basketweave: 2x2 blocks of paired bricks, alternating direction
            local a = s * 2
            for r = 0, math.ceil(h / a) do for c = 0, math.ceil(w / a) do
                local x0, y0 = c * a, r * a
                local g = 3
                if (r + c) % 2 == 0 then
                    poly({ x0 + g, y0 + g, x0 + a - g, y0 + g, x0 + a - g, y0 + s - g, x0 + g, y0 + s - g }, P[1])
                    poly({ x0 + g, y0 + s + g, x0 + a - g, y0 + s + g, x0 + a - g, y0 + a - g, x0 + g, y0 + a - g }, P[2])
                else
                    poly({ x0 + g, y0 + g, x0 + s - g, y0 + g, x0 + s - g, y0 + a - g, x0 + g, y0 + a - g }, P[3])
                    poly({ x0 + s + g, y0 + g, x0 + a - g, y0 + g, x0 + a - g, y0 + a - g, x0 + s + g, y0 + a - g }, P[1])
                end
            end end
        end
    end
    G = K.game{ title = "Tessellations", color = K.C.teal, paint = paint, on_close = on_close, rows = {
        { { text = "Tiling…", callback = function() K.choose("Tiling", KINDS, function(i) kind = i; st:saveSetting("kind", i); st:flush(); G.set(KINDS[i]); G.redraw(true) end) end },
          { text = "Colours", callback = function() pal = pal % #PALS + 1; st:saveSetting("pal", pal); st:flush(); G.redraw(true) end },
          { text = "Bigger", callback = function() size = math.min(160, size + 15); st:saveSetting("size", size); st:flush(); G.redraw(true) end },
          { text = "Smaller", callback = function() size = math.max(25, size - 15); st:saveSetting("size", size); st:flush(); G.redraw(true) end } } } }
    G.set(KINDS[kind]); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_tessellations", is_doc_only = false }
