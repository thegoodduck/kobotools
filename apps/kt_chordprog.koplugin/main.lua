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
    local key, prog, sel = 1, 1, 1
    local cards = {}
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
            K.rbox(bb, cx + 8, cy, cw - 16, ch, K.LSEQ[d], K.SEQ[d], i == sel and 8 or 3, 24)
            K.drawText(bb, chord(d), 60, cx + 8, cy + 10, cw - 16, ch * 0.6, K.BLACK, true)
            K.drawText(bb, ROMAN[d], 32, cx + 8, cy + ch * 0.6, cw - 16, ch * 0.35, K.SEQ[d], true)
            cards[i] = { cx - x, cy - y, cw, ch }
        end
        for i = n + 1, #cards do cards[i] = nil end
        -- the selected chord's notes on a two-octave keyboard
        if sel > n then sel = 1 end
        local d = p[2][sel]
        local root = (key - 1 + IV[d]) % 12
        local third = (Q[d] == "" and 4 or 3)
        local fifth = (Q[d] == "dim" and 6 or 7)
        local notes = { root, root + third, root + fifth }   -- semitones above the keyboard's first C
        local names = {}
        for k, v in ipairs(notes) do names[k] = NOTES[v % 12 + 1] end
        local ky = y + 100 + math.ceil(n / per) * (ch + 16) + 20
        K.drawText(bb, chord(d) .. "  =  " .. table.concat(names, " – "), 40, x, ky, w, 60, K.SEQ[d], true)
        ky = ky + 80
        local kh = math.min(300, y + h - ky - 200)
        if kh < 120 then return end
        local WHITE_ST = { 0, 2, 4, 5, 7, 9, 11 }
        local kw = math.floor((w - 40) / 14)
        local kx = x + math.floor((w - kw * 14) / 2)
        local on = {}
        for _, v in ipairs(notes) do on[v] = true end
        for o = 0, 1 do for i2, st in ipairs(WHITE_ST) do
            local semi = o * 12 + st
            local wx = kx + (o * 7 + i2 - 1) * kw
            K.box(bb, wx, ky, kw, kh, on[semi] and K.SEQ[d] or K.WHITE, K.BLACK, 2)
            if on[semi] then K.drawText(bb, NOTES[st + 1], 26, wx, ky + kh - 50, kw, 40, K.WHITE, true) end
        end end
        for o = 0, 1 do for i2, st in ipairs(WHITE_ST) do
            if st ~= 4 and st ~= 11 then        -- a black key sits after every white key except E and B
                local semi = o * 12 + st + 1
                local bx = kx + (o * 7 + i2) * kw - math.floor(kw * 0.3)
                K.box(bb, bx, ky, math.floor(kw * 0.6), math.floor(kh * 0.6), on[semi] and K.SEQ[d] or K.BLACK, K.BLACK, 2)
            end
        end end
        local ROLE = {
            "I · the tonic — home. Progressions feel finished when they land here.",
            "ii · the supertonic — a gentle step away, loves to lead into V.",
            "iii · the mediant — soft and dreamy, shares two notes with I.",
            "IV · the subdominant — lifts away from home; the 'amen' chord.",
            "V · the dominant — tension that wants to resolve back to I.",
            "vi · the relative minor — the sad twin of I, same notes but darker.",
            "vii° · the leading-tone chord — restless, pulls hard toward I.",
        }
        K.drawWrapped(bb, ROLE[d], 32, x + 30, ky + kh + 30, w - 60, K.BLACK)
    end
    local function tap(tx, ty)
        for i, c in ipairs(cards) do
            if tx >= c[1] and tx < c[1] + c[3] and ty >= c[2] and ty < c[2] + c[4] then sel = i; G.redraw() return end
        end
    end
    G = K.game{ title = "Chord Progressions", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Key −", callback = function() key = (key - 2) % 12 + 1; G.redraw() end }, { text = "Key +", callback = function() key = key % 12 + 1; G.redraw() end },
          { text = "Next style", callback = function() prog = prog % #PROGS + 1; sel = 1; G.redraw(true) end },
          { text = "Surprise", bg = K.C.lorange, callback = function() key = math.random(12); prog = math.random(#PROGS); sel = 1; G.redraw(true) end } } } }
    G.set("Tap a chord to see its notes on the keyboard"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_chordprog", is_doc_only = false }
