-- Chord Progressions: Generate chord progressions in any key with Roman numerals and moods
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chordprog = function(on_close)
    local K = require("ktkit")
    K.seed()
    local NOTES = { "C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B" }
    local PROGS = {
        { "Pop anthem", { 1, 5, 6, 4 } }, { "Doo-wop", { 1, 6, 4, 5 } }, { "Classic rock", { 1, 4, 5, 4 } }, { "Jazz ii–V–I", { 2, 5, 1, 1 } },
        { "Sad ballad", { 6, 4, 1, 5 } }, { "Canon", { 1, 5, 6, 3, 4, 1, 4, 5 } }, { "Blues (12 bar)", { 1, 1, 1, 1, 4, 4, 1, 1, 5, 4, 1, 5 } }, { "Andalusian", { 6, 5, 4, 3 } },
        { "Hopeful", { 4, 1, 5, 6 } }, { "Epic", { 6, 7, 1, 1 } },
    }
    local Q = { "", "m", "m", "", "", "m", "dim" }
    local ROMAN = { "I", "ii", "iii", "IV", "V", "vi", "vii°" }
    local IV = { 0, 2, 4, 5, 7, 9, 11 }
    local key, prog = 1, 1
    local G
    local function chord(deg) return NOTES[(key - 1 + IV[deg]) % 12 + 1] .. Q[deg] end
    local function paint(bb, x, y, w, h)
        local p = PROGS[prog]
        K.drawText(bb, p[1] .. " in " .. NOTES[key] .. " major", 40, x, y + 10, w, 60, K.C.navy, true)
        local n = #p[2]
        local per = math.min(4, n)
        local cw = math.floor(w / per)
        local ch = math.min(220, math.floor((h - 200) / math.ceil(n / per)))
        for i, d in ipairs(p[2]) do
            local cx, cy = x + ((i - 1) % per) * cw, y + 100 + math.floor((i - 1) / per) * (ch + 16)
            K.rbox(bb, cx + 8, cy, cw - 16, ch, K.LSEQ[d], K.SEQ[d], 4, 24)
            K.drawText(bb, chord(d), 60, cx + 8, cy + 10, cw - 16, ch * 0.6, K.BLACK, true)
            K.drawText(bb, ROMAN[d], 32, cx + 8, cy + ch * 0.6, cw - 16, ch * 0.35, K.SEQ[d], true)
        end
    end
    G = K.game{ title = "Chord Progressions", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Key −", callback = function() key = (key - 2) % 12 + 1; G.redraw() end }, { text = "Key +", callback = function() key = key % 12 + 1; G.redraw() end },
          { text = "Next style", callback = function() prog = prog % #PROGS + 1; G.redraw(true) end },
          { text = "Surprise", bg = K.C.lorange, callback = function() key = math.random(12); prog = math.random(#PROGS); G.redraw(true) end } } } }
    G.set("Colours match scale degrees across all progressions"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_chordprog", is_doc_only = false }
