-- Bingo: 75-ball bingo against computer players: daub your card, call BINGO first. Patterns get harder each level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bingo = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("bingo")
    local level = st:readSetting("level", 1)
    local PATTERNS = { "Any line", "Two lines", "Four corners", "Letter X", "Full card" }
    local LET = { "B", "I", "N", "G", "O" }
    local cards, marks, called, drawn, pat, nOpp, G, over, msg
    local function makeCard()
        local c = {}
        for col = 1, 5 do
            local pool = {}
            for n = (col - 1) * 15 + 1, col * 15 do pool[#pool + 1] = n end
            K.shuffle(pool)
            for r = 1, 5 do c[r] = c[r] or {}; c[r][col] = pool[r] end
        end
        c[3][3] = 0
        return c
    end
    local function lines(m)
        local n = 0
        for r = 1, 5 do local ok = true for c = 1, 5 do ok = ok and m[r][c] end if ok then n = n + 1 end end
        for c = 1, 5 do local ok = true for r = 1, 5 do ok = ok and m[r][c] end if ok then n = n + 1 end end
        local d1, d2 = true, true
        for i = 1, 5 do d1 = d1 and m[i][i]; d2 = d2 and m[i][6 - i] end
        if d1 then n = n + 1 end
        if d2 then n = n + 1 end
        return n, d1 and d2
    end
    local function wins(m)
        local n, x = lines(m)
        if pat == 1 then return n >= 1 elseif pat == 2 then return n >= 2 elseif pat == 3 then return m[1][1] and m[1][5] and m[5][1] and m[5][5] elseif pat == 4 then return x end
        for r = 1, 5 do for c = 1, 5 do if not m[r][c] then return false end end end
        return true
    end
    local function newGame()
        pat = math.min(#PATTERNS, math.floor((level - 1) / 2) + 1)
        nOpp = math.min(4, 1 + math.floor(level / 2))
        cards, marks = {}, {}
        for p = 1, nOpp + 1 do
            cards[p] = makeCard()
            marks[p] = {}
            for r = 1, 5 do marks[p][r] = {} end
            marks[p][3][3] = true
        end
        drawn = {}
        local bag = {}
        for n = 1, 75 do bag[n] = n end
        K.shuffle(bag)
        called = bag
        over, msg = false, nil
    end
    local function call()
        if over or #drawn >= 75 then return end
        local n = called[#drawn + 1]
        drawn[#drawn + 1] = n
        for p = 2, nOpp + 1 do
            for r = 1, 5 do for c = 1, 5 do if cards[p][r][c] == n then marks[p][r][c] = true end end end
            if wins(marks[p]) then over = true; msg = "Computer " .. (p - 1) .. " called BINGO! New game to try again." end
        end
    end
    local function isCalled(n) if n == 0 then return true end for _, d in ipairs(drawn) do if d == n then return true end end return false end
    local function status()
        G.set(msg or string.format("Level %d · %s · vs %d computer%s · %d called", level, PATTERNS[pat], nOpp, nOpp > 1 and "s" or "", #drawn))
    end
    local function geom(w, h) local cell = math.floor(math.min((w - 40) / 5, (h * 0.62) / 6)); return cell, math.floor((w - 5 * cell) / 2), 150 end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        -- last ball
        local last = drawn[#drawn]
        if last then
            local col = math.floor((last - 1) / 15) + 1
            K.circle(bb, x + 90, y + 72, 62, K.SEQ[col])
            K.circle(bb, x + 90, y + 72, 40, K.WHITE)
            K.drawText(bb, LET[col] .. last, 34, x + 50, y + 52, 80, 40, K.BLACK, true)
        end
        -- recent balls
        for k = 1, 8 do
            local n = drawn[#drawn - k]
            if n then local col = math.floor((n - 1) / 15) + 1; K.circle(bb, x + 190 + (k - 1) * 66, y + 72, 28, K.SEQ[col]); K.drawText(bb, tostring(n), 22, x + 162 + (k - 1) * 66, y + 58, 56, 30, K.WHITE, true) end
        end
        for c = 1, 5 do
            K.rrect(bb, x + ox + (c - 1) * cell + 4, y + oy, cell - 8, cell * 0.7, K.SEQ[c], 12)
            K.drawText(bb, LET[c], math.floor(cell * 0.45), x + ox + (c - 1) * cell, y + oy, cell, cell * 0.7, K.WHITE, true)
        end
        for r = 1, 5 do for c = 1, 5 do
            local cx, cy = x + ox + (c - 1) * cell, y + oy + cell * 0.75 + (r - 1) * cell
            local n = cards[1][r][c]
            K.rbox(bb, cx + 4, cy + 4, cell - 8, cell - 8, K.WHITE, K.LIGHT, 2, 10)
            if marks[1][r][c] then K.circle(bb, cx + cell / 2, cy + cell / 2, cell * 0.38, K.rgb(0xF0, 0x50, 0xA0)) end
            K.drawText(bb, n == 0 and "FREE" or tostring(n), n == 0 and math.floor(cell * 0.22) or math.floor(cell * 0.4), cx, cy, cell, cell, marks[1][r][c] and K.WHITE or K.BLACK, true)
        end end
        -- opponents' progress
        local py = y + oy + cell * 5.9
        for p = 2, nOpp + 1 do
            local n = 0
            for r = 1, 5 do for c = 1, 5 do if marks[p][r][c] then n = n + 1 end end end
            K.drawTextL(bb, "CPU " .. (p - 1), 20, x + 20 + (p - 2) * 250, py, K.DARK, true)
            K.rrect(bb, x + 100 + (p - 2) * 250, py + 6, 120, 16, K.LIGHT, 8)
            K.rrect(bb, x + 100 + (p - 2) * 250, py + 6, math.max(16, math.floor(120 * n / 25)), 16, K.C.orange, 8)
        end
    end
    local function tap(tx, ty)
        if over then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c = math.floor((tx - ox) / cell) + 1
        local r = math.floor((ty - oy - cell * 0.75) / cell) + 1
        if r < 1 or r > 5 or c < 1 or c > 5 then return end
        local n = cards[1][r][c]
        if isCalled(n) then marks[1][r][c] = true else msg = n .. " hasn't been called yet"; status(); msg = nil; return end
        G.redraw()
    end
    local function bingo()
        if over then return end
        if wins(marks[1]) then
            over = true; msg = "BINGO! You win level " .. level .. " ★ New game for the next level"
            level = level + 1; st:saveSetting("level", level); st:flush()
        else msg = "Not yet — you need: " .. PATTERNS[pat] end
        status(); if not over then msg = nil end
        G.redraw(over)
    end
    newGame()
    G = K.game{ title = "Bingo", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Call ball", callback = function() call(); status(); G.redraw() end }, { text = "BINGO!", callback = bingo },
          { text = "New game", callback = function() newGame(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Bingo", "Press Call ball to draw the next number. If it's on your card, tap it to daub it. The centre is free.\n\nWhen you complete the pattern for this level, press BINGO! — but the computers daub automatically, so be quick.\n\nPatterns by level: any line → two lines → four corners → letter X → full card, with more computer players as you go.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bingo", is_doc_only = false }
