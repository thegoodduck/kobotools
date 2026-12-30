-- Easy as ABC: place each letter once in every row and column; the edge letters say which comes first from that side
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("abc")
    local CFG = { { 5, 3 }, { 6, 4 }, { 6, 5 } }
    local LEVELS = { "Easy 5×5 · A–C", "Medium 6×6 · A–D", "Hard 6×6 · A–E" }
    local LET = { "A", "B", "C", "D", "E", "F" }
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #CFG) then level = 1 end
    -- a damaged tally keeps what is readable
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #CFG do if not okn(solved[i], 0, math.huge) then solved[i] = 0 end end
    local N, L, P, sol, cur, given, undo, done, showErr, pen
    local G
    local BLANK = -1

    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done or not P then st:delSetting("game")
        else
            local g = {}
            for k, v in pairs(given) do g[#g + 1] = { k, v } end
            st:saveSetting("game", { N = N, L = L, top = P.top, bottom = P.bottom, left = P.left, right = P.right, given = g, sol = sol, cur = cur })
        end
        st:flush()
    end
    local function idx(r, c) return (r - 1) * N + c end
    local function newPuzzle(after)
        N, L = CFG[level][1], CFG[level][2]
        K.work("Making a puzzle…", function() return E.generate(N, L) end, function(p)
            P = p
            sol, cur, given = {}, {}, {}
            for r = 1, N do for c = 1, N do sol[idx(r, c)] = p.sol[r][c]; cur[idx(r, c)] = 0 end end
            for k, v in pairs(p.given or {}) do
                local r, c = math.floor(k / 16), k % 16
                given[idx(r, c)] = v
                cur[idx(r, c)] = v
            end
            undo, done, showErr, pen = {}, false, false, 1
            save()
            if after then after() end
        end)
    end
    -- duplicate letters in a row or column
    local function dups()
        local bad = {}
        for r = 1, N do
            local seen = {}
            for c = 1, N do local v = cur[idx(r, c)] if v > 0 then if seen[v] then bad[idx(r, c)] = true; bad[seen[v]] = true else seen[v] = idx(r, c) end end end
        end
        for c = 1, N do
            local seen = {}
            for r = 1, N do local v = cur[idx(r, c)] if v > 0 then if seen[v] then bad[idx(r, c)] = true; bad[seen[v]] = true else seen[v] = idx(r, c) end end end
        end
        return bad
    end
    -- a clue: 1 = met, 2 = broken, 0 = open. line = list of cell indexes from that side
    local function clueState(v, line)
        if v == 0 then return 0 end
        local blanks, letters = 0, 0
        for _, i in ipairs(line) do
            local x = cur[i]
            if x > 0 then
                if x ~= v then return 2 end
                return 1
            elseif x == BLANK then blanks = blanks + 1 end
        end
        if blanks > N - L then return 2 end
        return 0
    end
    local function line(side, k)
        local t = {}
        for j = 1, N do
            if side == "top" then t[j] = idx(j, k)
            elseif side == "bottom" then t[j] = idx(N - j + 1, k)
            elseif side == "left" then t[j] = idx(k, j)
            else t[j] = idx(k, N - j + 1) end
        end
        return t
    end
    local function checkDone()
        for i = 1, N * N do
            if sol[i] > 0 then if cur[i] ~= sol[i] then return end
            elseif cur[i] > 0 then return end
        end
        done = true
        solved[level] = solved[level] + 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local placed = 0
        for i = 1, N * N do if cur[i] > 0 then placed = placed + 1 end end
        local nd = 0
        for _ in pairs(dups()) do nd = nd + 1 end
        G.set(string.format("%s · %d of %d letters%s", LEVELS[level], placed, N * L, nd > 0 and " · a letter twice (red)" or ""))
    end
    -- layout: clue band around the grid, the pen palette below
    local function geom(w, h)
        local pal = 130
        local cell = math.floor(math.min(w - 20, h - pal - 30) / (N + 2))
        local gw = cell * (N + 2)
        local ox = math.floor((w - gw) / 2) + cell
        local oy = math.floor((h - pal - gw) / 2) + cell
        return cell, ox, oy, h - pal + 10, pal - 20
    end
    local function penBoxes(w, h)
        local _, _, _, py, ph = geom(w, h)
        local n = L + 1
        local bw = math.min(140, math.floor((w - 40) / n) - 12)
        local x0 = math.floor((w - (n * (bw + 12) - 12)) / 2)
        local t = {}
        for k = 1, n do t[k] = { x = x0 + (k - 1) * (bw + 12), y = py, w = bw, h = ph, v = k <= L and k or BLANK } end
        return t
    end
    local function paint(bb, x, y, w, h)
        if not cur then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xE4, 0xE0, 0xD6))
        K.fill(bb, x + ox, y + oy, cell * N, cell * N, K.WHITE)
        local bad = dups()
        local fs = math.floor(cell * 0.55)
        for r = 1, N do for c = 1, N do
            local i = idx(r, c)
            local px, py = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            if given[i] then K.fill(bb, px, py, cell, cell, K.rgb(0xE8, 0xE8, 0xE8)) end
            local v = cur[i]
            if v > 0 then
                local col = K.BLACK
                if bad[i] then col = K.C.red
                elseif showErr and v ~= sol[i] then col = K.C.orange
                elseif given[i] then col = K.BLACK
                elseif done then col = K.rgb(0x2A, 0x6A, 0x3A)
                else col = K.C.blue end
                K.drawText(bb, LET[v], fs, px, py, cell, cell, col, true)
            elseif v == BLANK then
                local k = math.floor(cell * 0.16)
                local col = (showErr and sol[i] > 0) and K.C.orange or K.rgb(0x90, 0x90, 0x90)
                K.line(bb, px + cell / 2 - k, py + cell / 2 - k, px + cell / 2 + k, py + cell / 2 + k, 3, col)
                K.line(bb, px + cell / 2 - k, py + cell / 2 + k, px + cell / 2 + k, py + cell / 2 - k, 3, col)
            end
        end end
        for k = 0, N do
            K.fill(bb, x + ox + k * cell - 1, y + oy, 2, cell * N, K.rgb(0x80, 0x80, 0x80))
            K.fill(bb, x + ox, y + oy + k * cell - 1, cell * N, 2, K.rgb(0x80, 0x80, 0x80))
        end
        K.border(bb, x + ox - 2, y + oy - 2, cell * N + 4, cell * N + 4, 4, K.BLACK)
        -- the clues
        local cfs = math.floor(cell * 0.45)
        local function clue(side, k, v, px, py)
            if v == 0 then return end
            local s = clueState(v, line(side, k))
            local col = s == 1 and K.rgb(0x2A, 0x8A, 0x4A) or (s == 2 and K.C.red or K.BLACK)
            if s == 1 then K.circle(bb, px + cell / 2, py + cell / 2, math.floor(cell * 0.34), K.C.lgreen) end
            K.drawText(bb, LET[v], cfs, px, py, cell, cell, col, true)
        end
        for k = 1, N do
            clue("top", k, P.top[k], x + ox + (k - 1) * cell, y + oy - cell)
            clue("bottom", k, P.bottom[k], x + ox + (k - 1) * cell, y + oy + N * cell)
            clue("left", k, P.left[k], x + ox - cell, y + oy + (k - 1) * cell)
            clue("right", k, P.right[k], x + ox + N * cell, y + oy + (k - 1) * cell)
        end
        -- pens
        for _, b in ipairs(penBoxes(w, h)) do
            local on = pen == b.v
            K.rbox(bb, x + b.x, y + b.y, b.w, b.h, on and K.C.lyellow or K.WHITE, on and K.C.orange or K.BLACK, on and 5 or 2, 16)
            K.drawText(bb, b.v == BLANK and "✕" or LET[b.v], 48, x + b.x, y + b.y, b.w, b.h, b.v == BLANK and K.DARK or K.C.blue, true)
        end
    end
    local function set(i, v)
        if cur[i] == v then return end
        undo[#undo + 1] = { i, cur[i] }
        cur[i] = v
    end
    local function tap(tx, ty)
        if done or not cur then return end
        for _, b in ipairs(penBoxes(G.bw, G.bh)) do
            if tx >= b.x and tx < b.x + b.w and ty >= b.y and ty < b.y + b.h then pen = b.v; return G.redraw() end
        end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local i = idx(r, c)
        if given[i] then return status("That letter is given") end
        -- tapping with the same pen clears the square
        set(i, cur[i] == pen and 0 or pen)
        showErr = false
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local saved = st:readSetting("game")
    -- a damaged saved puzzle is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        if type(t) ~= "table" or t.N ~= CFG[level][1] or t.L ~= CFG[level][2] or type(t.cur) ~= "table" or type(t.sol) ~= "table" then return false end
        for i = 1, t.N * t.N do
            if not okn(t.cur[i], BLANK, t.L) or not okn(t.sol[i], 0, t.L) then return false end
        end
        for _, side in ipairs({ "top", "bottom", "left", "right" }) do
            if type(t[side]) ~= "table" then return false end
            for k = 1, t.N do if not okn(t[side][k], 0, t.L) then return false end end
        end
        if t.given ~= nil and type(t.given) ~= "table" then return false end
        for _, p in ipairs(t.given or {}) do
            if type(p) ~= "table" or not okn(p[1], 1, t.N * t.N) or not okn(p[2], BLANK, t.L) then return false end
        end
        return true
    end
    if okSaved(saved) then
        N, L, sol, cur = saved.N, saved.L, saved.sol, saved.cur
        P = { top = saved.top, bottom = saved.bottom, left = saved.left, right = saved.right }
        given = {}
        for _, p in ipairs(saved.given or {}) do given[p[1]] = p[2] end
        undo, done, showErr, pen = {}, false, false, 1
    end
    G = K.game{ title = "Easy as ABC", color = K.rgb(0x3A, 0x5A, 0x8A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            cur[u[1]] = u[2]; showErr = false
            save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
            if done then return end
            local wrong = 0
            for i = 1, N * N do
                if (cur[i] > 0 and cur[i] ~= sol[i]) or (cur[i] == BLANK and sol[i] > 0) then wrong = wrong + 1 end
            end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " square" .. (wrong == 1 and " is" or "s are") .. " wrong (orange)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do
                if (cur[i] > 0 and cur[i] ~= sol[i]) or (cur[i] == BLANK and sol[i] > 0) then pick = i break end
            end
            if not pick then
                local open = {}
                for i = 1, N * N do if cur[i] == 0 and sol[i] > 0 then open[#open + 1] = i end end
                if #open > 0 then pick = open[math.random(#open)] end
            end
            if not pick then return end
            set(pick, sol[pick] > 0 and sol[pick] or BLANK)
            showErr = false
            checkDone(); save(); status(); G.redraw(done)
          end } },
        { { text = "New", callback = fresh },
          { text = "Size…", callback = function()
            local names = {}
            for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and ("  ✓" .. solved[i]) or "") end
            K.choose("Size", names, function(i) level = i; fresh() end)
          end },
          { text = "Clear", callback = function()
            if done then return end
            K.confirm("Clear all your letters?", function()
                for i = 1, N * N do if cur[i] ~= 0 and not given[i] then undo[#undo + 1] = { i, cur[i] }; cur[i] = 0 end end
                showErr = false; save(); status(); G.redraw(true)
            end)
          end } } } }
    if cur then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
