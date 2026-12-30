-- Straights: fill the white squares so no number repeats in a line and every white run is a set of consecutive numbers
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local bit = require("bit")
    local band, bxor, lshift = bit.band, bit.bxor, bit.lshift
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("straights")
    local SIZES = { 6, 7, 8, 9 }
    local EXTRA = { 4, 3, 3, 2 } -- given numbers added back on top of the minimum
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8", "Expert 9×9" }
    -- a damaged file must not stop the app from opening: bad settings go back to defaults, the solved
    -- counts keep every readable number, and a bad saved puzzle is dropped for a new one (checked below)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, 1e9) then solved[i] = 0 end end
    local N, P, comps, of, val, notes, sel, done, undo
    local notesMode = false
    local G, build

    local function prep()
        comps, of = E.compartments(P)
    end
    local function newPuzzle()
        N = SIZES[level]
        local p
        for _ = 1, 10 do p = E.generate(N, 4) if p then break end end
        local blanks = {}
        for i = 1, N * N do if not p.black[i] and not p.giv[i] then blanks[#blanks + 1] = i end end
        for a = #blanks, 2, -1 do local b = math.random(a) blanks[a], blanks[b] = blanks[b], blanks[a] end
        for k = 1, math.min(EXTRA[level], #blanks) do p.giv[blanks[k]] = p.sol[blanks[k]] end
        P = p
        prep()
        val, notes, undo = {}, {}, {}
        for i = 1, N * N do val[i] = P.giv[i] or 0; notes[i] = 0 end
        sel, done = nil, false
    end
    local function rc(i) return math.floor((i - 1) / N) + 1, (i - 1) % N + 1 end
    local function numAt(i) if P.black[i] then return P.bnum[i] or 0 end return val[i] end
    -- wrong: same number elsewhere in the row/column, or its run can no longer be consecutive
    local function clash(i)
        local v = val[i]
        if v == 0 or P.black[i] then return false end
        local r, c = rc(i)
        for k = 1, N do
            local a, b = (r - 1) * N + k, (k - 1) * N + c
            if a ~= i and numAt(a) == v then return true end
            if b ~= i and numAt(b) == v then return true end
        end
        for _, k in ipairs(of[i]) do
            local run = comps[k]
            local lo, hi = 99, 0
            for _, j in ipairs(run) do if val[j] > 0 then lo = math.min(lo, val[j]); hi = math.max(hi, val[j]) end end
            if hi - lo > #run - 1 then return true end
        end
        return false
    end
    local function checkSolved()
        for i = 1, N * N do if not P.black[i] and val[i] ~= P.sol[i] then return false end end
        return true
    end
    local function counts()
        local n, f = 0, 0
        for i = 1, N * N do if not P.black[i] then n = n + 1 if val[i] > 0 then f = f + 1 end end end
        return f, n
    end

    local function geom(w, h)
        local cell = math.floor(math.min(w - 30, h - 30) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function status(msg)
        if msg then G.set(msg) return end
        if done then G.set("Solved! ★  New puzzle for another") return end
        local f, n = counts()
        G.set(string.format("%s · %d/%d · solved %d%s", LEVELS[level], f, n, solved[level], notesMode and " · notes" or ""))
    end
    local BLACK = K.rgb(0x22, 0x22, 0x2A)
    local function paint(bb, x0, y0, w, h)
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x0, y0, w, h, K.WHITE)
        local selv = sel and val[sel] or 0
        local nq = N <= 6 and 3 or (N <= 8 and 4 or 3)
        -- the run(s) of the selected square, lightly tinted
        local inRun = {}
        if sel and not done then for _, k in ipairs(of[sel] or {}) do for _, j in ipairs(comps[k]) do inRun[j] = true end end end
        for i = 1, N * N do
            local r, c = rc(i)
            local cx, cy = x0 + ox + (c - 1) * cell, y0 + oy + (r - 1) * cell
            if P.black[i] then
                K.fill(bb, cx, cy, cell, cell, BLACK)
                if P.bnum[i] then K.drawText(bb, tostring(P.bnum[i]), math.floor(cell * 0.5), cx, cy, cell, cell, K.WHITE, true) end
            else
                local bg = done and K.C.lgreen or (i == sel and K.C.lyellow or (inRun[i] and K.rgb(0xEE, 0xF2, 0xFA) or K.rgb(0xF7, 0xF4, 0xEC)))
                K.fill(bb, cx, cy, cell, cell, bg)
                local v = val[i]
                if v > 0 then
                    local given = P.giv[i] ~= nil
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
        end
        local gl = K.rgb(0x90, 0x90, 0x90)
        for k = 0, N do
            local t = (k == 0 or k == N) and 5 or 2
            K.fill(bb, x0 + ox + k * cell - math.floor(t / 2), y0 + oy, t, N * cell, (k == 0 or k == N) and K.BLACK or gl)
            K.fill(bb, x0 + ox, y0 + oy + k * cell - math.floor(t / 2), N * cell, t, (k == 0 or k == N) and K.BLACK or gl)
        end
        if sel and not done then
            local r, c = rc(sel)
            K.rbox(bb, x0 + ox + (c - 1) * cell + 3, y0 + oy + (r - 1) * cell + 3, cell - 6, cell - 6, false, K.C.orange, 4, 6)
        end
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game")
        else
            local bl, bn, gv, so = {}, {}, {}, {}
            for i = 1, N * N do
                bl[i] = P.black[i] and 1 or 0
                bn[i] = P.bnum[i] or 0
                gv[i] = P.giv[i] or 0
                so[i] = P.sol[i] or 0
            end
            st:saveSetting("game", { N = N, black = bl, bnum = bn, giv = gv, sol = so, val = val, notes = notes, level = level })
        end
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
        if not sel then return status("Tap a white square first") end
        if P.giv[sel] then return status("That number is part of the puzzle") end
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
    local function okSaved(t)
        if type(t) ~= "table" or t.level ~= level or t.N ~= SIZES[level] then return false end
        local N = t.N
        for _, k in ipairs({ "black", "bnum", "giv", "sol", "val", "notes" }) do if type(t[k]) ~= "table" then return false end end
        for i = 1, N * N do
            if (t.black[i] ~= 0 and t.black[i] ~= 1) or not okn(t.bnum[i], 0, N) or not okn(t.giv[i], 0, N) or not okn(t.sol[i], 0, N)
                or not okn(t.val[i], 0, N) or not okn(t.notes[i], 0, 2 ^ N - 1) then return false end
        end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        N = saved.N
        P = { N = N, black = {}, bnum = {}, giv = {}, sol = {} }
        for i = 1, N * N do
            if saved.black[i] == 1 then P.black[i] = true end
            if (saved.bnum[i] or 0) > 0 then P.bnum[i] = saved.bnum[i] end
            if (saved.giv[i] or 0) > 0 then P.giv[i] = saved.giv[i] end
            P.sol[i] = saved.sol[i] or 0
        end
        prep()
        val, notes, undo = {}, {}, {}
        for i = 1, N * N do val[i] = (saved.val and saved.val[i]) or P.giv[i] or 0; notes[i] = (saved.notes and saved.notes[i]) or 0 end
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
        G = K.game{ title = "Straights", color = K.rgb(0x2A, 0x2A, 0x3A), square = true, paint = paint, on_close = on_close,
            tap = function(tx, ty)
                local i = cellAt(tx, ty)
                if not i or done or P.black[i] then return end
                if sel == i then sel = nil else sel = i end
                status(); G.redraw()
            end,
            hold = function(tx, ty)
                local i = cellAt(tx, ty)
                if not i or done or P.black[i] then return end
                sel = i
                if not P.giv[i] and (val[i] > 0 or notes[i] > 0) then put(0) else status(); G.redraw() end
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
                for i = 1, N * N do if not P.black[i] and val[i] > 0 and val[i] ~= P.sol[i] then pick = i break end end
                if pick then sel = pick; push(pick); val[pick] = 0; save(); G.redraw(); return status("That number was wrong: cleared") end
                if sel and val[sel] == 0 then pick = sel end
                if not pick then for i = 1, N * N do if not P.black[i] and val[i] == 0 then pick = i break end end end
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
