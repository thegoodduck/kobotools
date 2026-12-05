-- Codeword: a crossword with no clues. Every letter has been swapped for a number; crack the code
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("codeword")
    local SIZES = { 9, 11 }
    local LEVELS = { "Small 9×9 · 3 letters given", "Large 11×11 · 2 letters given" }
    local GIVEN = { 3, 2 }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0 }
    local N, grid, num, sol, giv, guess, sel, showErr, done, undo
    local G
    local ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"

    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game")
        else
            local rows = {}
            for r = 1, N do local s = "" for c = 1, N do s = s .. (grid[r][c] or ".") end rows[r] = s end
            local gl = {}
            for k in pairs(giv) do gl[#gl + 1] = k end
            st:saveSetting("game", { N = N, rows = rows, sol = sol, giv = gl, guess = guess })
        end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.work("Making a " .. N .. "×" .. N .. " codeword…", function()
            local W = K.words()
            local pool = {}
            for _, w in ipairs(W.list) do if K.niceWord(w) then pool[#pool + 1] = w end end
            local g = E.generate(pool, N, 4)
            local nm, so, gv = E.code(g, N, GIVEN[level])
            return g, nm, so, gv
        end, function(g, nm, so, gv)
            grid, num, sol, giv = g, nm, so, gv
            guess = {}
            for k in pairs(giv) do guess[k] = sol[k] end
            sel, showErr, done, undo = nil, false, false, {}
            save()
            if after then after() end
        end)
    end
    local function numAt(r, c) local ch = grid[r][c] return ch and num[ch] end
    local function letterOwner(ch)
        for k, v in pairs(guess) do if v == ch then return k end end
    end
    local function checkDone()
        for k = 1, #sol do if guess[k] ~= sol[k] then return end end
        done = true
        solved[level] = solved[level] + 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Cracked! ★ %d solved · New for another", solved[level])) end
        local left = 0
        for k = 1, #sol do if not guess[k] then left = left + 1 end end
        G.set(sel and string.format("Number %d: tap a letter below (⌫ clears) · %d to go", sel, left) or string.format("%d×%d · %d numbers to go · tap a square", N, N, left))
    end
    local function geom(w, h)
        local keyH = 88
        local kbH = keyH * 2 + 16
        local cell = math.floor(math.min(w - 30, h - kbH - 30) / N)
        local ox = math.floor((w - cell * N) / 2)
        return cell, ox, 10, keyH, h - kbH
    end
    local function keyRect(i, w, kbY, keyH)
        -- 14 keys a row: A–M and ⌫ on the first, N–Z on the second
        local kw = math.floor((w - 20) / 14)
        local row = i <= 14 and 0 or 1
        local col = row == 0 and i - 1 or i - 15
        local x0 = 10 + (row == 1 and math.floor(kw / 2) or 0)
        return x0 + col * kw, kbY + 8 + row * (keyH + 4), kw - 4, keyH
    end
    local KEYS = {}
    for i = 1, 13 do KEYS[i] = ALPHA:sub(i, i) end
    KEYS[14] = "⌫"
    for i = 14, 26 do KEYS[i + 1] = ALPHA:sub(i, i) end
    local function paint(bb, x, y, w, h)
        if not grid then return end
        local cell, ox, oy, keyH, kbY = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xEC, 0xEA, 0xE4))
        for r = 1, N do for c = 1, N do
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            local k = numAt(r, c)
            if k then
                local wrong = showErr and guess[k] and guess[k] ~= sol[k]
                local bg = (sel == k) and K.C.lyellow or (done and K.rgb(0xD8, 0xF0, 0xD8) or K.WHITE)
                K.fill(bb, cx, cy, cell, cell, bg)
                K.border(bb, cx, cy, cell, cell, 2, K.BLACK)
                K.drawTextL(bb, tostring(k), math.floor(cell * 0.24), cx + 4, cy + 2, K.DARK)
                if guess[k] then
                    K.drawText(bb, guess[k]:upper(), math.floor(cell * 0.5), cx, cy + math.floor(cell * 0.12), cell, cell - math.floor(cell * 0.12),
                        wrong and K.C.red or (giv[k] and K.BLACK or K.C.blue), true)
                end
            else
                K.fill(bb, cx, cy, cell, cell, K.rgb(0x30, 0x30, 0x38))
            end
        end end
        -- the keyboard: letters already placed are greyed (tapping one moves it)
        for i, key in ipairs(KEYS) do
            local kx, ky, kw, kh = keyRect(i, w, kbY, keyH)
            local used = key ~= "⌫" and letterOwner(key:lower())
            K.rbox(bb, x + kx, y + ky, kw, kh, used and K.rgb(0xC8, 0xC8, 0xC8) or K.WHITE, K.BLACK, 2, 10)
            K.drawText(bb, key, 30, x + kx, y + ky, kw, kh, used and K.GRAY or K.BLACK, true)
            if used then K.drawText(bb, tostring(used), 16, x + kx, y + ky + kh - 24, kw - 4, 22, K.DARK) end
        end
    end
    local function tap(tx, ty)
        if done or not grid then return end
        local cell, ox, oy, keyH, kbY = geom(G.bw, G.bh)
        if ty >= kbY then
            for i, key in ipairs(KEYS) do
                local kx, ky, kw, kh = keyRect(i, G.bw, kbY, keyH)
                if tx >= kx and tx < kx + kw + 4 and ty >= ky and ty < ky + kh + 4 then
                    if not sel then return status("Tap a square first") end
                    if giv[sel] then return status("That letter was given") end
                    undo[#undo + 1] = { sel, guess[sel] }
                    if key == "⌫" then guess[sel] = nil
                    else
                        local ch = key:lower()
                        local other = letterOwner(ch)
                        if other and giv[other] then return status(key .. " is already a given letter") end
                        -- a letter belongs to one number only: move it here
                        if other and other ~= sel then undo[#undo + 1] = { other, ch }; guess[other] = nil end
                        guess[sel] = ch
                    end
                    showErr = false
                    checkDone()
                    if done then sel = nil end
                    save(); status(); return G.redraw(done)
                end
            end
            return
        end
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local k = numAt(r, c)
        if not k then sel = nil
        elseif sel == k then sel = nil
        else sel = k end
        status(); G.redraw()
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local saved = st:readSetting("game")
    if type(saved) == "table" and saved.N == SIZES[level] and type(saved.rows) == "table" and type(saved.sol) == "table" then
        N, sol = saved.N, saved.sol
        grid, num = {}, {}
        for k, ch in ipairs(sol) do num[ch] = k end
        for r = 1, N do grid[r] = {} for c = 1, N do local ch = saved.rows[r]:sub(c, c) grid[r][c] = ch ~= "." and ch or false end end
        giv = {}
        for _, k in ipairs(saved.giv or {}) do giv[k] = true end
        guess = type(saved.guess) == "table" and saved.guess or {}
        sel, showErr, done, undo = nil, false, false, {}
    end
    G = K.game{ title = "Codeword", color = K.rgb(0x3A, 0x3A, 0x6A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
              local u = table.remove(undo)
              if not u or done then return end
              guess[u[1]] = u[2]; showErr = false
              save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
              if done then return end
              local wrong = 0
              for k = 1, #sol do if guess[k] and guess[k] ~= sol[k] then wrong = wrong + 1 end end
              showErr = true
              status(wrong == 0 and "No wrong letters so far ✓" or (wrong .. " number" .. (wrong == 1 and " has" or "s have") .. " the wrong letter (red)"))
              G.redraw()
          end },
          { text = "Hint", callback = function()
              if done then return end
              local pick = sel and guess[sel] ~= sol[sel] and sel
              if not pick then
                  local open = {}
                  for k = 1, #sol do if guess[k] ~= sol[k] then open[#open + 1] = k end end
                  if #open == 0 then return end
                  pick = open[math.random(#open)]
              end
              local other = letterOwner(sol[pick])
              if other then undo[#undo + 1] = { other, guess[other] }; guess[other] = nil end
              undo[#undo + 1] = { pick, guess[pick] }
              guess[pick] = sol[pick]
              checkDone(); if done then sel = nil end
              save(); status(); G.redraw(done)
          end },
          { text = "New", callback = fresh },
          { text = "Size…", callback = function()
              local names = {}
              for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and ("  ✓" .. solved[i]) or "") end
              K.choose("Size", names, function(i) level = i; fresh() end)
          end } } } }
    if grid then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
