-- Rangoli: Draw symmetric rangoli designs on a dot grid: every line is mirrored eight ways, then fill with colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.rangoli = function(on_close)
    local K = require("ktkit")
    local st = K.settings("rangoli")
    local s = st:readSetting("s") or { lines = {}, fills = {}, col = 1 }
    local N = 9
    local last
    local G
    local COLS = { K.C.red, K.C.orange, K.C.yellow, K.C.pink, K.C.purple, K.C.blue, K.C.green, K.C.teal }
    local function save() st:saveSetting("s", s); st:flush() end
    local function geom(w, h) local cell = math.floor(math.min(w, h - 120) / N); return cell, math.floor((w - cell * (N - 1)) / 2), math.floor((h - 120 - cell * (N - 1)) / 2) end
    local function sym(r, c)
        -- 8 symmetric images around the centre (dihedral group of the square)
        local m = (N + 1) / 2
        local dr, dc = r - m, c - m
        local out = {}
        for _, t in ipairs({ { dr, dc }, { -dr, dc }, { dr, -dc }, { -dr, -dc }, { dc, dr }, { -dc, dr }, { dc, -dr }, { -dc, -dr } }) do out[#out + 1] = { m + t[1], m + t[2] } end
        return out
    end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h - 120, K.rgb(0x5A, 0x2A, 0x1A))
        local function P(r, c) return x + ox + (c - 1) * cell, y + oy + (r - 1) * cell end
        for _, f in ipairs(s.fills) do
            for _, p in ipairs(sym(f[1], f[2])) do local px, py = P(p[1], p[2]); K.circle(bb, px, py, cell * 0.42, COLS[f[3]]) end
        end
        for _, l in ipairs(s.lines) do
            local a, b = sym(l[1], l[2]), sym(l[3], l[4])
            for k = 1, 8 do
                local x1, y1 = P(a[k][1], a[k][2])
                local x2, y2 = P(b[k][1], b[k][2])
                K.line(bb, x1, y1, x2, y2, 6, COLS[l[5]])
            end
        end
        for r = 1, N do for c = 1, N do local px, py = P(r, c); K.circle(bb, px, py, 5, K.WHITE) end end
        if last then local px, py = P(last[1], last[2]); K.ring(bb, px, py, 16, K.C.yellow, 4) end
        local sw = math.floor((w - 40) / #COLS)
        for i, c in ipairs(COLS) do
            K.rrect(bb, x + 20 + (i - 1) * sw + 6, y + h - 100, sw - 12, 80, c, 14)
            if i == s.col then K.border(bb, x + 20 + (i - 1) * sw + 2, y + h - 104, sw - 4, 88, 6, K.BLACK, 16) end
        end
    end
    local mode = "line"
    local function tap(tx, ty)
        local cell, ox, oy = geom(G.bw, G.bh)
        if ty > G.bh - 110 then
            local i = math.floor((tx - 20) / math.floor((G.bw - 40) / #COLS)) + 1
            if COLS[i] then s.col = i; save(); G.redraw() end
            return
        end
        local c, r = math.floor((tx - ox) / cell + 0.5) + 1, math.floor((ty - oy) / cell + 0.5) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        if mode == "fill" then s.fills[#s.fills + 1] = { r, c, s.col }; save(); G.redraw() return end
        if last and not (last[1] == r and last[2] == c) then s.lines[#s.lines + 1] = { last[1], last[2], r, c, s.col } end
        last = { r, c }
        save(); G.redraw()
    end
    G = K.game{ title = "Rangoli", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Mode: lines", callback = function() mode = mode == "line" and "fill" or "line"; last = nil; K.setBtn(G.buttons[1][1], mode == "line" and "Mode: lines" or "Mode: dots"); G.redraw() end },
          { text = "Lift pen", callback = function() last = nil; G.redraw() end },
          { text = "Undo", callback = function() if mode == "fill" then table.remove(s.fills) else table.remove(s.lines) end save(); G.redraw() end },
          { text = "Clear", callback = function() K.confirm("Clear the design?", function() s.lines, s.fills, last = {}, {}, nil; save(); G.redraw(true) end, "Clear") end } } } }
    G.set("Tap dots one after another; every stroke is mirrored 8 ways"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_rangoli", is_doc_only = false }
