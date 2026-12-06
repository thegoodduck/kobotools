-- LITS: shade one L, I, T or S tetromino in every region; all shading joins up, no 2×2,
-- and the same shape never touches itself across a wall
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("lits")
    local SIZES = { 6, 7, 8 }
    local MAXR = { 6, 6, 7 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8" }
    local level = st:readSetting("level") or 1
    if not SIZES[level] then level = 1 end
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local N, reg, nreg, sol, cur, undo, done, showErr
    local G
    local INK = K.rgb(0x30, 0x34, 0x3C)
    local SHAPE = { L = K.rgb(0x2E, 0x6C, 0xC8), I = K.rgb(0xC8, 0x3A, 0x32), T = K.rgb(0x2E, 0x9A, 0x4A), S = K.rgb(0xE0, 0x8A, 0x1E) }

    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game") else st:saveSetting("game", { N = N, reg = reg, nreg = nreg, sol = sol, cur = cur }) end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.work("Making a " .. N .. "×" .. N .. " puzzle…", function() return E.generate(N, MAXR[level]) end, function(r, n, s)
            if not r then return K.info("Couldn't make a puzzle, try again.") end
            reg, nreg, sol = r, n, s
            cur, undo, done, showErr = {}, {}, false, false
            for i = 1, N * N do cur[i] = 0 end
            save()
            if after then after() end
        end)
    end
    local function grid()
        local g = {}
        for i = 1, N * N do g[i] = cur[i] == 1 and 1 or 0 end
        return g
    end
    -- per region: its letter when it holds exactly one tetromino, and whether it is over-full
    local function shapes()
        local per = {}
        for k = 1, nreg do per[k] = {} end
        for i = 1, N * N do if cur[i] == 1 then local t = per[reg[i]]; t[#t + 1] = i end end
        local letter, over = {}, {}
        for k = 1, nreg do
            local cells = per[k]
            if #cells > 4 then over[k] = true
            elseif #cells == 4 then
                local h = {}
                for i = 1, N * N do h[i] = 0 end
                for _, i in ipairs(cells) do h[i] = 1 end
                if E.joined(N, h) then
                    local rc = {}
                    for q, i in ipairs(cells) do rc[q] = { math.floor((i - 1) / N), (i - 1) % N } end
                    letter[k] = E.letter(rc)
                end
            end
        end
        return letter, over
    end
    -- squares where the same letter touches across a wall
    local function clashes(letter)
        local bad = {}
        for i = 1, N * N do
            if cur[i] == 1 and letter[reg[i]] then
                for _, j in ipairs{ (i - 1) % N < N - 1 and i + 1 or nil, i + N <= N * N and i + N or nil } do
                    if j and cur[j] == 1 and reg[j] ~= reg[i] and letter[reg[j]] == letter[reg[i]] then bad[i] = true; bad[j] = true end
                end
            end
        end
        return bad
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local letter, over = shapes()
        local nset = 0
        for k = 1, nreg do if letter[k] then nset = nset + 1 end end
        local s = string.format("%s · %d of %d regions done", LEVELS[level], nset, nreg)
        local g = grid()
        if #E.blocks(N, g) > 0 then s = s .. " · a shaded 2×2"
        elseif next(clashes(letter)) then s = s .. " · same shapes touch"
        elseif next(over) then s = s .. " · a region has more than 4"
        elseif nset == nreg and not E.joined(N, g) then s = s .. " · shading not joined" end
        G.set(s)
    end
    local function checkDone()
        for i = 1, N * N do if (cur[i] == 1) ~= (sol[i] == 1) then return end end
        done = true
        solved[level] = solved[level] + 1
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function paint(bb, x, y, w, h)
        if not cur then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xDC, 0xDC, 0xE0))
        local letter, over = shapes()
        local bad = clashes(letter)
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            local v = cur[i]
            if v == 1 then
                local L = letter[reg[i]]
                local col = L and SHAPE[L] or INK
                if (showErr and sol[i] ~= 1) or over[reg[i]] then col = K.C.red end
                K.fill(bb, cx, cy, cell, cell, col)
                if L then K.drawText(bb, L, math.floor(cell * 0.36), cx, cy, cell, cell, K.WHITE, true) end
                if bad[i] then K.rbox(bb, cx + 4, cy + 4, cell - 8, cell - 8, false, K.BLACK, 5, 8) end
            else
                K.fill(bb, cx, cy, cell, cell, K.rgb(0xF8, 0xF6, 0xF0))
                if v == 2 then
                    local wrong = showErr and sol[i] == 1
                    K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.max(5, math.floor(cell / 10)), wrong and K.C.red or K.rgb(0x80, 0x84, 0x90))
                end
            end
            K.border(bb, cx, cy, cell, cell, 1, K.rgb(0xB0, 0xB0, 0xB8))
        end end
        for _, i in ipairs(E.blocks(N, grid())) do
            local r, c = math.floor((i - 1) / N), (i - 1) % N
            K.rbox(bb, x + ox + c * cell + 6, y + oy + r * cell + 6, 2 * cell - 12, 2 * cell - 12, false, K.C.red, 6, 10)
        end
        local wall = math.max(4, math.floor(cell / 16))
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            if c < N and reg[i + 1] ~= reg[i] then K.fill(bb, cx + cell - math.floor(wall / 2), cy - math.floor(wall / 2), wall, cell + wall, K.BLACK) end
            if r < N and reg[i + N] ~= reg[i] then K.fill(bb, cx - math.floor(wall / 2), cy + cell - math.floor(wall / 2), cell + wall, wall, K.BLACK) end
        end end
        K.border(bb, x + ox - 3, y + oy - 3, cell * N + 6, cell * N + 6, 5, K.BLACK)
    end
    local function tap(tx, ty)
        if done or not cur then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local i = (r - 1) * N + c
        undo[#undo + 1] = { i, cur[i] }
        cur[i] = (cur[i] + 1) % 3
        showErr = false
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local saved = st:readSetting("game")
    if type(saved) == "table" and saved.N == SIZES[level] and type(saved.reg) == "table" and type(saved.cur) == "table"
        and type(saved.sol) == "table" and tonumber(saved.nreg) then
        N, reg, nreg, sol, cur = saved.N, saved.reg, saved.nreg, saved.sol, saved.cur
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "LITS", color = INK, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            cur[u[1]] = u[2]; showErr = false
            save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
            if done then return end
            local wrong = 0
            for i = 1, N * N do if (cur[i] == 1 and sol[i] ~= 1) or (cur[i] == 2 and sol[i] == 1) then wrong = wrong + 1 end end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " square" .. (wrong == 1 and " is" or "s are") .. " wrong (red)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do if (cur[i] == 1 and sol[i] ~= 1) or (cur[i] == 2 and sol[i] == 1) then pick = i break end end
            if not pick then
                local want = {}
                for i = 1, N * N do if cur[i] == 0 and sol[i] == 1 then want[#want + 1] = i end end
                if #want > 0 then pick = want[math.random(#want)] end
            end
            if not pick then return end
            undo[#undo + 1] = { pick, cur[pick] }
            cur[pick] = sol[pick] == 1 and 1 or 2
            showErr = false
            checkDone(); save(); status(); G.redraw(done)
          end } },
        { { text = "New", callback = fresh },
          { text = "Size…", callback = function()
            local names = {}
            for i, l in ipairs(LEVELS) do names[i] = l .. ((solved[i] or 0) > 0 and ("  ✓" .. solved[i]) or "") end
            K.choose("Size", names, function(i) level = i; fresh() end)
          end },
          { text = "Clear", callback = function()
            if done then return end
            K.confirm("Clear all your squares?", function()
                for i = 1, N * N do if cur[i] ~= 0 then undo[#undo + 1] = { i, cur[i] }; cur[i] = 0 end end
                showErr = false; save(); status(); G.redraw(true)
            end)
          end } } } }
    if cur then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
