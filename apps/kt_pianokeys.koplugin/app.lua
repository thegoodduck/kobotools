-- Piano Keys: A two-octave keyboard with note names, frequencies and MIDI numbers; tap keys to learn the notes
return function(on_close)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
    local st = K.settings("pianokeys")
    local oct = st:readSetting("oct", 4)
    local sel
    local NAMES = { "C", "C#/Db", "D", "D#/Eb", "E", "F", "F#/Gb", "G", "G#/Ab", "A", "A#/Bb", "B" }
    local WHITE_IDX = { 0, 2, 4, 5, 7, 9, 11 }
    local BLACK_POS = { [1] = 1, [3] = 2, [6] = 4, [8] = 5, [10] = 6 }
    local G
    local function freq(midi) return 440 * 2 ^ ((midi - 69) / 12) end
    local function geom(w, h) local ww = math.floor((w - 40) / 14); return ww, math.floor(h * 0.45) end
    local function paint(bb, x, y, w, h)
        local ww, kh = geom(w, h)
        local ox, oy = x + 20, y + 20
        for o = 0, 1 do for i, semi in ipairs(WHITE_IDX) do
            local idx = o * 7 + i - 1
            local midi = (oct + 1 + o) * 12 + semi
            local isSel = sel == midi
            K.rbox(bb, ox + idx * ww, oy, ww - 2, kh, isSel and K.C.lyellow or K.WHITE, K.DARK, 2, 6)
            K.drawText(bb, NAMES[semi + 1] .. (oct + o), 18, ox + idx * ww, oy + kh - 40, ww, 30, semi == 0 and K.C.red or K.DARK, semi == 0)
        end end
        for o = 0, 1 do for semi, pos in pairs(BLACK_POS) do
            local midi = (oct + 1 + o) * 12 + semi
            local bx = ox + (o * 7 + pos) * ww - ww * 0.32
            K.rrect(bb, bx, oy, ww * 0.64, kh * 0.6, sel == midi and K.C.orange or K.BLACK, 6)
        end end
        if sel then
            local semi = sel % 12
            local ty = oy + kh + 40
            K.drawText(bb, NAMES[semi + 1] .. (math.floor(sel / 12) - 1), 70, x, ty, w, 90, K.C.navy, true)
            K.drawText(bb, string.format("%s Hz  ·  MIDI %d", K.fmt(freq(sel), 2), sel), 34, x, ty + 100, w, 44, K.BLACK, true)
            K.drawText(bb, sel == 69 and "Concert pitch A — orchestras tune to this" or (sel == 60 and "Middle C" or ""), 26, x, ty + 156, w, 36, K.C.green)
        else K.drawText(bb, "Tap a key", 36, x, oy + kh + 80, w, 50, K.GRAY) end
    end
    local function tap(tx, ty)
        local ww, kh = geom(G.bw, G.bh)
        local lx, ly = tx - 20, ty - 20
        if ly < 0 or ly > kh then return end
        if ly < kh * 0.6 then
            for o = 0, 1 do for semi, pos in pairs(BLACK_POS) do
                local bx = (o * 7 + pos) * ww - ww * 0.32
                if lx >= bx and lx <= bx + ww * 0.64 then sel = (oct + 1 + o) * 12 + semi; G.redraw() return end
            end end
        end
        local idx = math.floor(lx / ww)
        if idx >= 0 and idx < 14 then sel = (oct + 1 + math.floor(idx / 7)) * 12 + WHITE_IDX[idx % 7 + 1]; G.redraw() end
    end
    G = K.game{ title = "Piano Keys", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Octave −", callback = function() oct = math.max(0, oct - 1); st:saveSetting("oct", oct); st:flush(); G.redraw() end },
          { text = "Octave +", callback = function() oct = math.min(7, oct + 1); st:saveSetting("oct", oct); st:flush(); G.redraw() end },
          { text = "Find note…", callback = function() K.input("Frequency in Hz", "e.g. 261.6", function(t) local f = typed(t, "Frequency in Hz"); if f and f > 8 then sel = math.floor(69 + 12 * math.log(f / 440) / math.log(2) + 0.5); oct = math.max(0, math.min(7, math.floor(sel / 12) - 1)); G.redraw() end end, "", true) end } } } }
    G.set("Equal temperament, A4 = 440 Hz"); G.show()
end
