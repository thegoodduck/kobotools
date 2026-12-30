-- Ripple Effect: fill every region with 1 to its size; two equal numbers n in a line need at least n squares between them
return function(on_close)
    local K = require("ktkit")
    local bit = require("bit")
    local band, bor, bxor, lshift = bit.band, bit.bor, bit.bxor, bit.lshift
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("ripple")
    local SIZES = { 6, 7, 8 }
    local EXTRA = { 0.12, 0.04, 0 }
    local BUDGET = { 1.5, 3, 5 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8" }
    -- a damaged file must not stop the app from opening: bad settings go back to defaults, the solved
    -- counts keep every readable number, and a bad saved puzzle is dropped for a new one (checked below)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, 1e9) then solved[i] = 0 end end
    local N, B, giv, sol, val, notes, sel, done, undo
    local notesMode = false
    local G

    local function newPuzzle()
        N = SIZES[level]
        local b, g, s
        for _ = 1, 5 do
            b, g, s = E.generate(N, EXTRA[level], BUDGET[level])
            if b then break end
        end
        B, giv, sol = b, g, s
        val, notes, undo = {}, {}, {}
        for i = 1, N * N do val[i] = giv[i] > 0 and giv[i] or 0; notes[i] = 0 end
        sel, done = nil, false
    end

    -- ---------------------------------------------------------------- checking
    local function clash(i)
        local v = val[i]
        if v == 0 then return false end
        for _, j in ipairs(B.hit[i][v]) do if val[j] == v then return true end end
        return false
    end
    local function checkSolved()
        for i = 1, N * N do if val[i] == 0 or clash(i) then return false end end
        return true
    end
    local function filled() local n = 0 for i = 1, N * N do if val[i] > 0 then n = n + 1 end end return n end

    -- ---------------------------------------------------------------- drawing & input
    local function geom(w, h)
        local cell = math.floor(math.min(w - 20, h - 20) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function status(msg)
        if msg then G.set(msg) return end
        if done then G.set("Solved! ★  New puzzle for another") return end
        local s = sel and string.format(" · this region: 1–%d", B.size[B.reg[sel]]) or " · tap a square"
        G.set(string.format("%s · %d/%d%s%s", LEVELS[level], filled(), N * N, s, notesMode and " · notes" or ""))
    end
    local TINTS, col
    local function colours()
        col = {}
        local nreg = 0
        for _, k in pairs(B.reg) do if k > nreg then nreg = k end end
        for k = 1, nreg do
            local used = {}
            for _, i in ipairs(B.cells[k]) do
                local r, c = math.floor((i - 1) / N), (i - 1) % N
                for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
                    local rr, cc = r + d[1], c + d[2]
                    if rr >= 0 and rr < N and cc >= 0 and cc < N then
                        local o = B.reg[rr * N + cc + 1]
                        if o ~= k and col[o] then used[col[o]] = true end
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
                if not done and selv > 0 and v == selv and i ~= sel then K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.36), K.rgb(0xFF, 0xE0, 0x80)) end
                K.drawText(bb, tostring(v), math.floor(cell * (given and 0.58 or 0.55)), cx, cy, cell, cell, colr, given)
            elseif notes[i] > 0 then
                -- pencil marks: 1 2 3 on top, 4 5 below
                local q = math.floor(cell / 3)
                for d = 1, 5 do
                    if band(notes[i], lshift(1, d - 1)) ~= 0 then
                        local nx = cx + ((d - 1) % 3) * q
                        local ny = cy + (d <= 3 and 4 or math.floor(cell / 2))
                        K.drawText(bb, tostring(d), math.floor(cell * 0.24), nx, ny, q, math.floor(cell / 2) - 4, K.DARK)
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
    local function push(i) table.insert(undo, { i, val[i], notes[i] }) if #undo > 200 then table.remove(undo, 1) end end
    local function put(d)
        if done then return end
        if not sel then return status("Tap a square first") end
        if giv[sel] > 0 then return status("That number is part of the puzzle") end
        local size = B.size[B.reg[sel]]
        if d > size then return status(string.format("This region has %d square%s: only 1–%d", size, size > 1 and "s" or "", size)) end
        push(sel)
        if d == 0 then
            val[sel] = 0; notes[sel] = 0
        elseif notesMode and val[sel] == 0 then
            notes[sel] = bxor(notes[sel], lshift(1, d - 1))
        else
            val[sel] = val[sel] == d and 0 or d
            if val[sel] > 0 then
                -- the number can't go next to it or elsewhere in its region: tidy those pencil marks
                for _, j in ipairs(B.hit[sel][d]) do notes[j] = band(notes[j], bit.bnot(lshift(1, d - 1))) end
            end
        end
        if checkSolved() then done = true; sel = nil; solved[level] = solved[level] + 1 end
        save(); status(); G.redraw(done)
    end
    local function okSaved(t)
        if type(t) ~= "table" or type(t.reg) ~= "table" or type(t.giv) ~= "table" or type(t.sol) ~= "table" then return false end
        local okN = false
        for _, n in ipairs(SIZES) do if t.N == n then okN = true end end
        if not okN or #t.reg ~= t.N * t.N then return false end
        if (t.val ~= nil and type(t.val) ~= "table") or (t.notes ~= nil and type(t.notes) ~= "table") then return false end
        for i = 1, t.N * t.N do
            if not okn(t.reg[i], 1, t.N * t.N) or not okn(t.giv[i], 0, 5) or not okn(t.sol[i], 0, 5) then return false end
            if t.val and t.val[i] ~= nil and not okn(t.val[i], 0, 5) then return false end
            if t.notes and t.notes[i] ~= nil and not okn(t.notes[i], 0, 31) then return false end
        end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        N = saved.N
        B = E.prepare(N, saved.reg)
        giv, sol, val, notes, undo = saved.giv, saved.sol, saved.val or {}, saved.notes or {}, {}
        for i = 1, N * N do val[i] = val[i] or 0; notes[i] = notes[i] or 0 end
        done = false
    else
        newPuzzle()
    end
    local function fresh()
        local UIManager = require("ui/uimanager")
        local InfoMessage = require("ui/widget/infomessage")
        local m = InfoMessage:new{ text = "Making a puzzle…" }
        UIManager:show(m)
        UIManager:forceRePaint()
        newPuzzle()
        col = nil
        UIManager:close(m)
        save(); status(); G.redraw(true)
    end
    local digits = {}
    for d = 1, 5 do digits[d] = { text = tostring(d), callback = function() put(d) end } end
    digits[6] = { text = "Erase", callback = function() put(0) end }
    G = K.game{ title = "Ripple Effect", color = K.rgb(0x1F, 0x6F, 0x8B), square = true, paint = paint, on_close = on_close,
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
        { { text = "New", callback = function() fresh() end },
          { text = "Size…", callback = function() K.choose("Puzzle size", LEVELS, function(i) level = i; fresh() end) end },
          { text = "Notes: off", callback = function()
            notesMode = not notesMode
            G.buttons[2][3]:setText(notesMode and "Notes: on" or "Notes: off", G.buttons[2][3].width)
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
            -- a wrong number first, else the selected square, else the emptiest region's first blank
            local pick
            for i = 1, N * N do if val[i] > 0 and val[i] ~= sol[i] then pick = i break end end
            if pick then sel = pick; status("That number is wrong"); push(pick); val[pick] = 0; save(); return G.redraw() end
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
