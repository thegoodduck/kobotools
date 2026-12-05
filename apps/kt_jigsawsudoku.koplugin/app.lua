-- Jigsaw Sudoku: sudoku with irregular regions: every row, column and outlined region holds each number once
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local bit = require("bit")
    local band, bxor, lshift = bit.band, bit.bxor, bit.lshift
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("jigsawsudoku")
    local SIZES = { 6, 9, 9 }
    local EXTRA = { 0.08, 0.06, 0 }
    local LEVELS = { "Easy 6×6", "Medium 9×9", "Hard 9×9" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local N, B, giv, sol, val, notes, sel, done, undo
    local notesMode = false
    local G, build

    local function newPuzzle()
        N = SIZES[level]
        local b, g, s
        for _ = 1, 5 do
            b, g, s = E.generate(N, true, EXTRA[level], N == 9 and 4 or 1.5)
            if b then break end
        end
        B, giv, sol = b, g, s
        val, notes, undo = {}, {}, {}
        for i = 1, N * N do val[i] = giv[i] > 0 and giv[i] or 0; notes[i] = 0 end
        sel, done = nil, false
    end

    local function clash(i)
        local v = val[i]
        if v == 0 then return false end
        for _, j in ipairs(B.peers[i]) do if val[j] == v then return true end end
        return false
    end
    local function checkSolved()
        for i = 1, N * N do if val[i] == 0 or clash(i) then return false end end
        return true
    end
    local function filled() local n = 0 for i = 1, N * N do if val[i] > 0 then n = n + 1 end end return n end

    local function geom(w, h)
        local cell = math.floor(math.min(w - 20, h - 20) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function status(msg)
        if msg then G.set(msg) return end
        if done then G.set("Solved! ★  New puzzle for another") return end
        G.set(string.format("%s · %d/%d · solved %d%s", LEVELS[level], filled(), N * N, solved[level], notesMode and " · notes" or ""))
    end
    local TINTS, col
    local function colours()
        col = {}
        for k = 1, N do
            local used = {}
            for i = 1, N * N do
                if B.reg[i] == k then
                    local r, c = math.floor((i - 1) / N), (i - 1) % N
                    for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
                        local rr, cc = r + d[1], c + d[2]
                        if rr >= 0 and rr < N and cc >= 0 and cc < N then
                            local o = B.reg[rr * N + cc + 1]
                            if o ~= k and col[o] then used[col[o]] = true end
                        end
                    end
                end
            end
            for t = 1, 4 do if not used[t] then col[k] = t break end end
            col[k] = col[k] or 1
        end
    end
    local function paint(bb, x0, y0, w, h)
        local cell, ox, oy = geom(w, h)
        TINTS = TINTS or { K.rgb(0xFF, 0xF4, 0xD6), K.rgb(0xE3, 0xF2, 0xFF), K.rgb(0xE6, 0xF7, 0xE6), K.rgb(0xF6, 0xE6, 0xF7) }
        if not col then colours() end
        K.fill(bb, x0, y0, w, h, K.WHITE)
        local selv = sel and val[sel] or 0
        local q = N == 9 and 3 or 3
        for i = 1, N * N do
            local r, c = math.floor((i - 1) / N), (i - 1) % N
            local cx, cy = x0 + ox + c * cell, y0 + oy + r * cell
            local bg = TINTS[col[B.reg[i]]]
            if done then bg = K.C.lgreen elseif i == sel then bg = K.C.lyellow end
            K.fill(bb, cx, cy, cell, cell, bg)
            if i == sel and not done then K.rbox(bb, cx + 4, cy + 4, cell - 8, cell - 8, false, K.C.orange, 4, 6) end
            local v = val[i]
            if v > 0 then
                local given = giv[i] > 0
                local colr = given and K.BLACK or (clash(i) and K.C.red or K.C.blue)
                if not done and selv > 0 and v == selv and i ~= sel then K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.38), K.rgb(0xFF, 0xE0, 0x80)) end
                K.drawText(bb, tostring(v), math.floor(cell * 0.6), cx, cy, cell, cell, colr, given)
            elseif notes[i] > 0 then
                local qw, qh = math.floor(cell / 3), math.floor(cell / (N == 9 and 3 or 2))
                for d = 1, N do
                    if band(notes[i], lshift(1, d - 1)) ~= 0 then
                        K.drawText(bb, tostring(d), math.floor(cell * 0.24), cx + ((d - 1) % q) * qw, cy + math.floor((d - 1) / q) * qh, qw, qh, K.DARK)
                    end
                end
            end
        end
        local gl = K.rgb(0xB0, 0xB0, 0xB0)
        for k = 0, N do
            K.fill(bb, x0 + ox + k * cell, y0 + oy, 1, N * cell, gl)
            K.fill(bb, x0 + ox, y0 + oy + k * cell, N * cell, 1, gl)
        end
        for i = 1, N * N do
            local r, c = math.floor((i - 1) / N), (i - 1) % N
            local cx, cy = x0 + ox + c * cell, y0 + oy + r * cell
            if c == N - 1 or B.reg[i + 1] ~= B.reg[i] then K.fill(bb, cx + cell - 2, cy - 2, 5, cell + 4, K.BLACK) end
            if r == N - 1 or B.reg[i + N] ~= B.reg[i] then K.fill(bb, cx - 2, cy + cell - 2, cell + 4, 5, K.BLACK) end
            if c == 0 then K.fill(bb, cx - 2, cy - 2, 5, cell + 4, K.BLACK) end
            if r == 0 then K.fill(bb, cx - 2, cy - 2, cell + 4, 5, K.BLACK) end
        end
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        st:saveSetting("game", not done and { N = N, reg = B.reg, giv = giv, sol = sol, val = val, notes = notes } or nil)
        st:flush()
    end
    local function cellAt(tx, ty)
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell), math.floor((ty - oy) / cell)
        if r >= 0 and r < N and c >= 0 and c < N then return r * N + c + 1 end
    end
    local function push(i) table.insert(undo, { i, val[i], notes[i] }) if #undo > 300 then table.remove(undo, 1) end end
    local function put(d)
        if done then return end
        if not sel then return status("Tap a square first") end
        if giv[sel] > 0 then return status("That number is part of the puzzle") end
        push(sel)
        if d == 0 then
            val[sel] = 0; notes[sel] = 0
        elseif notesMode and val[sel] == 0 then
            notes[sel] = bxor(notes[sel], lshift(1, d - 1))
        else
            val[sel] = val[sel] == d and 0 or d
            if val[sel] > 0 then for _, j in ipairs(B.peers[sel]) do notes[j] = band(notes[j], bit.bnot(lshift(1, d - 1))) end end
        end
        if checkSolved() then done = true; sel = nil; solved[level] = solved[level] + 1 end
        save(); status(); G.redraw(done)
    end
    local saved = st:readSetting("game")
    if type(saved) == "table" and tonumber(saved.N) and type(saved.reg) == "table" and type(saved.giv) == "table"
        and type(saved.sol) == "table" and #saved.reg == saved.N * saved.N then
        N = saved.N
        B = E.prepare(N, saved.reg)
        giv, sol, val, notes, undo = saved.giv, saved.sol, saved.val or {}, saved.notes or {}, {}
        for i = 1, N * N do val[i] = val[i] or 0; notes[i] = notes[i] or 0 end
        done = false
    else
        newPuzzle()
    end
    local function fresh()
        local InfoMessage = require("ui/widget/infomessage")
        local m = InfoMessage:new{ text = "Making a puzzle…" }
        UIManager:show(m)
        UIManager:forceRePaint()
        local oldN = N
        newPuzzle()
        col = nil
        UIManager:close(m)
        save()
        if N ~= oldN then
            -- a different size needs a different number pad: rebuild the screen
            local old = G
            build()
            UIManager:close(old.root)
        else
            status(); G.redraw(true)
        end
    end
    build = function()
        local digits = {}
        for d = 1, N do digits[d] = { text = tostring(d), callback = function() put(d) end } end
        G = K.game{ title = "Jigsaw Sudoku", color = K.rgb(0x2C, 0x7A, 0x7B), square = true, paint = paint, on_close = on_close,
            tap = function(tx, ty)
                local i = cellAt(tx, ty)
                if not i or done then return end
                if sel == i then sel = nil else sel = i end
                status(); G.redraw()
            end,
            hold = function(tx, ty)
                local i = cellAt(tx, ty)
                if not i or done then return end
                sel = i
                if giv[i] == 0 and (val[i] > 0 or notes[i] > 0) then put(0) else status(); G.redraw() end
            end,
            rows = {
            digits,
            { { text = "Erase", callback = function() put(0) end },
              { text = "New", callback = function() fresh() end },
              { text = "Size…", callback = function() K.choose("Puzzle", LEVELS, function(i) level = i; fresh() end) end },
              { text = notesMode and "Notes ✓" or "Notes", callback = function()
                notesMode = not notesMode
                G.buttons[2][4]:setText(notesMode and "Notes ✓" or "Notes", G.buttons[2][4].width)
                status(); G.redraw()
              end },
              { text = "Undo", callback = function()
                local u = table.remove(undo)
                if not u or done then return end
                val[u[1]], notes[u[1]] = u[2], u[3]
                sel = u[1]
                save(); status(); G.redraw()
              end },
              { text = "Hint", callback = function()
                if done then return end
                local pick
                for i = 1, N * N do if val[i] > 0 and val[i] ~= sol[i] then pick = i break end end
                if pick then sel = pick; push(pick); val[pick] = 0; save(); G.redraw(); return status("That number was wrong: cleared") end
                if sel and val[sel] == 0 then pick = sel end
                if not pick then for i = 1, N * N do if val[i] == 0 then pick = i break end end end
                if not pick then return end
                sel = pick
                local was = notesMode
                notesMode = false
                put(sol[pick])
                notesMode = was
              end } } } }
        status(); G.show()
    end
    build()
end
