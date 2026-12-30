-- Creek: shade squares so each corner number counts the shaded squares around it, and the white squares stay joined
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("creek")
    local SIZES = { 6, 7, 8, 9 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8", "Expert 9×9" }
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    -- a damaged tally keeps what is readable
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, math.huge) then solved[i] = 0 end end
    local N, clue, sol, cur, undo, done, showErr
    local G

    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game")
        else
            -- clue has holes: store it as a list of { corner, value }
            local cl = {}
            for k = 1, (N + 1) * (N + 1) do if clue[k] then cl[#cl + 1] = { k, clue[k] } end end
            st:saveSetting("game", { N = N, clue = cl, sol = sol, cur = cur })
        end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.work("Making a " .. N .. "×" .. N .. " puzzle…", function() return E.generate(N) end, function(c, s)
            clue, sol = c, s
            cur, undo, done, showErr = {}, {}, false, false
            for i = 1, N * N do cur[i] = 0 end
            save()
            if after then after() end
        end)
    end
    -- a corner: 0 = fine so far, 1 = met, 2 = broken
    local function cornerState(k)
        local v = clue[k]
        local sh, un = 0, 0
        for _, y in ipairs(E.cornerCells(N, k)) do if cur[y] == 1 then sh = sh + 1 elseif cur[y] == 0 then un = un + 1 end end
        if sh > v or sh + un < v then return 2 end
        if sh == v then return 1 end
        return 0
    end
    local function asWhite()
        local g = {}
        for i = 1, N * N do g[i] = cur[i] == 1 and 1 or 2 end
        return g
    end
    local function checkDone()
        local g = asWhite()
        for k = 1, (N + 1) * (N + 1) do
            if clue[k] then
                local s = 0
                for _, y in ipairs(E.cornerCells(N, k)) do if g[y] == 1 then s = s + 1 end end
                if s ~= clue[k] then return end
            end
        end
        if not E.whiteConnected(N, g) then return end
        done = true
        solved[level] = solved[level] + 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local broken, open = 0, 0
        for k = 1, (N + 1) * (N + 1) do if clue[k] then local s = cornerState(k) if s == 2 then broken = broken + 1 elseif s == 0 then open = open + 1 end end end
        local s = string.format("%s · %d number%s to go", LEVELS[level], open, open == 1 and "" or "s")
        if broken > 0 then s = s .. " · " .. broken .. " broken (red)"
        elseif open == 0 and not E.whiteConnected(N, asWhite()) then s = s .. " · the white squares are split" end
        G.set(s)
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 70, h - 70) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function paint(bb, x, y, w, h)
        if not cur then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xE4, 0xEC, 0xE8))
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            local v = cur[i]
            local wrong = showErr and v ~= 0 and v ~= sol[i]
            K.fill(bb, cx, cy, cell, cell, v == 1 and (wrong and K.C.red or K.rgb(0x2E, 0x5A, 0x7A)) or K.WHITE)
            if v == 2 then K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.09), wrong and K.C.red or K.rgb(0x7A, 0x8A, 0x84)) end
            K.border(bb, cx, cy, cell, cell, 2, K.rgb(0x8A, 0x9A, 0x94))
        end end
        K.border(bb, x + ox - 3, y + oy - 3, cell * N + 6, cell * N + 6, 4, K.BLACK)
        -- the numbers sit on the corners
        local rad = math.max(20, math.floor(cell * 0.24))
        for k = 1, (N + 1) * (N + 1) do
            local v = clue[k]
            if v then
                local i, j = math.floor((k - 1) / (N + 1)), (k - 1) % (N + 1)
                local px, py = x + ox + j * cell, y + oy + i * cell
                local s = done and 1 or cornerState(k)
                K.circle(bb, px, py, rad, K.BLACK)
                K.circle(bb, px, py, rad - 3, s == 2 and K.C.lred or (s == 1 and K.rgb(0xD8, 0xF0, 0xD8) or K.WHITE))
                K.drawText(bb, tostring(v), math.floor(rad * 1.2), px - rad, py - rad, 2 * rad, 2 * rad, s == 2 and K.C.red or K.BLACK, true)
            end
        end
    end
    local function tap(tx, ty)
        if done or not cur then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local i = (r - 1) * N + c
        undo[#undo + 1] = { i, cur[i] }
        -- empty → shaded → white dot → empty
        cur[i] = (cur[i] + 1) % 3
        showErr = false
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local saved = st:readSetting("game")
    -- a damaged saved puzzle is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        if type(t) ~= "table" or t.N ~= SIZES[level] or type(t.clue) ~= "table" or type(t.cur) ~= "table" or type(t.sol) ~= "table" then return false end
        for i = 1, t.N * t.N do if not okn(t.cur[i], 0, 2) or not okn(t.sol[i], 0, 2) then return false end end
        for _, q in ipairs(t.clue) do
            if type(q) ~= "table" or not okn(q[1], 1, (t.N + 1) * (t.N + 1)) or not okn(q[2], 0, 4) then return false end
        end
        return true
    end
    if okSaved(saved) then
        N, sol, cur = saved.N, saved.sol, saved.cur
        clue = {}
        for _, q in ipairs(saved.clue) do clue[q[1]] = q[2] end
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Creek", color = K.rgb(0x2E, 0x5A, 0x7A), square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            cur[u[1]] = u[2]; showErr = false
            save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
            if done then return end
            local wrong = 0
            for i = 1, N * N do if cur[i] ~= 0 and cur[i] ~= sol[i] then wrong = wrong + 1 end end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " square" .. (wrong == 1 and " is" or "s are") .. " wrong (red)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do if cur[i] ~= 0 and cur[i] ~= sol[i] then pick = i break end end
            if not pick then
                local empty = {}
                for i = 1, N * N do if cur[i] == 0 then empty[#empty + 1] = i end end
                if #empty > 0 then pick = empty[math.random(#empty)] end
            end
            if not pick then return end
            undo[#undo + 1] = { pick, cur[pick] }
            cur[pick] = sol[pick]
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
