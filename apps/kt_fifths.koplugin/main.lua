-- Circle of Fifths: Interactive circle of fifths: keys, relative minors, key signatures and chords
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.fifths = function(on_close)
    local K = require("ktkit")
    local MAJ = { "C", "G", "D", "A", "E", "B", "F♯", "D♭", "A♭", "E♭", "B♭", "F" }
    local MIN = { "Am", "Em", "Bm", "F♯m", "C♯m", "G♯m", "D♯m", "B♭m", "Fm", "Cm", "Gm", "Dm" }
    local SIG = { "no ♯/♭", "1♯", "2♯", "3♯", "4♯", "5♯", "6♯", "5♭", "4♭", "3♭", "2♭", "1♭" }
    local NOTES = { "C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B" }
    local IDX = { C = 1, G = 8, D = 3, A = 10, E = 5, B = 12, ["F♯"] = 7, ["D♭"] = 2, ["A♭"] = 9, ["E♭"] = 4, ["B♭"] = 11, F = 6 }
    local sel = 1
    local G
    local function hsl(h)
        local function f(n) local k = (n + h / 30) % 12; local a = 0.75 * math.min(0.6, 0.4); return math.floor(255 * (0.6 - a * math.max(-1, math.min(k - 3, 9 - k, 1))) + 0.5) end
        return K.rgb(f(0), f(8), f(4))
    end
    local function paint(bb, x, y, w, h)
        local R = math.floor(math.min(w, h * 0.66) / 2) - 10
        local cx, cy = x + w / 2, y + R + 10
        for i = 1, 12 do
            local a0, a1 = math.rad((i - 1.5) * 30 - 90), math.rad((i - 0.5) * 30 - 90)
            local col = hsl((i - 1) * 30)
            local hl = (i == sel) or (i == sel % 12 + 1) or (i == (sel - 2) % 12 + 1)
            K.poly(bb, { cx + R * math.cos(a0), cy + R * math.sin(a0), cx + R * math.cos(a1), cy + R * math.sin(a1), cx + R * 0.62 * math.cos(a1), cy + R * 0.62 * math.sin(a1), cx + R * 0.62 * math.cos(a0), cy + R * 0.62 * math.sin(a0) }, col)
            K.poly(bb, { cx + R * 0.62 * math.cos(a0), cy + R * 0.62 * math.sin(a0), cx + R * 0.62 * math.cos(a1), cy + R * 0.62 * math.sin(a1), cx + R * 0.36 * math.cos(a1), cy + R * 0.36 * math.sin(a1), cx + R * 0.36 * math.cos(a0), cy + R * 0.36 * math.sin(a0) }, hl and K.C.lyellow or K.WHITE)
            local am = math.rad((i - 1) * 30 - 90)
            K.drawText(bb, MAJ[i], i == sel and 46 or 36, cx + R * 0.81 * math.cos(am) - 50, cy + R * 0.81 * math.sin(am) - 30, 100, 60, K.BLACK, true)
            K.drawText(bb, MIN[i], 24, cx + R * 0.49 * math.cos(am) - 50, cy + R * 0.49 * math.sin(am) - 20, 100, 40, K.DARK, i == sel)
            if hl then K.ring(bb, cx + R * 0.81 * math.cos(am), cy + R * 0.81 * math.sin(am), 46, i == sel and K.C.red or K.C.orange, 5) end
        end
        K.circle(bb, cx, cy, R * 0.36, K.WHITE)
        K.drawText(bb, SIG[sel], 30, cx - R * 0.36, cy - 30, R * 0.72, 60, K.C.navy, true)
        local root = IDX[MAJ[sel]]
        local scale = {}
        for _, iv in ipairs({ 0, 2, 4, 5, 7, 9, 11 }) do scale[#scale + 1] = NOTES[(root - 1 + iv) % 12 + 1] end
        local q = { "", "m", "m", "", "", "m", "dim" }
        local chords = {} for i = 1, 7 do chords[i] = scale[i] .. q[i] end
        local yy = cy + R + 20
        K.drawText(bb, MAJ[sel] .. " major  ·  relative minor " .. MIN[sel], 34, x, yy, w, 50, K.BLACK, true)
        K.drawText(bb, "Scale: " .. table.concat(scale, " "), 28, x, yy + 54, w, 44, K.DARK)
        K.drawText(bb, "I ii iii IV V vi vii°: " .. table.concat(chords, "  "), 26, x, yy + 100, w, 44, K.C.green, true)
        K.drawText(bb, "Neighbours (orange) = closest keys; I–IV–V are highlighted", 22, x, yy + 146, w, 34, K.DARK)
    end
    G = K.game{ title = "Circle of Fifths", color = K.C.purple, paint = paint, on_close = on_close,
        tap = function(tx, ty)
            local R = math.floor(math.min(G.bw, G.bh * 0.66) / 2) - 10
            local a = math.deg(math.atan2(ty - (R + 10), tx - G.bw / 2)) + 90
            sel = math.floor(((a + 15) % 360) / 30) + 1
            G.redraw()
        end,
        rows = { { { text = "◀ Fourth", callback = function() sel = (sel - 2) % 12 + 1; G.redraw() end }, { text = "Fifth ▶", callback = function() sel = sel % 12 + 1; G.redraw() end } } } }
    G.set("Tap a key on the circle"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_fifths", is_doc_only = false }
