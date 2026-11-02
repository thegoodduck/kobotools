-- Melody Writer: Write simple melodies on a music staff with coloured notes; see note names
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.melody = function(on_close)
    local K = require("ktkit")
    local st = K.settings("melody")
    local notes = st:readSetting("notes") or { 1, 3, 5, 3, 1 }
    local NAMES = { "C", "D", "E", "F", "G", "A", "B", "C'", "D'", "E'", "F'", "G'" }
    local COLS = { K.C.red, K.C.orange, K.C.yellow, K.C.green, K.C.teal, K.C.blue, K.C.purple, K.C.red, K.C.orange, K.C.yellow, K.C.green, K.C.teal }
    local G
    local function save() st:saveSetting("notes", notes); st:flush() end
    local function geo(h) local top = 120; local gap = math.floor((h - 300) / 10); return top, gap end
    local function paint(bb, x, y, w, h)
        local top, gap = geo(h)
        -- staff: lines for E4 G4 B4 D5 F5 (notes 3,5,7,9,11) -> y positions
        local function ny(n) return y + top + (11 - n) * gap / 2 * 1.0 + gap * 2 end
        for _, n in ipairs({ 3, 5, 7, 9, 11 }) do K.fill(bb, x, ny(n), w, 3, K.BLACK) end
        K.drawText(bb, "♪", gap * 4, x, ny(11) - gap, 120, gap * 6, K.BLACK)
        local step = math.floor((w - 160) / 16)
        for i, n in ipairs(notes) do
            if i > 16 then break end
            local nx = x + 150 + (i - 1) * step + step / 2
            if n == 1 then K.fill(bb, nx - gap, ny(1), gap * 2, 3, K.BLACK) end
            local nr = math.floor(math.min(gap * 0.5, step * 0.38))
        K.circle(bb, nx, ny(n), nr, COLS[n])
            K.fill(bb, nx + nr - 3, ny(n) - gap * 3, 4, gap * 3, K.BLACK)
            K.drawText(bb, NAMES[n], 24, nx - step / 2, y + h - 140, step, 40, COLS[n], true)
        end
    end
    local function tap(tx, ty)
        local top, gap = geo(G.bh)
        local n = math.floor(11 - ((ty - top - gap * 2) / (gap / 2)) + 0.5)
        n = K.clamp(n, 1, 12)
        local step = math.floor((G.bw - 160) / 16)
        local i = math.floor((tx - 150) / step) + 1
        if i < 1 then return end
        if i <= #notes then notes[i] = n elseif #notes < 16 then notes[#notes + 1] = n end
        save(); G.set("Notes: " .. #notes .. "/16"); G.redraw()
    end
    G = K.game{ title = "Melody Writer", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function() table.remove(notes); save(); G.redraw() end }, { text = "Clear", callback = function() notes = {}; save(); G.redraw(true) end },
          { text = "Tunes", callback = function() K.choose("Load a tune", { "Twinkle Twinkle", "Ode to Joy", "Mary had a little lamb", "Frère Jacques" }, function(i)
                notes = ({ { 1, 1, 5, 5, 6, 6, 5, 4, 4, 3, 3, 2, 2, 1 }, { 3, 3, 4, 5, 5, 4, 3, 2, 1, 1, 2, 3, 3, 2, 2 }, { 3, 2, 1, 2, 3, 3, 3, 2, 2, 2, 3, 5, 5 }, { 1, 2, 3, 1, 1, 2, 3, 1, 3, 4, 5, 3, 4, 5 } })[i]
                save(); G.redraw(true) end) end },
          { text = "Names", callback = function() local t = {} for i, n in ipairs(notes) do t[i] = NAMES[n] end K.viewer("Note names", table.concat(t, " "), { font_size = 34 }) end } } } }
    G.set("Tap on the staff to place notes (left to right)"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_melody", is_doc_only = false }
