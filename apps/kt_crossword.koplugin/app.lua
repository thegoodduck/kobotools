-- Crossword: a fresh free-form crossword with clues every time, played with an on-screen keyboard
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("crossword")
    local SIZES = { { 7, 9 }, { 8, 11 }, { 9, 13 } }
    local LEVELS = { "Small 9×7", "Medium 11×8", "Large 13×9" }
    -- a damaged file must not stop the app from opening: a bad level goes back to the default, the counts
    -- keep every readable number, and a bad saved crossword is dropped for a new one (checked in keep.set)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function counts(t)
        if type(t) ~= "table" then t = {} end
        for i = 1, #SIZES do if not okn(t[i], 0, 1e9) then t[i] = 0 end end
        return t
    end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 2 end
    local solved = counts(st:readSetting("solved"))
    local clean = counts(st:readSetting("clean")) -- solved with no reveals
    local CLUES
    local R, C, sol, fill, words, nums, cur, dir, wrong, revealed, done, helped, gaveUp
    local G
    local KEYROWS = { "QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM⌫" }

    local function idx(r, c) return (r - 1) * C + c end
    local function wordAt(r, c, d)
        for _, e in ipairs(words) do
            if e.d == d then
                local L = #e.w
                if d == 0 and r == e.r and c >= e.c and c < e.c + L then return e, c - e.c + 1 end
                if d == 1 and c == e.c and r >= e.r and r < e.r + L then return e, r - e.r + 1 end
            end
        end
    end
    local function cells(e)
        local t = {}
        for i = 0, #e.w - 1 do t[#t + 1] = e.d == 0 and { e.r, e.c + i } or { e.r + i, e.c } end
        return t
    end
    local function active() if cur then return (wordAt(cur[1], cur[2], dir)) end end
    local function left()
        local n = 0
        for r = 1, R do for c = 1, C do if sol[r][c] and fill[idx(r, c)] ~= sol[r][c] then n = n + 1 end end end
        return n
    end
    local function empties()
        local n = 0
        for r = 1, R do for c = 1, C do if sol[r][c] and not fill[idx(r, c)] then n = n + 1 end end end
        return n
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then
            if gaveUp then return G.set("Here are the answers · New… for another crossword") end
            return G.set(string.format("Solved! ★ %s · %d solved%s", LEVELS[level], solved[level], helped and "" or " · no help used ✓"))
        end
        local e = empties()
        G.set(string.format("%s · %d words · %d square%s to fill", LEVELS[level], #words, e, e == 1 and "" or "s"))
    end
    local function checkDone()
        if left() == 0 and not done then
            done = true
            if gaveUp then return end -- the whole answer was shown: not counted
            solved[level] = solved[level] + 1
            if not helped then clean[level] = clean[level] + 1 end
            st:saveSetting("solved", solved); st:saveSetting("clean", clean); st:flush()
        end
    end
    local function firstCell()
        local e = words[1]
        cur, dir = { e.r, e.c }, e.d
    end
    local function newPuzzle()
        R, C = SIZES[level][1], SIZES[level][2]
        CLUES = CLUES or E.loadClues(here .. "/clues.txt")
        local g, ws = E.generate(CLUES, R, C, 8)
        sol, words = g, ws
        nums = E.number(words, C)
        fill, wrong, revealed, done, helped, gaveUp = {}, {}, {}, false, false, false
        firstCell()
        st:saveSetting("level", level); st:flush()
    end

    -- ---------------------------------------------------------------- moving and typing
    local function setCursor(r, c)
        if cur and cur[1] == r and cur[2] == c then
            -- the same square again: the other direction, if a word runs that way
            if wordAt(r, c, 1 - dir) then dir = 1 - dir end
        else
            cur = { r, c }
            if not wordAt(r, c, dir) then dir = 1 - dir end
        end
    end
    local function step(e, k, back)
        local cs = cells(e)
        local j = back and k - 1 or k + 1
        if cs[j] then cur = { cs[j][1], cs[j][2] } end
    end
    local function nextWord(delta)
        local e = active()
        local at = 1
        for i, w in ipairs(words) do if w == e then at = i end end
        local n = words[(at - 1 + delta) % #words + 1]
        -- start at its first empty square
        local cs = cells(n)
        cur = { n.r, n.c }
        for _, p in ipairs(cs) do if not fill[idx(p[1], p[2])] then cur = { p[1], p[2] } break end end
        dir = n.d
    end
    local function press(ch)
        if done or not cur then return end
        local e, k = wordAt(cur[1], cur[2], dir)
        if not e then return end
        local i = idx(cur[1], cur[2])
        if ch == "⌫" then
            if fill[i] and not revealed[i] then fill[i] = nil; wrong[i] = nil
            else
                step(e, k, true)
                local j = idx(cur[1], cur[2])
                if not revealed[j] then fill[j] = nil; wrong[j] = nil end
            end
        else
            if not revealed[i] then fill[i] = ch:lower(); wrong[i] = nil end
            -- on to the next square of the word that isn't revealed
            local cs = cells(e)
            for j = k + 1, #cs do
                local q = idx(cs[j][1], cs[j][2])
                if not revealed[q] then cur = { cs[j][1], cs[j][2] } break end
            end
            checkDone()
        end
        status(); G.redraw(done)
    end

    -- ---------------------------------------------------------------- layout & painting
    local function geo(w, h)
        local L = {}
        L.keyH, L.keyGap = 84, 8
        L.kbH = 3 * L.keyH + 2 * L.keyGap
        L.clueH = 150
        local gridH = h - L.kbH - L.clueH - 24
        L.cell = math.floor(math.min(w / C, gridH / R))
        L.gw, L.gh = L.cell * C, L.cell * R
        L.gx, L.gy = math.floor((w - L.gw) / 2), math.floor((gridH - L.gh) / 2)
        L.clueY = gridH + 8
        L.kbY = L.clueY + L.clueH + 16
        L.keyW = math.floor(w / 10)
        return L
    end
    local function keyRects(w, L)
        local t = {}
        for row, s in ipairs(KEYROWS) do
            local keys = {}
            for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do keys[#keys + 1] = ch end
            local n = #keys
            local rowW = n * L.keyW
            local x0 = math.floor((w - rowW) / 2)
            for i, ch in ipairs(keys) do
                t[#t + 1] = { ch = ch, x = x0 + (i - 1) * L.keyW, y = L.kbY + (row - 1) * (L.keyH + L.keyGap), w = L.keyW - 8, h = L.keyH }
            end
        end
        return t
    end
    local INK = K.rgb(0x20, 0x24, 0x30)
    local function paint(bb, x, y, w, h)
        if not sol then return end
        local L = geo(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xE4, 0xE6, 0xEA))
        local e = active()
        local inWord = {}
        if e then for _, p in ipairs(cells(e)) do inWord[idx(p[1], p[2])] = true end end
        local gx, gy, cell = x + L.gx, y + L.gy, L.cell
        local nfs = math.max(14, math.floor(cell * 0.26))
        local lfs = math.floor(cell * 0.58)
        for r = 1, R do for c = 1, C do
            local px, py = gx + (c - 1) * cell, gy + (r - 1) * cell
            if sol[r][c] then
                local i = idx(r, c)
                local bg = K.WHITE
                if done then bg = K.C.lgreen
                elseif cur and cur[1] == r and cur[2] == c then bg = K.C.yellow
                elseif inWord[i] then bg = K.C.lyellow end
                K.fill(bb, px, py, cell, cell, bg)
                K.border(bb, px, py, cell + 2, cell + 2, 2, INK)
                local n = nums[i]
                if n then K.drawTextL(bb, tostring(n), nfs, px + 4, py + 2, INK, false) end
                local ch = fill[i]
                if ch then
                    local col = wrong[i] and K.C.red or (revealed[i] and K.C.blue or K.BLACK)
                    K.drawText(bb, ch:upper(), lfs, px, py + math.floor(cell * 0.12), cell, cell - math.floor(cell * 0.1), col, true)
                    if wrong[i] then K.line(bb, px + 6, py + cell - 6, px + cell - 6, py + 6, 3, K.C.red) end
                end
            end
        end end
        -- the clue band
        local cy = y + L.clueY
        K.rbox(bb, x + 4, cy, w - 8, L.clueH, K.WHITE, INK, 2, 14)
        K.drawText(bb, "◀", 40, x + 4, cy, 80, L.clueH, INK, true)
        K.drawText(bb, "▶", 40, x + w - 84, cy, 80, L.clueH, INK, true)
        if e then
            local head = string.format("%d %s  (%d)", e.num, e.d == 0 and "Across" or "Down", #e.w)
            K.drawTextL(bb, head, 26, x + 96, cy + 12, K.C.blue, true)
            K.drawWrapped(bb, e.clue, 32, x + 96, cy + 50, w - 192, K.BLACK, false)
        end
        -- the keyboard
        for _, k in ipairs(keyRects(w, L)) do
            local kx, ky = x + k.x, y + k.y
            K.rbox(bb, kx, ky, k.w, k.h, k.ch == "⌫" and K.C.lred or K.WHITE, INK, 2, 10)
            K.drawText(bb, k.ch, 34, kx, ky, k.w, k.h, K.BLACK, true)
        end
    end
    local function tap(tx, ty)
        if not sol then return end
        local L = geo(G.bw, G.bh)
        if tx >= L.gx and ty >= L.gy and tx < L.gx + L.gw and ty < L.gy + L.gh then
            local c, r = math.floor((tx - L.gx) / L.cell) + 1, math.floor((ty - L.gy) / L.cell) + 1
            if sol[r] and sol[r][c] then setCursor(r, c); G.redraw() end
            return
        end
        if ty >= L.clueY and ty < L.clueY + L.clueH then
            nextWord(tx < G.bw / 2 and -1 or 1)
            return G.redraw()
        end
        for _, k in ipairs(keyRects(G.bw, L)) do
            if tx >= k.x - 4 and tx < k.x + k.w + 4 and ty >= k.y - 4 and ty < k.y + k.h + 4 then return press(k.ch) end
        end
    end

    -- ---------------------------------------------------------------- buttons
    local function reveal(what)
        if done then return end
        local list = {}
        if what == "letter" then if cur then list = { cur } end
        elseif what == "word" then local e = active(); if e then list = cells(e) end
        else gaveUp = true; for r = 1, R do for c = 1, C do if sol[r][c] then list[#list + 1] = { r, c } end end end end
        for _, p in ipairs(list) do
            local i = idx(p[1], p[2])
            if fill[i] ~= sol[p[1]][p[2]] then fill[i] = sol[p[1]][p[2]]; revealed[i] = true; wrong[i] = nil; helped = true end
        end
        checkDone(); status(); G.redraw(true)
    end
    local function showClues()
        local items = {}
        local m
        for _, e in ipairs(words) do
            local full = true
            for _, p in ipairs(cells(e)) do if not fill[idx(p[1], p[2])] then full = false end end
            items[#items + 1] = { text = string.format("%s%d %s  %s (%d)", full and "✓ " or "", e.num, e.d == 0 and "Across" or "Down", e.clue, #e.w),
                callback = function()
                    K.close(m)
                    cur, dir = { e.r, e.c }, e.d
                    for _, p in ipairs(cells(e)) do if not fill[idx(p[1], p[2])] then cur = { p[1], p[2] } break end end
                    G.redraw()
                end }
        end
        m = K.menu{ title = "Clues", items = items, multiline = true, per_page = 9 }
    end
    G = K.game{ title = "Crossword", color = K.rgb(0x2C, 0x3E, 0x6A), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "crossword",
            get = function()
                if not sol or done then return nil end
                local rows = {}
                for r = 1, R do local s = "" for c = 1, C do s = s .. (sol[r][c] or ".") end rows[r] = s end
                local f, rv = {}, {}
                for i = 1, R * C do f[i] = fill[i] or "."; rv[i] = revealed[i] and "1" or "0" end
                local ws = {}
                for i, e in ipairs(words) do ws[i] = { w = e.w, clue = e.clue, r = e.r, c = e.c, d = e.d } end
                return { level = level, rows = rows, fill = table.concat(f), rev = table.concat(rv), words = ws, helped = helped }
            end,
            set = function(t)
                if type(t.rows) ~= "table" or type(t.words) ~= "table" or not okn(t.level, 1, #SIZES) then return false end
                if (t.fill ~= nil and type(t.fill) ~= "string") or (t.rev ~= nil and type(t.rev) ~= "string") then return false end
                local R2, C2 = SIZES[t.level][1], SIZES[t.level][2]
                for r = 1, R2 do if t.rows[r] ~= nil and type(t.rows[r]) ~= "string" then return false end end
                for _, e in ipairs(t.words) do
                    if type(e) ~= "table" or type(e.w) ~= "string" or #e.w < 1 or type(e.clue) ~= "string" or (e.d ~= 0 and e.d ~= 1) then return false end
                    if not okn(e.r, 1, R2) or not okn(e.c, 1, C2) then return false end
                    if (e.d == 0 and e.c + #e.w - 1 > C2) or (e.d == 1 and e.r + #e.w - 1 > R2) then return false end
                end
                level = t.level
                R, C = SIZES[level][1], SIZES[level][2]
                sol = {}
                for r = 1, R do
                    sol[r] = {}
                    local s = t.rows[r] or ""
                    for c = 1, C do local ch = s:sub(c, c) sol[r][c] = (ch ~= "" and ch ~= ".") and ch or false end
                end
                words = {}
                for i, e in ipairs(t.words) do words[i] = { w = e.w, clue = e.clue, r = e.r, c = e.c, d = e.d } end
                if #words == 0 then return false end
                nums = E.number(words, C)
                fill, revealed, wrong, done, helped = {}, {}, {}, false, t.helped and true or false
                for i = 1, R * C do
                    local ch = (t.fill or ""):sub(i, i)
                    if ch ~= "" and ch ~= "." then fill[i] = ch end
                    if (t.rev or ""):sub(i, i) == "1" then revealed[i] = true end
                end
                firstCell()
            end },
        rows = { {
            { text = "Clues", callback = function() if sol then showClues() end end },
            { text = "Check", callback = function()
                if done or not sol then return end
                local n = 0
                for r = 1, R do for c = 1, C do
                    local i = idx(r, c)
                    if fill[i] and fill[i] ~= sol[r][c] then wrong[i] = true; n = n + 1 end
                end end
                if n > 0 then helped = true end
                status(n == 0 and "No wrong letters so far ✓" or (n .. " wrong letter" .. (n == 1 and "" or "s") .. " (red)"))
                G.redraw()
            end },
            { text = "Reveal…", callback = function()
                if done or not sol then return end
                K.choose("Reveal", { "This letter", "This word", "The whole puzzle" }, function(i)
                    if i == 3 then K.confirm("Show every answer?", function() reveal("all") end)
                    else reveal(i == 1 and "letter" or "word") end
                end)
            end },
            { text = "New…", callback = function()
                local names = {}
                for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and string.format("  ✓%d", solved[i]) or "") end
                K.choose("New crossword", names, function(i)
                    level = i; newPuzzle(); status(); G.redraw(true)
                end)
            end },
        } } }
    if not sol then newPuzzle() end
    status()
    G.show()
end
