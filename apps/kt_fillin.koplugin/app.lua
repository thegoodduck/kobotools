-- Fill-In: fit every word from the list into the crossword grid; it goes in one way only
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("fillin")
    local SIZES = { { 7, 9 }, { 8, 11 }, { 9, 13 } }
    local LEVELS = { "Small 9×7", "Medium 11×8", "Large 13×9" }
    -- a damaged file must not stop the app from opening: a bad level goes back to the default, the counts
    -- keep every readable number, and a bad saved puzzle is dropped for a new one (checked in keep.set)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 2 end
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, 1e9) then solved[i] = 0 end end
    local WORDS
    local R, C, slots, given, put, cur, dir, wrongSlots, done, helped, undo
    local G

    local function cellsOf(s)
        local t = {}
        for k = 0, #s.w - 1 do t[#t + 1] = s.d == 0 and { s.r, s.c + k } or { s.r + k, s.c } end
        return t
    end
    local function slotAt(r, c, d)
        for i, s in ipairs(slots) do
            if s.d == d then
                local L = #s.w
                if d == 0 and r == s.r and c >= s.c and c < s.c + L then return i end
                if d == 1 and c == s.c and r >= s.r and r < s.r + L then return i end
            end
        end
    end
    local function wordIn(i) return given[i] and slots[i].w or put[i] end
    -- the letters showing: given words and the words you placed
    local function letters()
        local g = {}
        for r = 1, R do g[r] = {} end
        for i, s in ipairs(slots) do
            local w = wordIn(i)
            if w then for k, p in ipairs(cellsOf(s)) do g[p[1]][p[2]] = w:sub(k, k) end end
        end
        return g
    end
    local function where(w)
        for i in ipairs(slots) do if put[i] == w then return i end end
    end
    local function openCount()
        local n = 0
        for i in ipairs(slots) do if not wordIn(i) then n = n + 1 end end
        return n
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved%s", LEVELS[level], solved[level], helped and "" or " · no hints ✓")) end
        local sel = cur and slotAt(cur[1], cur[2], dir)
        local n = openCount()
        local s = string.format("%s · %d word%s to place", LEVELS[level], n, n == 1 and "" or "s")
        if sel and not given[sel] then s = s .. string.format(" · chosen: %d letters", #slots[sel].w) end
        G.set(s)
    end
    local function checkDone()
        if openCount() > 0 then return end
        for i, s in ipairs(slots) do if wordIn(i) ~= s.w then return end end
        done = true
        solved[level] = solved[level] + 1
        st:saveSetting("solved", solved); st:flush()
    end
    local function newPuzzle()
        R, C = SIZES[level][1], SIZES[level][2]
        WORDS = WORDS or E.loadWords(here .. "/words.txt")
        local _, sl, gv = E.make(WORDS, R, C)
        slots, given = sl, gv
        put, wrongSlots, done, helped, undo = {}, {}, false, false, {}
        cur, dir = nil, 0
        st:saveSetting("level", level); st:flush()
    end

    -- the word list, by length, in columns
    local function listItems()
        local t = {}
        for i, s in ipairs(slots) do t[#t + 1] = { w = s.w, given = given[i] } end
        table.sort(t, function(a, b) if #a.w ~= #b.w then return #a.w < #b.w end return a.w < b.w end)
        return t
    end
    local function geo(w, h)
        local L = {}
        L.listH = (R >= 9) and 430 or 380
        local gridH = h - L.listH - 16
        L.cell = math.floor(math.min(w / C, gridH / R))
        L.gw, L.gh = L.cell * C, L.cell * R
        L.gx, L.gy = math.floor((w - L.gw) / 2), math.floor((gridH - L.gh) / 2)
        L.listY = gridH + 12
        L.lineH = 46
        L.cols = 4
        L.colW = math.floor(w / L.cols)
        return L
    end
    -- the list laid out: entries { kind = "head"/"word", text, w, x, y }
    local function layoutList(w, L)
        local out = {}
        local items = listItems()
        local col, y = 0, 0
        local maxY = L.listH - L.lineH
        local last
        local function nextLine()
            y = y + L.lineH
            if y > maxY then col, y = col + 1, 0 end
        end
        for _, it in ipairs(items) do
            if #it.w ~= last then
                if last and y > 0 then nextLine() end -- a gap between groups, but not at the top of a column
                -- a header shouldn't sit alone at the bottom of a column
                if y + L.lineH > maxY then col, y = col + 1, 0 end
                out[#out + 1] = { kind = "head", text = #it.w .. " letters", x = col * L.colW, y = y }
                nextLine()
                last = #it.w
            end
            out[#out + 1] = { kind = "word", it = it, x = col * L.colW, y = y }
            nextLine()
        end
        return out
    end
    local INK = K.rgb(0x20, 0x30, 0x28)
    local function paint(bb, x, y, w, h)
        if not slots then return end
        local L = geo(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xE6, 0xEA, 0xE4))
        local g = letters()
        local sel = cur and slotAt(cur[1], cur[2], dir)
        local inSel = {}
        if sel then for _, p in ipairs(cellsOf(slots[sel])) do inSel[p[1] * 100 + p[2]] = true end end
        local wrongCell = {}
        for i in pairs(wrongSlots) do for _, p in ipairs(cellsOf(slots[i])) do wrongCell[p[1] * 100 + p[2]] = true end end
        local givenCell = {}
        for i in pairs(given) do for _, p in ipairs(cellsOf(slots[i])) do givenCell[p[1] * 100 + p[2]] = true end end
        local gx, gy, cell = x + L.gx, y + L.gy, L.cell
        local lfs = math.floor(cell * 0.56)
        -- the squares in use
        local used = {}
        for _, s in ipairs(slots) do for _, p in ipairs(cellsOf(s)) do used[p[1] * 100 + p[2]] = true end end
        for r = 1, R do for c = 1, C do
            local k = r * 100 + c
            if used[k] then
                local px, py = gx + (c - 1) * cell, gy + (r - 1) * cell
                local bg = K.WHITE
                if done then bg = K.C.lgreen elseif inSel[k] then bg = K.C.lyellow end
                K.fill(bb, px, py, cell, cell, bg)
                K.border(bb, px, py, cell + 2, cell + 2, 2, INK)
                local ch = g[r][c]
                if ch then
                    local col = wrongCell[k] and K.C.red or (givenCell[k] and K.C.blue or K.BLACK)
                    K.drawText(bb, ch:upper(), lfs, px, py + math.floor(cell * 0.06), cell, cell, col, true)
                end
            end
        end end
        -- the list
        local ly = y + L.listY
        K.fill(bb, x, ly - 6, w, 2, K.rgb(0x90, 0x98, 0x90))
        local need = sel and not given[sel] and #slots[sel].w
        for _, e in ipairs(layoutList(w, L)) do
            local ex, ey = x + e.x + 12, ly + e.y
            if e.kind == "head" then
                K.drawTextL(bb, e.text, 24, ex, ey + 10, K.C.blue, true)
            else
                local it = e.it
                local placed = it.given or where(it.w)
                local fits = need and #it.w == need and not placed
                if fits then K.rbox(bb, ex - 6, ey + 2, L.colW - 20, L.lineH - 4, K.C.lyellow, K.C.orange, 2, 8) end
                local col = placed and K.rgb(0xA0, 0xA4, 0xA0) or K.BLACK
                local tw = K.drawTextL(bb, it.w:upper(), 28, ex + 4, ey + 6, col, not placed)
                if placed then K.fill(bb, ex + 2, ey + 6 + 18, tw + 4, 3, col) end
            end
        end
    end

    -- the letter a slot's word puts on square (r, c)
    local function letterAt(i, w, r, c)
        local s = slots[i]
        local k = s.d == 0 and c - s.c + 1 or r - s.r + 1
        return w:sub(k, k)
    end
    -- put word w in slot i: moved from where it was, and placed crossing words that disagree are taken out.
    -- One undo step holds all of it. Returns how many crossing words were taken out.
    local function place(i, w)
        local step = { { slot = i, before = put[i] } }
        local old = where(w)
        if old and old ~= i then step[#step + 1] = { slot = old, before = put[old] }; put[old] = nil; wrongSlots[old] = nil end
        local removed = 0
        for _, p in ipairs(cellsOf(slots[i])) do
            local o = slotAt(p[1], p[2], 1 - slots[i].d)
            if o and put[o] and letterAt(o, put[o], p[1], p[2]) ~= letterAt(i, w, p[1], p[2]) then
                step[#step + 1] = { slot = o, before = put[o] }
                put[o] = nil; wrongSlots[o] = nil; removed = removed + 1
            end
        end
        put[i] = w
        wrongSlots[i] = nil
        undo[#undo + 1] = step
        checkDone()
        return removed
    end
    local function tap(tx, ty)
        if not slots or done then return end
        local L = geo(G.bw, G.bh)
        if tx >= L.gx and ty >= L.gy and tx < L.gx + L.gw and ty < L.gy + L.gh then
            local c, r = math.floor((tx - L.gx) / L.cell) + 1, math.floor((ty - L.gy) / L.cell) + 1
            if not (slotAt(r, c, 0) or slotAt(r, c, 1)) then return end
            if cur and cur[1] == r and cur[2] == c then
                if slotAt(r, c, 1 - dir) then dir = 1 - dir end
            else
                cur = { r, c }
                if not slotAt(r, c, dir) then dir = 1 - dir end
            end
            status(); return G.redraw()
        end
        if ty < L.listY then return end
        for _, e in ipairs(layoutList(G.bw, L)) do
            if e.kind == "word" and tx >= e.x and tx < e.x + L.colW and ty >= L.listY + e.y and ty < L.listY + e.y + L.lineH then
                local it = e.it
                if it.given then return status("That word was given") end
                local sel = cur and slotAt(cur[1], cur[2], dir)
                if not sel then return status("First tap a word's squares in the grid, then its word here") end
                if given[sel] then return status("That word was given — choose another place") end
                if #slots[sel].w ~= #it.w then return status(string.format("That place takes %d letters; %s has %d", #slots[sel].w, it.w:upper(), #it.w)) end
                if put[sel] == it.w then return end
                -- a given crossing word can't be taken out
                for _, p in ipairs(cellsOf(slots[sel])) do
                    local o = slotAt(p[1], p[2], 1 - slots[sel].d)
                    if o and given[o] and letterAt(o, slots[o].w, p[1], p[2]) ~= letterAt(sel, it.w, p[1], p[2]) then
                        return status(it.w:upper() .. " doesn't fit there: it clashes with a given word")
                    end
                end
                local removed = place(sel, it.w)
                if done then status() else status(removed > 0 and (removed .. " crossing word" .. (removed == 1 and "" or "s") .. " taken out (they didn't agree)") or nil) end
                return G.redraw(done)
            end
        end
    end

    G = K.game{ title = "Fill-In", color = K.rgb(0x2E, 0x5A, 0x40), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "fillin",
            get = function()
                if not slots or done then return nil end
                local ws, pl, gv = {}, {}, {}
                for i, s in ipairs(slots) do
                    ws[i] = { w = s.w, r = s.r, c = s.c, d = s.d }
                    pl[i] = put[i] or ""
                    gv[i] = given[i] and 1 or 0
                end
                return { level = level, words = ws, put = pl, given = gv, helped = helped }
            end,
            set = function(t)
                if type(t.words) ~= "table" or #t.words == 0 or not okn(t.level, 1, #SIZES) then return false end
                if (t.put ~= nil and type(t.put) ~= "table") or (t.given ~= nil and type(t.given) ~= "table") then return false end
                local R2, C2 = SIZES[t.level][1], SIZES[t.level][2]
                for i, e in ipairs(t.words) do
                    if type(e) ~= "table" or type(e.w) ~= "string" or #e.w < 1 or (e.d ~= 0 and e.d ~= 1) then return false end
                    if not okn(e.r, 1, R2) or not okn(e.c, 1, C2) then return false end
                    if (e.d == 0 and e.c + #e.w - 1 > C2) or (e.d == 1 and e.r + #e.w - 1 > R2) then return false end
                    if t.put and t.put[i] ~= nil and type(t.put[i]) ~= "string" then return false end
                end
                level = t.level
                R, C = SIZES[level][1], SIZES[level][2]
                slots, given, put = {}, {}, {}
                for i, e in ipairs(t.words) do
                    slots[i] = { w = e.w, r = e.r, c = e.c, d = e.d }
                    if t.given and t.given[i] == 1 then given[i] = true end
                    local p = t.put and t.put[i]
                    if p and p ~= "" then put[i] = p end
                end
                E.number(slots, C)
                -- number() sorts the slots: redo given/put by word
                local g2, p2 = {}, {}
                for i, e in ipairs(t.words) do
                    for j, s in ipairs(slots) do
                        if s.w == e.w and s.r == e.r and s.c == e.c and s.d == e.d then
                            if t.given and t.given[i] == 1 then g2[j] = true end
                            local p = t.put and t.put[i]
                            if p and p ~= "" then p2[j] = p end
                        end
                    end
                end
                given, put = g2, p2
                wrongSlots, done, helped, undo, cur, dir = {}, false, t.helped and true or false, {}, nil, 0
            end },
        rows = { {
            { text = "Undo", callback = function()
                if done or not slots then return end
                local step = table.remove(undo)
                if not step then return status("Nothing to undo") end
                for k = #step, 1, -1 do put[step[k].slot] = step[k].before end
                wrongSlots = {}
                status(); G.redraw()
            end },
            { text = "Take out", callback = function()
                if done or not slots then return end
                local sel = cur and slotAt(cur[1], cur[2], dir)
                if not sel or not put[sel] then return status("Choose a placed word in the grid first") end
                undo[#undo + 1] = { { slot = sel, before = put[sel] } }
                put[sel] = nil; wrongSlots[sel] = nil
                status(); G.redraw()
            end },
            { text = "Check", callback = function()
                if done or not slots then return end
                wrongSlots = {}
                local n = 0
                for i, s in ipairs(slots) do if put[i] and put[i] ~= s.w then wrongSlots[i] = true; n = n + 1 end end
                if n > 0 then helped = true end
                status(n == 0 and "Everything placed so far is right ✓" or (n .. " word" .. (n == 1 and " is" or "s are") .. " in the wrong place (red)"))
                G.redraw()
            end },
            { text = "Hint", callback = function()
                if done or not slots then return end
                -- fix a wrong word first, else place one more
                local pick
                for i, s in ipairs(slots) do if put[i] and put[i] ~= s.w then pick = i break end end
                if not pick then
                    local open = {}
                    for i in ipairs(slots) do if not wordIn(i) then open[#open + 1] = i end end
                    if #open == 0 then return end
                    pick = open[math.random(#open)]
                end
                helped = true
                place(pick, slots[pick].w)
                cur, dir = { slots[pick].r, slots[pick].c }, slots[pick].d
                status(); G.redraw(done)
            end },
            { text = "New…", callback = function()
                local names = {}
                for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and string.format("  ✓%d", solved[i]) or "") end
                K.choose("New Fill-In", names, function(i) level = i; newPuzzle(); status(); G.redraw(true) end)
            end },
        } } }
    if not slots then newPuzzle() end
    status()
    G.show()
end
