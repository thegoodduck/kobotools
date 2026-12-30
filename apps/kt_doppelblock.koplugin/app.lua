-- Doppelblock: shade two squares in every row and column, the numbers 1..N-2 in the rest; clues give the sum between the shades
return function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("doppelblock")
    local LEVELS = { "Easy 5×5", "Medium 6×6", "Hard 6×6 (fewer clues)", "Expert 7×7" }
    local SIZES, DROP = { 5, 6, 6, 7 }, { 0, 3, 12, 0 }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0, 0 }
    -- damaged settings: a bad level goes back to Easy, bad counts read as 0 (readable ones are kept)
    if not SIZES[level] then level = 1 end
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #LEVELS do if type(solved[i]) ~= "number" or solved[i] < 0 then solved[i] = 0 end end
    local N, P, val, sel, done, undo, G, build
    -- val[i]: nil empty, 0 shaded, -1 marked "not shaded", 1..N-2 a number

    local function newPuzzle()
        N = SIZES[level]
        local p
        for _ = 1, 10 do p = E.generate(N, 4, DROP[level]) if p then break end end
        P = p
        val, undo, sel, done = {}, {}, nil, false
        for i, v in pairs(P.giv) do val[i] = v end
    end
    local function idx(r, c) return (r - 1) * N + c end
    local function given(i) return P.giv[i] ~= nil end
    -- state of one line: list of cell indices
    local function lineInfo(cells, clue)
        local shades, seen, dup, full = 0, {}, {}, true
        for _, i in ipairs(cells) do
            local v = val[i]
            if v == 0 then shades = shades + 1
            elseif v and v > 0 then
                if seen[v] then dup[v] = true end
                seen[v] = true
            else full = false end
        end
        local sumState -- nil unknown, true right, false wrong
        if clue and shades == 2 then
            local a, s, ok = nil, 0, true
            for _, i in ipairs(cells) do
                local v = val[i]
                if v == 0 then if a then break else a = true end
                elseif a then if v and v > 0 then s = s + v else ok = false end end
            end
            if ok then sumState = s == clue elseif s > clue then sumState = false end
        end
        return { shades = shades, dup = dup, full = full, sum = sumState }
    end
    local function rowCells(r) local t = {} for c = 1, N do t[c] = idx(r, c) end return t end
    local function colCells(c) local t = {} for r = 1, N do t[r] = idx(r, c) end return t end
    local function infos()
        local rows, cols = {}, {}
        for r = 1, N do rows[r] = lineInfo(rowCells(r), P.rows[r]) end
        for c = 1, N do cols[c] = lineInfo(colCells(c), P.cols[c]) end
        return rows, cols
    end
    local function checkSolved()
        for i = 1, N * N do
            local v = val[i]
            if v == -1 then v = nil end
            if v ~= P.sol[i] then return false end
        end
        return true
    end
    local function filled() local n = 0 for i = 1, N * N do if val[i] and val[i] >= 0 then n = n + 1 end end return n end

    local function geom(w, h)
        local cell = math.floor(math.min(w - 20, h - 20) / (N + 1))
        local ox = math.floor((w - cell * (N + 1)) / 2)
        local oy = math.floor((h - cell * (N + 1)) / 2)
        return cell, ox + cell, oy + cell -- grid origin after the clue row/column
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set("Solved! ★  New puzzle for another") end
        G.set(string.format("%s · %d/%d · solved %d", LEVELS[level], filled(), N * N, solved[level]))
    end
    local SHADE = K.rgb(0x33, 0x33, 0x44)
    local function paint(bb, x0, y0, w, h)
        local cell, gx, gy = geom(w, h)
        K.fill(bb, x0, y0, w, h, K.WHITE)
        local rows, cols = infos()
        local selv = sel and val[sel]
        -- clues
        local function clue(cx, cy, n, info)
            if not n then return end
            local col = K.DARK
            if info.sum == true then col = K.C.green elseif info.sum == false then col = K.C.red end
            K.rbox(bb, cx + 6, cy + 6, cell - 12, cell - 12, K.rgb(0xEE, 0xEA, 0xF6), false, 0, 10)
            K.drawText(bb, tostring(n), math.floor(cell * 0.42), cx, cy, cell, cell, col, true)
        end
        for r = 1, N do clue(x0 + gx - cell, y0 + gy + (r - 1) * cell, P.rows[r], rows[r]) end
        for c = 1, N do clue(x0 + gx + (c - 1) * cell, y0 + gy - cell, P.cols[c], cols[c]) end
        for r = 1, N do for c = 1, N do
            local i = idx(r, c)
            local cx, cy = x0 + gx + (c - 1) * cell, y0 + gy + (r - 1) * cell
            local v = val[i]
            local bg = done and K.C.lgreen or (i == sel and K.C.lyellow or K.rgb(0xF7, 0xF4, 0xEC))
            if v == 0 then bg = done and K.rgb(0x2E, 0x6E, 0x3E) or SHADE end
            K.fill(bb, cx, cy, cell, cell, bg)
            if v == 0 then
                local bad = rows[r].shades > 2 or cols[c].shades > 2
                if bad then K.drawText(bb, "✕", math.floor(cell * 0.4), cx, cy, cell, cell, K.C.red, true) end
                if i == sel then K.rbox(bb, cx + 4, cy + 4, cell - 8, cell - 8, false, K.C.yellow, 4, 6) end
            elseif v == -1 then
                K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.max(5, math.floor(cell * 0.07)), K.rgb(0x90, 0x90, 0x90))
            elseif v then
                local bad = rows[r].dup[v] or cols[c].dup[v]
                if not done and selv and selv > 0 and v == selv and i ~= sel then
                    K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.34), K.rgb(0xFF, 0xE0, 0x80))
                end
                K.drawText(bb, tostring(v), math.floor(cell * 0.5), cx, cy, cell, cell, given(i) and K.BLACK or (bad and K.C.red or K.C.blue), given(i))
            end
        end end
        local gl = K.rgb(0x90, 0x90, 0x90)
        for k = 0, N do
            local t = (k == 0 or k == N) and 5 or 2
            K.fill(bb, x0 + gx + k * cell - math.floor(t / 2), y0 + gy, t, N * cell, (k == 0 or k == N) and K.BLACK or gl)
            K.fill(bb, x0 + gx, y0 + gy + k * cell - math.floor(t / 2), N * cell, t, (k == 0 or k == N) and K.BLACK or gl)
        end
        if sel and not done and val[sel] ~= 0 then
            local r, c = math.floor((sel - 1) / N) + 1, (sel - 1) % N + 1
            K.rbox(bb, x0 + gx + (c - 1) * cell + 3, y0 + gy + (r - 1) * cell + 3, cell - 6, cell - 6, false, K.C.orange, 4, 6)
        end
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        local v = {}
        for i = 1, N * N do v[i] = val[i] or -9 end
        st:saveSetting("game", not done and { N = N, rows = P.rows, cols = P.cols, giv = P.giv, sol = P.sol, val = v, level = level } or nil)
        st:flush()
    end
    local function cellAt(tx, ty)
        local cell, gx, gy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - gx) / cell), math.floor((ty - gy) / cell)
        if r >= 0 and r < N and c >= 0 and c < N then return r * N + c + 1 end
    end
    local function put(d) -- d: number, 0 shade, -1 dot, nil erase
        if done then return end
        if not sel then return status("Tap a square first") end
        if given(sel) then return status("That number is part of the puzzle") end
        undo[#undo + 1] = { sel, val[sel] }
        if #undo > 300 then table.remove(undo, 1) end
        if d == nil then val[sel] = nil
        elseif val[sel] == d then val[sel] = nil
        else val[sel] = d end
        if checkSolved() then done = true; sel = nil; solved[level] = solved[level] + 1 end
        save(); status(); G.redraw(done)
    end
    local saved = st:readSetting("game")
    -- a damaged saved puzzle is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
        if type(t) ~= "table" or t.level ~= level or t.N ~= SIZES[level] then return false end
        if type(t.rows) ~= "table" or type(t.cols) ~= "table" or type(t.sol) ~= "table" or type(t.val) ~= "table" then return false end
        if t.giv ~= nil and type(t.giv) ~= "table" then return false end
        local n = t.N
        for i = 1, n do
            if t.rows[i] ~= nil and type(t.rows[i]) ~= "number" then return false end
            if t.cols[i] ~= nil and type(t.cols[i]) ~= "number" then return false end
        end
        for i = 1, n * n do
            if not okn(t.sol[i], 0, n - 2) then return false end
            if t.val[i] ~= nil and t.val[i] ~= -9 and not okn(t.val[i], -1, n - 2) then return false end
        end
        for i, v in pairs(t.giv or {}) do if not okn(i, 1, n * n) or v ~= t.sol[i] then return false end end
        return true
    end
    if okSaved(saved) then
        N = saved.N
        P = { N = N, rows = saved.rows, cols = saved.cols, giv = saved.giv or {}, sol = saved.sol }
        val, undo, sel, done = {}, {}, nil, false
        for i = 1, N * N do local v = saved.val[i] if v and v ~= -9 then val[i] = v end end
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
        local row1 = {}
        for d = 1, N - 2 do row1[d] = { text = tostring(d), callback = function() put(d) end } end
        row1[#row1 + 1] = { text = "■", callback = function() put(0) end }
        row1[#row1 + 1] = { text = "•", callback = function() put(-1) end }
        G = K.game{ title = "Doppelblock", color = K.rgb(0x3A, 0x3A, 0x6A), square = true, paint = paint, on_close = on_close,
            tap = function(tx, ty)
                local i = cellAt(tx, ty)
                if not i or done then return end
                if sel == i then sel = nil else sel = i end
                status(); G.redraw()
            end,
            hold = function(tx, ty)
                -- hold: shade (or unshade) the square straight away
                local i = cellAt(tx, ty)
                if not i or done then return end
                sel = i
                put(0)
            end,
            rows = {
            row1,
            { { text = "Erase", callback = function() put(nil) end },
              { text = "New", callback = fresh },
              { text = "Level…", callback = function() K.choose("Puzzle", LEVELS, function(i) level = i; fresh() end) end },
              { text = "Undo", callback = function()
                local u = table.remove(undo)
                if not u or done then return end
                val[u[1]] = u[2]; sel = u[1]
                save(); status(); G.redraw()
              end },
              { text = "Hint", callback = function()
                if done then return end
                for i = 1, N * N do
                    local v = val[i]
                    if v and v >= 0 and v ~= P.sol[i] then sel = i; val[i] = nil; save(); G.redraw(); return status("That square was wrong: cleared") end
                end
                local pick = (sel and not val[sel]) and sel
                if not pick then for i = 1, N * N do if not val[i] or val[i] == -1 then pick = i break end end end
                if not pick then return end
                sel = pick
                put(P.sol[pick])
              end } } } }
        status(); G.show()
    end
    build()
end
