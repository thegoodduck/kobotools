-- Space-Filling Curves: Hilbert, Peano, dragon, Gosper and Koch curves drawn in rainbow colours; step up the order
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.curves = function(on_close)
    local K = require("ktkit")
    local st = K.settings("curves")
    local s = st:readSetting("s") or { kind = 1, order = 5 }
    local KINDS = {
        { "Hilbert curve", "A", { A = "+BF-AFA-FB+", B = "-AF+BFB+FA-" }, 90, 7 },
        { "Dragon curve", "FX", { X = "X+YF+", Y = "-FX-Y" }, 90, 13 },
        { "Gosper curve", "A", { A = "A-B--B+A++AA+B-", B = "+A-BB--B-A++A+B" }, 60, 4 },
        { "Koch snowflake", "F--F--F", { F = "F+F--F+F" }, 60, 5 },
        { "Sierpinski arrowhead", "A", { A = "B-A-B", B = "A+B+A" }, 60, 8 },
        { "Peano curve", "X", { X = "XFYFX+F+YFXFY-F-XFYFX", Y = "YFXFY-F-XFYFX+F+YFXFY" }, 90, 4 },
    }
    local G
    local function save() st:saveSetting("s", s); st:flush(); if G then G.set(string.format("%s · order %d", KINDS[s.kind][1], math.min(s.order, KINDS[s.kind][5]))) end end
    local function expand(k, n)
        local str = k[2]
        for _ = 1, n do str = str:gsub("%a", function(c) return k[3][c] or c end) end
        return str
    end
    local function paint(bb, x, y, w, h)
        local k = KINDS[s.kind]
        local n = math.min(s.order, k[5])
        local str = expand(k, n)
        local ang, a = math.rad(k[4]), 0
        local px, py = 0, 0
        local pts = { { 0, 0 } }
        for i = 1, #str do
            local c = str:sub(i, i)
            if c == "F" or ((s.kind == 3 or s.kind == 5) and (c == "A" or c == "B")) then px, py = px + math.cos(a), py + math.sin(a); pts[#pts + 1] = { px, py }
            elseif c == "+" then a = a + ang elseif c == "-" then a = a - ang end
        end
        local minx, maxx, miny, maxy = math.huge, -math.huge, math.huge, -math.huge
        for _, p in ipairs(pts) do minx = math.min(minx, p[1]); maxx = math.max(maxx, p[1]); miny = math.min(miny, p[2]); maxy = math.max(maxy, p[2]) end
        local sc = math.min((w - 40) / math.max(1e-9, maxx - minx), (h - 40) / math.max(1e-9, maxy - miny))
        local ox, oy = x + (w - (maxx - minx) * sc) / 2 - minx * sc, y + (h - (maxy - miny) * sc) / 2 - miny * sc
        K.fill(bb, x, y, w, h, K.WHITE)
        local th = math.max(2, math.min(6, math.floor(sc / 4)))
        for i = 2, #pts do
            local t = i / #pts
            local hh = t * 6
            local j = math.floor(hh) % 6
            local f = hh - math.floor(hh)
            local q, p2 = math.floor(230 * (1 - f)), math.floor(230 * f)
            local c = ({ { 230, p2, 0 }, { q, 230, 0 }, { 0, 230, p2 }, { 0, q, 230 }, { p2, 0, 230 }, { 230, 0, q } })[j + 1]
            K.line(bb, ox + pts[i - 1][1] * sc, oy + pts[i - 1][2] * sc, ox + pts[i][1] * sc, oy + pts[i][2] * sc, th, K.rgb(c[1], c[2], c[3]))
        end
    end
    G = K.game{ title = "Space-Filling Curves", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "Curve…", callback = function() local o = {} for i, k in ipairs(KINDS) do o[i] = k[1] end K.choose("Curve", o, function(i) s.kind = i; s.order = math.max(1, KINDS[i][5] - 1); save(); G.redraw(true) end) end },
          { text = "Order −", callback = function() s.order = math.max(1, s.order - 1); save(); G.redraw(true) end },
          { text = "Order +", callback = function() s.order = math.min(KINDS[s.kind][5], s.order + 1); save(); G.redraw(true) end } } } }
    save(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_curves", is_doc_only = false }
