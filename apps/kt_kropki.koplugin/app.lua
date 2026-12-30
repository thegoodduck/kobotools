-- Kropki: Latin square with dots: white between consecutive numbers, black where one is double the other, none: neither
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local bit = require("bit")
    local band, bxor, lshift = bit.band, bit.bxor, bit.lshift
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("kropki")
    local SIZES = { 5, 6, 7, 8 }
    local EXTRA = { 3, 2, 0, 0 } -- extra given numbers on the easier sizes
    local LEVELS = { "Easy 5×5", "Medium 6×6", "Hard 7×7", "Expert 8×8" }
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    -- a damaged tally keeps what is readable
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, math.huge) then solved[i] = 0 end end
    local N, P, val, notes, sel, done, undo
    local notesMode = false
    local G, build

    local function newPuzzle()
        N = SIZES[level]
        local p
        for _ = 1, 10 do p = E.generate(N, 3) if p then break end end
        -- easier sizes get a few more numbers
        local blanks = {}
        for i = 1, N * N do if p.giv[i] == 0 then blanks[#blanks + 1] = i end end
        for a = #blanks, 2, -1 do local b = math.random(a) blanks[a], blanks[b] = blanks[b], blanks[a] end
        for k = 1, math.min(EXTRA[level], #blanks) do p.giv[blanks[k]] = p.sol[blanks[k]] end
        P = p
        val, notes, undo = {}, {}, {}
        for i = 1, N * N do val[i] = P.giv[i]; notes[i] = 0 end
        sel, done = nil, false
    end
    local function rc(i) return math.floor((i - 1) / N) + 1, (i - 1) % N + 1 end
    -- wrong against another filled square: same number in the row/column, or a dot that doesn't fit
    local function clash(i)
        local v = val[i]
        if v == 0 then return false end
        local r, c = rc(i)
        for k = 1, N do
            if k ~= c and val[(r - 1) * N + k] == v then return true end
            if k ~= r and val[(k - 1) * N + c] == v then return true end
        end
        local function bad(j, dot) return val[j] > 0 and not E.fits(dot, v, val[j]) end
        if c < N and bad(i + 1, P.h[r][c]) then return true end
        if c > 1 and bad(i - 1, P.h[r][c - 1]) then return true end
        if r < N and bad(i + N, P.v[r][c]) then return true end
        if r > 1 and bad(i - N, P.v[r - 1][c]) then return true end
        return false
    end
    local function checkSolved()
        for i = 1, N * N do if val[i] == 0 or clash(i) then return false end end
        return true
    end
    local function filled() local n = 0 for i = 1, N * N do if val[i] > 0 then n = n + 1 end end return n end

    local function geom(w, h)
        local cell = math.floor(math.min(w - 30, h - 30) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function status(msg)
        if msg then G.set(msg) return end
        if done then G.set("Solved! ★  New puzzle for another") return end
        G.set(string.format("%s · %d/%d · solved %d%s", LEVELS[level], filled(), N * N, solved[level], notesMode and " · notes" or ""))
    end
    local function paint(bb, x0, y0, w, h)
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x0, y0, w, h, K.WHITE)
        local selv = sel and val[sel] or 0
        local nq = N <= 6 and 3 or 4
        for i = 1, N * N do
            local r, c = rc(i)
            local cx, cy = x0 + ox + (c - 1) * cell, y0 + oy + (r - 1) * cell
            local bg = done and K.C.lgreen or (i == sel and K.C.lyellow or K.rgb(0xF7, 0xF4, 0xEC))
            K.fill(bb, cx, cy, cell, cell, bg)
            local v = val[i]
            if v > 0 then
                local given = P.giv[i] > 0
                if not done and selv > 0 and v == selv and i ~= sel then K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.34), K.rgb(0xFF, 0xE0, 0x80)) end
                K.drawText(bb, tostring(v), math.floor(cell * 0.5), cx, cy, cell, cell, given and K.BLACK or (clash(i) and K.C.red or K.C.blue), given)
            elseif notes[i] > 0 then
                local qw = math.floor(cell / nq)
                local rows = math.ceil(N / nq)
                local qh = math.floor(cell / rows)
                for d = 1, N do
                    if band(notes[i], lshift(1, d - 1)) ~= 0 then
                        K.drawText(bb, tostring(d), math.floor(cell * 0.2), cx + ((d - 1) % nq) * qw, cy + math.floor((d - 1) / nq) * qh, qw, qh, K.DARK)
                    end
                end
            end
        end
        local gl = K.rgb(0x90, 0x90, 0x90)
        for k = 0, N do
            local t = (k == 0 or k == N) and 5 or 2
            K.fill(bb, x0 + ox + k * cell - math.floor(t / 2), y0 + oy, t, N * cell, k % N == 0 and K.BLACK or gl)
            K.fill(bb, x0 + ox, y0 + oy + k * cell - math.floor(t / 2), N * cell, t, k % N == 0 and K.BLACK or gl)
        end
        if sel and not done then
            local r, c = rc(sel)
            K.rbox(bb, x0 + ox + (c - 1) * cell + 3, y0 + oy + (r - 1) * cell + 3, cell - 6, cell - 6, false, K.C.orange, 4, 6)
        end
        -- the dots, on the borders between squares
        local dr = math.max(9, math.floor(cell * 0.11))
        local function dot(px, py, kind)
            if kind == 0 then return end
            if kind == 2 then K.circle(bb, px, py, dr, K.BLACK)
            else K.circle(bb, px, py, dr, K.BLACK); K.circle(bb, px, py, dr - 4, K.WHITE) end
        end
        for r = 1, N do for c = 1, N do
            local cx, cy = x0 + ox + (c - 1) * cell, y0 + oy + (r - 1) * cell
            if c < N then dot(cx + cell, cy + math.floor(cell / 2), P.h[r][c]) end
            if r < N then dot(cx + math.floor(cell / 2), cy + cell, P.v[r][c]) end
        end end
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        st:saveSetting("game", not done and { N = N, h = P.h, v = P.v, giv = P.giv, sol = P.sol, val = val, notes = notes } or nil)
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
        if P.giv[sel] > 0 then return status("That number is part of the puzzle") end
        push(sel)
        if d == 0 then val[sel] = 0; notes[sel] = 0
        elseif notesMode and val[sel] == 0 then notes[sel] = bxor(notes[sel], lshift(1, d - 1))
        else
            val[sel] = val[sel] == d and 0 or d
            if val[sel] > 0 then
                local r, c = rc(sel)
                for k = 1, N do
                    notes[(r - 1) * N + k] = band(notes[(r - 1) * N + k], bit.bnot(lshift(1, d - 1)))
                    notes[(k - 1) * N + c] = band(notes[(k - 1) * N + c], bit.bnot(lshift(1, d - 1)))
                end
            end
        end
        if checkSolved() then done = true; sel = nil; solved[level] = solved[level] + 1 end
        save(); status(); G.redraw(done)
    end
    local saved = st:readSetting("game")
    -- a damaged saved puzzle is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        if type(t) ~= "table" or type(t.h) ~= "table" or type(t.v) ~= "table" or type(t.giv) ~= "table" or type(t.sol) ~= "table" then return false end
        local n = t.N
        local okN = false
        for _, z in ipairs(SIZES) do if n == z then okN = true end end
        if not okN then return false end
        if (t.val ~= nil and type(t.val) ~= "table") or (t.notes ~= nil and type(t.notes) ~= "table") then return false end
        for i = 1, n * n do
            if not okn(t.giv[i], 0, n) or not okn(t.sol[i], 1, n) then return false end
            if t.val and t.val[i] ~= nil and not okn(t.val[i], 0, n) then return false end
            if t.notes and t.notes[i] ~= nil and not okn(t.notes[i], 0, 2 ^ n - 1) then return false end
        end
        for r = 1, n do
            for _, rows in ipairs({ t.h, t.v }) do
                local row = rows[r]
                if row ~= nil then
                    if type(row) ~= "table" then return false end
                    for c = 1, n do if row[c] ~= nil and not okn(row[c], 0, 2) then return false end end
                end
            end
        end
        return true
    end
    if okSaved(saved) then
        N = saved.N
        P = { N = N, h = saved.h, v = saved.v, giv = saved.giv, sol = saved.sol }
        val, notes, undo = saved.val or {}, saved.notes or {}, {}
        for i = 1, N * N do val[i] = val[i] or P.giv[i]; notes[i] = notes[i] or 0 end
        -- saved rows of dots may have lost their last (nil) entries: fill with "no dot"
        for r = 1, N do P.h[r] = P.h[r] or {}; P.v[r] = P.v[r] or {} for c = 1, N do P.h[r][c] = P.h[r][c] or 0; P.v[r][c] = P.v[r][c] or 0 end end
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
        UIManager:close(m)
        save()
        if N ~= oldN then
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
        G = K.game{ title = "Kropki", color = K.rgb(0x44, 0x44, 0x55), square = true, paint = paint, on_close = on_close,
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
                if P.giv[i] == 0 and (val[i] > 0 or notes[i] > 0) then put(0) else status(); G.redraw() end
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
                for i = 1, N * N do if val[i] > 0 and val[i] ~= P.sol[i] then pick = i break end end
                if pick then sel = pick; push(pick); val[pick] = 0; save(); G.redraw(); return status("That number was wrong: cleared") end
                if sel and val[sel] == 0 then pick = sel end
                if not pick then for i = 1, N * N do if val[i] == 0 then pick = i break end end end
                if not pick then return end
                sel = pick
                local was = notesMode
                notesMode = false
                put(P.sol[pick])
                notesMode = was
              end } } } }
        status(); G.show()
    end
    build()
end
