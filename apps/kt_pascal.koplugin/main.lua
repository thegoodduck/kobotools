-- Pascal's Triangle: Pascal's triangle coloured by remainders: watch Sierpinski triangles appear; tap a number
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pascal = function(on_close)
    local K = require("ktkit")
    local st = K.settings("pascal")
    local mod = st:readSetting("mod", 2)
    local rows = st:readSetting("rows", 32)
    local sel
    local G
    local function tri(R)
        local t = { { 1 } }
        for r = 2, R do local p, row = t[r - 1], {} for c = 1, r do row[c] = (p[c - 1] or 0) + (p[c] or 0) end t[r] = row end
        return t
    end
    local function paint(bb, x, y, w, h)
        local t = tri(rows)
        local cell = math.floor(math.min(w / rows, (h - 80) / rows))
        for r = 1, rows do
            local rowx = x + (w - r * cell) / 2
            for c = 1, r do
                local v = t[r][c]
                local m = v % mod
                local col = m == 0 and K.rgb(0xF4, 0xF4, 0xF8) or K.SEQ[(m - 1) % #K.SEQ + 1]
                K.fill(bb, rowx + (c - 1) * cell, y + (r - 1) * cell, cell - 1, cell - 1, col)
                if cell >= 40 and v < 1e6 then K.drawText(bb, K.fmt(v, 0), math.floor(cell * 0.32), rowx + (c - 1) * cell, y + (r - 1) * cell, cell, cell, m == 0 and K.GRAY or K.WHITE) end
                if sel and sel[1] == r and sel[2] == c then K.border(bb, rowx + (c - 1) * cell - 2, y + (r - 1) * cell - 2, cell + 3, cell + 3, 4, K.BLACK) end
            end
        end
        if sel then
            local v = t[sel[1]][sel[2]]
            K.drawText(bb, string.format("Row %d, position %d: C(%d,%d) = %s", sel[1] - 1, sel[2] - 1, sel[1] - 1, sel[2] - 1, string.format("%.0f", v)), 26, x, y + h - 60, w, 40, K.C.navy, true)
        else
            K.drawText(bb, "Coloured cells are not divisible by " .. mod .. " — the pattern is a fractal", 22, x, y + h - 60, w, 40, K.DARK)
        end
    end
    local function tap(tx, ty)
        local cell = math.floor(math.min(G.bw / rows, (G.bh - 80) / rows))
        local r = math.floor(ty / cell) + 1
        if r < 1 or r > rows then return end
        local c = math.floor((tx - (G.bw - r * cell) / 2) / cell) + 1
        if c >= 1 and c <= r then sel = { r, c }; G.redraw() end
    end
    G = K.game{ title = "Pascal's Triangle", color = K.C.purple, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Mod −", callback = function() mod = math.max(2, mod - 1); st:saveSetting("mod", mod); st:flush(); G.set("Colouring remainders mod " .. mod); G.redraw(true) end },
          { text = "Mod +", callback = function() mod = math.min(12, mod + 1); st:saveSetting("mod", mod); st:flush(); G.set("Colouring remainders mod " .. mod); G.redraw(true) end },
          { text = "Rows", callback = function() rows = ({ [8] = 16, [16] = 32, [32] = 64, [64] = 8 })[rows] or 16; st:saveSetting("rows", rows); st:flush(); sel = nil; G.redraw(true) end } } } }
    G.set("Colouring remainders mod " .. mod); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pascal", is_doc_only = false }
