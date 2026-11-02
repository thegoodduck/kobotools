-- Music Scales: Piano keyboard showing any scale or chord in any key, with note names
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.scales = function(on_close)
    local K = require("ktkit")
    local NOTES = { "C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B" }
    local SC = { { "Major", { 0, 2, 4, 5, 7, 9, 11 } }, { "Natural minor", { 0, 2, 3, 5, 7, 8, 10 } }, { "Harmonic minor", { 0, 2, 3, 5, 7, 8, 11 } },
        { "Major pentatonic", { 0, 2, 4, 7, 9 } }, { "Minor pentatonic", { 0, 3, 5, 7, 10 } }, { "Blues", { 0, 3, 5, 6, 7, 10 } }, { "Dorian", { 0, 2, 3, 5, 7, 9, 10 } },
        { "Mixolydian", { 0, 2, 4, 5, 7, 9, 10 } }, { "Major chord", { 0, 4, 7 } }, { "Minor chord", { 0, 3, 7 } }, { "Dominant 7th", { 0, 4, 7, 10 } }, { "Major 7th", { 0, 4, 7, 11 } },
        { "Minor 7th", { 0, 3, 7, 10 } }, { "Diminished", { 0, 3, 6 } }, { "Augmented", { 0, 4, 8 } } }
    local key, sc = 1, 1
    local G
    local function inScale(n)
        for i, iv in ipairs(SC[sc][2]) do if (key - 1 + iv) % 12 == n % 12 then return i end end
    end
    local function paint(bb, x, y, w, h)
        local octs = 2
        local whites = 7 * octs + 1
        local ww = math.floor(w / whites)
        local kh = math.floor(h * 0.55)
        local wmap = { 0, 2, 4, 5, 7, 9, 11 }
        for i = 0, whites - 1 do
            local n = wmap[i % 7 + 1] + 12 * math.floor(i / 7)
            local deg = inScale(n)
            K.box(bb, x + i * ww, y, ww, kh, deg and (deg == 1 and K.C.lred or K.C.lblue) or K.WHITE, K.BLACK, 2)
            if deg then K.circle(bb, x + i * ww + math.floor(ww / 2), y + kh - 60, math.floor(ww * 0.32), deg == 1 and K.C.red or K.C.blue) end
            K.drawText(bb, NOTES[n % 12 + 1], 22, x + i * ww, y + kh - 34, ww, 30, K.BLACK)
        end
        local bpos = { 1, 2, 4, 5, 6 }
        local bnote = { 1, 3, 6, 8, 10 }
        for o = 0, octs - 1 do
            for k = 1, 5 do
                local n = bnote[k] + 12 * o
                local bx = x + (o * 7 + bpos[k]) * ww - math.floor(ww * 0.3)
                local deg = inScale(n)
                K.fill(bb, bx, y, math.floor(ww * 0.6), math.floor(kh * 0.6), deg and (deg == 1 and K.C.red or K.C.navy) or K.BLACK)
                if deg then K.circle(bb, bx + math.floor(ww * 0.3), y + math.floor(kh * 0.6) - 30, math.floor(ww * 0.2), K.WHITE) end
            end
        end
        local names = {}
        for _, iv in ipairs(SC[sc][2]) do names[#names + 1] = NOTES[(key - 1 + iv) % 12 + 1] end
        K.drawText(bb, NOTES[key] .. " " .. SC[sc][1], 50, x, y + kh + 30, w, 70, K.C.navy, true)
        K.drawText(bb, table.concat(names, "  –  "), 40, x, y + kh + 110, w, 60, K.BLACK, true)
        if #SC[sc][2] == 7 then
            local q = { "", "m", "m", "", "", "m", "°" }
            if sc == 2 then q = { "m", "°", "", "m", "m", "", "" } end
            if sc <= 2 then
                local ch = {} for i = 1, 7 do ch[i] = names[i] .. q[i] end
                K.drawText(bb, "Chords: " .. table.concat(ch, "  "), 30, x, y + kh + 190, w, 50, K.C.green, true)
            end
        end
    end
    G = K.game{ title = "Music Scales", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Key −", callback = function() key = (key - 2) % 12 + 1; G.redraw() end }, { text = "Key +", callback = function() key = key % 12 + 1; G.redraw() end },
          { text = "Scale ◀", callback = function() sc = (sc - 2) % #SC + 1; G.redraw() end }, { text = "Scale ▶", callback = function() sc = sc % #SC + 1; G.redraw() end },
          { text = "Pick…", callback = function() local n = {} for i, s in ipairs(SC) do n[i] = s[1] end K.choose("Scale / chord", n, function(i) sc = i; G.redraw() end) end } } } }
    G.set("Red = root, blue = other notes"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_scales", is_doc_only = false }
