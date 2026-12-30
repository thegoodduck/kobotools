-- Yin-Yang: fill every square black or white so each colour is one connected group, with no 2×2 of one colour
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("yinyang")
    local SIZES = { 6, 7, 8, 9 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8", "Expert 9×9" }
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    -- a damaged tally keeps what is readable
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, math.huge) then solved[i] = 0 end end
    local N, giv, sol, cur, undo, done, showErr
    local G

    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game") else st:saveSetting("game", { N = N, giv = giv, sol = sol, cur = cur }) end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.work("Making a " .. N .. "×" .. N .. " puzzle…", function() return E.generate(N) end, function(g, s)
            giv, sol = g, s
            cur, undo, done, showErr = {}, {}, false, false
            for i = 1, N * N do cur[i] = giv[i] end
            save()
            if after then after() end
        end)
    end
    -- problems to show: 2×2 blocks of one colour, and colours split into pieces (when the grid is full)
    local function problems()
        local badBlock = {}
        for r = 1, N - 1 do for c = 1, N - 1 do
            local i = (r - 1) * N + c
            local a, b, x, d = cur[i], cur[i + 1], cur[i + N], cur[i + N + 1]
            if a ~= 0 and a == b and b == x and x == d then badBlock[#badBlock + 1] = { r, c } end
        end end
        local full = true
        for i = 1, N * N do if cur[i] == 0 then full = false break end end
        local split = {}
        if full then
            for v = 1, 2 do if not E.connected(N, cur, v) then split[v] = true end end
        end
        return badBlock, full, split
    end
    local function counts()
        local n = { [0] = 0, 0, 0 }
        for i = 1, N * N do n[cur[i]] = n[cur[i]] + 1 end
        return n
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local bb, full, split = problems()
        local n = counts()
        local s = string.format("%s · %d squares left", LEVELS[level], n[0])
        if #bb > 0 then s = s .. " · a 2×2 of one colour" elseif full and (split[1] or split[2]) then s = s .. " · " .. (split[1] and "black" or "white") .. " is in pieces" end
        G.set(s)
    end
    local function checkDone()
        local bb, full, split = problems()
        if full and #bb == 0 and not split[1] and not split[2] then
            done = true
            solved[level] = solved[level] + 1
        end
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function paint(bb, x, y, w, h)
        if not cur then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xD8, 0xD4, 0xCC))
        local bad, _, split = problems()
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            K.fill(bb, cx, cy, cell, cell, K.rgb(0xF4, 0xF0, 0xE6))
            K.border(bb, cx, cy, cell, cell, 2, K.rgb(0x9A, 0x96, 0x8C))
            local v = cur[i]
            local mid, rad = math.floor(cell / 2), math.floor(cell * 0.38)
            if v ~= 0 then
                local wrong = showErr and v ~= sol[i]
                K.circle(bb, cx + mid, cy + mid, rad, wrong and K.C.red or K.BLACK)
                if v == 2 then K.circle(bb, cx + mid, cy + mid, rad - (wrong and 6 or 4), K.WHITE) end
                -- the given ones carry a mark in the middle
                if giv[i] ~= 0 then K.circle(bb, cx + mid, cy + mid, math.floor(rad * 0.28), v == 1 and K.rgb(0xA8, 0xA8, 0xA8) or K.rgb(0x40, 0x40, 0x40)) end
                if done then K.circle(bb, cx + mid, cy + mid, math.floor(rad * 0.28), K.C.green) end
            end
        end end
        for _, q in ipairs(bad) do
            K.rbox(bb, x + ox + (q[2] - 1) * cell + 4, y + oy + (q[1] - 1) * cell + 4, 2 * cell - 8, 2 * cell - 8, false, K.C.red, 5, 10)
        end
        K.border(bb, x + ox - 3, y + oy - 3, cell * N + 6, cell * N + 6, 4, K.BLACK)
    end
    local function tap(tx, ty)
        if done or not cur then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local i = (r - 1) * N + c
        if giv[i] ~= 0 then return status("That one is given") end
        undo[#undo + 1] = { i, cur[i] }
        -- empty → black → white → empty
        cur[i] = (cur[i] + 1) % 3
        showErr = false
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local saved = st:readSetting("game")
    -- a damaged saved puzzle is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        if type(t) ~= "table" or t.N ~= SIZES[level] or type(t.giv) ~= "table" or type(t.cur) ~= "table" or type(t.sol) ~= "table" then return false end
        for i = 1, t.N * t.N do
            if not okn(t.giv[i], 0, 2) or not okn(t.cur[i], 0, 2) or not okn(t.sol[i], 1, 2) then return false end
        end
        return true
    end
    if okSaved(saved) then
        N, giv, sol, cur = saved.N, saved.giv, saved.sol, saved.cur
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Yin-Yang", color = K.rgb(0x3A, 0x3A, 0x44), square = true, paint = paint, tap = tap, on_close = on_close, rows = {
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
            -- a wrong square first, else an empty one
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
                for i = 1, N * N do if giv[i] == 0 and cur[i] ~= 0 then undo[#undo + 1] = { i, cur[i] }; cur[i] = 0 end end
                showErr = false; save(); status(); G.redraw(true)
            end)
          end } } } }
    if cur then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
