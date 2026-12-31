-- Times Tables: A colour multiplication grid to 12×12: tap any square for the fact; quiz mode with streaks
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
    K.seed()
    local st = K.settings("timestable")
    local best = st:readSetting("best", 0)
    local sel, quiz, streak, G
    local function paint(bb, x, y, w, h)
        local n = 13
        local cell = math.floor(math.min(w, h - 160) / n)
        local ox, oy = x + math.floor((w - cell * n) / 2), y + 10
        for r = 0, 12 do for c = 0, 12 do
            local px, py = ox + c * cell, oy + r * cell
            if r == 0 and c == 0 then K.fill(bb, px, py, cell, cell, K.DARK); K.drawText(bb, "×", math.floor(cell * 0.5), px, py, cell, cell, K.WHITE, true)
            elseif r == 0 or c == 0 then
                local v = r == 0 and c or r
                local hl = sel and ((r == 0 and c == sel[2]) or (c == 0 and r == sel[1]))
                K.fill(bb, px, py, cell, cell, hl and K.C.orange or K.C.navy)
                K.drawText(bb, tostring(v), math.floor(cell * 0.45), px, py, cell, cell, K.WHITE, true)
            else
                local v = r * c
                local col = K.LSEQ[(math.max(r, c) - 1) % #K.LSEQ + 1] or K.WHITE
                local hl = sel and (r == sel[1] or c == sel[2])
                if sel and r == sel[1] and c == sel[2] then col = K.C.yellow elseif hl then col = K.rgb(0xFF, 0xF0, 0xD0) end
                K.box(bb, px, py, cell, cell, col, K.WHITE, 1)
                if not quiz or not (quiz[1] == r and quiz[2] == c) then K.drawText(bb, tostring(v), math.floor(cell * (v >= 100 and 0.32 or 0.4)), px, py, cell, cell, K.BLACK) end
            end
        end end
        local ty = oy + n * cell + 20
        if quiz then
            K.drawText(bb, quiz[1] .. " × " .. quiz[2] .. " = ?", 56, x, ty, w, 70, K.C.purple, true)
            K.drawText(bb, "streak " .. streak .. " · best " .. best, 26, x, ty + 76, w, 34, K.DARK)
        elseif sel then
            K.drawText(bb, sel[1] .. " × " .. sel[2] .. " = " .. sel[1] * sel[2], 56, x, ty, w, 70, K.C.navy, true)
        end
    end
    local function ask() quiz = { math.random(2, 12), math.random(2, 12) }; sel = { quiz[1], quiz[2] }; G.redraw() end
    local function tap(tx, ty)
        local n = 13
        local cell = math.floor(math.min(G.bw, G.bh - 160) / n)
        local ox, oy = math.floor((G.bw - cell * n) / 2), 10
        local c, r = math.floor((tx - ox) / cell), math.floor((ty - oy) / cell)
        if r >= 1 and r <= 12 and c >= 1 and c <= 12 and not quiz then sel = { r, c }; G.redraw() end
    end
    G = K.game{ title = "Times Tables", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Quiz me", callback = function() streak = 0; ask() end },
          { text = "Answer…", callback = function() if not quiz then return end K.input(quiz[1] .. " × " .. quiz[2] .. " =", "", function(t)
              if not quiz then return end -- back to Explore while the dialog was open
              local a = typed(t, "Answer", true); if not a then return end -- blank or unreadable: not counted
              if a == quiz[1] * quiz[2] then streak = streak + 1; if streak > best then best = streak; st:saveSetting("best", best); st:flush() end G.set("✓ Correct! " .. quiz[1] .. " × " .. quiz[2] .. " = " .. quiz[1] * quiz[2]); ask()
              else G.set("✗ " .. quiz[1] .. " × " .. quiz[2] .. " = " .. quiz[1] * quiz[2] .. " — streak reset"); streak = 0; ask() end
          end, "", true) end },
          { text = "Explore", callback = function() quiz = nil; G.set("Tap any square"); G.redraw() end } } } }
    G.set("Tap any square to see its row and column"); G.show()
end
