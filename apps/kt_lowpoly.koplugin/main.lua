-- Low-Poly Art: Faceted triangle art: random points triangulated and shaded like a sunset, ocean or mountain
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lowpoly = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("lowpoly")
    local n = st:readSetting("n", 160)
    local scene = st:readSetting("scene", 1)
    local SCENES = { "Sunset", "Ocean", "Mountains", "Aurora", "Candy" }
    local tris, pts
    local G
    local function sceneCol(u, v)
        if scene == 1 then
            if v > 0.7 then return 40 + math.floor(30 * u), 30, 70 + math.floor(40 * v) end
            local t = v / 0.7
            return 250 - math.floor(40 * t), math.floor(210 - 150 * t), math.floor(90 + 40 * t)
        elseif scene == 2 then return math.floor(20 + 40 * u), math.floor(150 - 90 * v), math.floor(220 - 90 * v)
        elseif scene == 3 then
            local ridge = 0.55 - 0.3 * math.max(0, 1 - math.abs(u - 0.4) * 2.5)
            if v < ridge then return math.floor(150 + 80 * v), math.floor(200 + 40 * v), 250 end
            if v < ridge + 0.08 then return 245, 245, 250 end
            return math.floor(90 - 40 * v), math.floor(110 - 30 * v), math.floor(130 - 40 * v)
        elseif scene == 4 then
            local band = math.sin(u * 6 + v * 3) * 0.5 + 0.5
            return math.floor(20 + 60 * band), math.floor(60 + 180 * band * (1 - v)), math.floor(90 + 80 * v)
        else return math.floor(240 - 60 * v), math.floor(140 + 90 * u), math.floor(200 + 50 * (1 - u)) end
    end
    local function triangulate(P)
        -- Bowyer–Watson
        local big = { { -1e4, -1e4 }, { 3e4, -1e4 }, { -1e4, 3e4 } }
        local all = {}
        for _, p in ipairs(P) do all[#all + 1] = p end
        local base = #all
        all[base + 1], all[base + 2], all[base + 3] = big[1], big[2], big[3]
        local function circ(a, b, c)
            local ax, ay, bx, by, cx, cy = all[a][1], all[a][2], all[b][1], all[b][2], all[c][1], all[c][2]
            local d = 2 * (ax * (by - cy) + bx * (cy - ay) + cx * (ay - by))
            if d == 0 then return 0, 0, -1 end
            local ux = ((ax * ax + ay * ay) * (by - cy) + (bx * bx + by * by) * (cy - ay) + (cx * cx + cy * cy) * (ay - by)) / d
            local uy = ((ax * ax + ay * ay) * (cx - bx) + (bx * bx + by * by) * (ax - cx) + (cx * cx + cy * cy) * (bx - ax)) / d
            return ux, uy, (ax - ux) ^ 2 + (ay - uy) ^ 2
        end
        local T = { { base + 1, base + 2, base + 3 } }
        T[1].cx, T[1].cy, T[1].r2 = circ(base + 1, base + 2, base + 3)
        for i = 1, base do
            local px, py = all[i][1], all[i][2]
            local bad, keep = {}, {}
            for _, t in ipairs(T) do
                if (px - t.cx) ^ 2 + (py - t.cy) ^ 2 < t.r2 then bad[#bad + 1] = t else keep[#keep + 1] = t end
            end
            local edges = {}
            for _, t in ipairs(bad) do
                for _, e in ipairs({ { t[1], t[2] }, { t[2], t[3] }, { t[3], t[1] } }) do
                    local k = math.min(e[1], e[2]) * 100000 + math.max(e[1], e[2])
                    if edges[k] then edges[k].dup = true else edges[k] = { e[1], e[2] } end
                end
            end
            for _, e in pairs(edges) do
                if not e.dup then
                    local t = { e[1], e[2], i }
                    t.cx, t.cy, t.r2 = circ(e[1], e[2], i)
                    keep[#keep + 1] = t
                end
            end
            T = keep
        end
        local out = {}
        for _, t in ipairs(T) do if t[1] <= base and t[2] <= base and t[3] <= base then out[#out + 1] = t end end
        return out, all
    end
    local function gen(w, h)
        local P = { { 0, 0 }, { w, 0 }, { 0, h }, { w, h } }
        for i = 1, 8 do P[#P + 1] = { w * i / 9, 0 }; P[#P + 1] = { w * i / 9, h }; P[#P + 1] = { 0, h * i / 9 }; P[#P + 1] = { w, h * i / 9 } end
        for _ = 1, n do P[#P + 1] = { math.random() * w, math.random() * h } end
        tris, pts = triangulate(P)
        for _, t in ipairs(tris) do t.j = math.random(-12, 12) end
    end
    local function paint(bb, x, y, w, h)
        if not tris then gen(w, h) end
        for _, t in ipairs(tris) do
            local a, b, c = pts[t[1]], pts[t[2]], pts[t[3]]
            local u, v = (a[1] + b[1] + c[1]) / 3 / w, (a[2] + b[2] + c[2]) / 3 / h
            local r, g, bl = sceneCol(u, v)
            local j = t.j or 0
            K.poly(bb, { x + a[1], y + a[2], x + b[1], y + b[2], x + c[1], y + c[2] }, K.rgb(K.clamp(r + j, 0, 255), K.clamp(g + j, 0, 255), K.clamp(bl + j, 0, 255)))
        end
    end
    G = K.game{ title = "Low-Poly Art", color = K.C.teal, paint = paint, on_close = on_close, rows = {
        { { text = "New", callback = function() tris = nil; G.redraw(true) end },
          { text = "Fewer", callback = function() n = math.max(30, n - 50); st:saveSetting("n", n); st:flush(); tris = nil; G.set(n .. " points"); G.redraw(true) end },
          { text = "More", callback = function() n = math.min(600, n + 60); st:saveSetting("n", n); st:flush(); tris = nil; G.set(n .. " points"); G.redraw(true) end },
          { text = "Scene…", callback = function() K.choose("Scene", SCENES, function(i) scene = i; st:saveSetting("scene", i); st:flush(); G.set(SCENES[i]); G.redraw(true) end) end } } } }
    G.set(SCENES[scene] .. " · " .. n .. " points, Delaunay triangulated"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lowpoly", is_doc_only = false }
