-- Tapa: shade squares so each clue lists the shaded runs around it, all shaded squares join up, and no 2×2 is shaded
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("tapa")
    local SIZES = { 6, 7, 8, 10 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8", "Expert 10×10" }
    -- a damaged file must not stop the app from opening: bad settings go back to defaults, the solved
    -- counts keep every readable number, and a bad saved puzzle is dropped for a new one (checked below)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, 1e9) then solved[i] = 0 end end
    -- cur: 0 empty, 1 shaded, 2 dot (sure it is white)
    local N, clues, sol, cur, undo, done, showErr
    local G
    local INK = K.rgb(0x2E, 0x3A, 0x5A)

    local function packClues()
        local t = {}
        for i, l in pairs(clues) do t[#t + 1] = { i, l } end
        return t
    end
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game") else st:saveSetting("game", { N = N, clues = packClues(), sol = sol, cur = cur }) end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.busy("Making a " .. N .. "×" .. N .. " puzzle…", function() return E.generate(N) end, function(c, s)
            if not c then return K.info("Couldn't make a puzzle, try again.") end
            clues, sol = c, s
            cur, undo, done, showErr = {}, {}, false, false
            for i = 1, N * N do cur[i] = 0 end
            save()
            if after then after() end
        end)
    end
    local function shadedGrid()
        local g = {}
        for i = 1, N * N do g[i] = cur[i] == 1 and 1 or 0 end
        return g
    end
    -- per clue: 0 open, 1 met (ring all decided), 2 wrong
    local function clueState()
        local g = shadedGrid()
        local s = {}
        for i, l in pairs(clues) do
            local rc = E.ringCells(N, i)
            local open = false
            for k = 1, 8 do local j = rc[k] if j and not clues[j] and cur[j] == 0 then open = true end end
            local now = E.key(E.clueOf(N, g, i))
            local want = E.key(l)
            if not open then s[i] = (now == want) and 1 or 2
            else
                -- too many shaded already? compare total shaded with the clue's sum
                local sum, have = 0, 0
                for _, v in ipairs(l) do sum = sum + v end
                for k = 1, 8 do local j = rc[k] if j and cur[j] == 1 then have = have + 1 end end
                s[i] = have > sum and 2 or 0
            end
        end
        return s
    end
    local function empties()
        local n = 0
        for i = 1, N * N do if not clues[i] and cur[i] == 0 then n = n + 1 end end
        return n
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local g = shadedGrid()
        local s = LEVELS[level] .. " · " .. empties() .. " blank"
        if #E.blocks(N, g) > 0 then s = s .. " · a shaded 2×2 (red)"
        elseif not E.oneGroup(N, g) then s = s .. " · shaded squares not joined yet" end
        G.set(s)
    end
    local function checkDone()
        for i = 1, N * N do
            if not clues[i] and (cur[i] == 1) ~= (sol[i] == 1) then return end
        end
        done = true
        solved[level] = solved[level] + 1
        -- fill the rest with dots so the finished grid reads cleanly
        for i = 1, N * N do if not clues[i] and cur[i] == 0 then cur[i] = 2 end end
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function drawClue(bb, l, x0, y0, cell, col)
        local n = #l
        if n == 1 then
            K.drawText(bb, tostring(l[1]), math.floor(cell * 0.55), x0, y0, cell, cell, col, true)
        elseif n == 2 then
            local fs = math.floor(cell * 0.42)
            K.drawText(bb, tostring(l[1]), fs, x0, y0, math.floor(cell / 2) + 4, cell, col, true)
            K.drawText(bb, tostring(l[2]), fs, x0 + math.floor(cell / 2) - 4, y0, math.floor(cell / 2) + 4, cell, col, true)
        else
            local fs = math.floor(cell * 0.32)
            local hw = math.floor(cell / 2)
            for k, v in ipairs(l) do
                local cx = x0 + ((k - 1) % 2) * hw
                local cy = y0 + math.floor((k - 1) / 2) * hw
                if n == 3 and k == 3 then cx = x0 + math.floor(hw / 2) end
                K.drawText(bb, tostring(v), fs, cx, cy, hw, hw, col, true)
            end
        end
    end
    local function paint(bb, x, y, w, h)
        if not cur then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xDC, 0xDE, 0xE4))
        local cs = clueState()
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            local v = cur[i]
            if clues[i] then
                K.fill(bb, cx, cy, cell, cell, cs[i] == 1 and K.rgb(0xD4, 0xEE, 0xD0) or (cs[i] == 2 and K.rgb(0xF6, 0xC8, 0xC0) or K.WHITE))
            elseif v == 1 then
                local wrong = showErr and sol[i] ~= 1
                K.fill(bb, cx, cy, cell, cell, done and K.rgb(0x2A, 0x6A, 0x3A) or (wrong and K.C.red or INK))
            else
                K.fill(bb, cx, cy, cell, cell, K.rgb(0xF6, 0xF4, 0xEE))
                if v == 2 then
                    local wrong = showErr and sol[i] == 1
                    K.circle(bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.max(5, math.floor(cell / 10)), wrong and K.C.red or K.rgb(0x80, 0x84, 0x90))
                end
            end
            K.border(bb, cx, cy, cell, cell, 1, K.rgb(0x9A, 0x9C, 0xA4))
            if clues[i] then drawClue(bb, clues[i], cx, cy, cell, cs[i] == 2 and K.C.red or K.BLACK) end
        end end
        for _, i in ipairs(E.blocks(N, shadedGrid())) do
            local r, c = math.floor((i - 1) / N), (i - 1) % N
            K.rbox(bb, x + ox + c * cell + 6, y + oy + r * cell + 6, 2 * cell - 12, 2 * cell - 12, false, K.C.red, 6, 10)
        end
        K.border(bb, x + ox - 3, y + oy - 3, cell * N + 6, cell * N + 6, 4, K.BLACK)
    end
    local function tap(tx, ty)
        if done or not cur then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local i = (r - 1) * N + c
        if clues[i] then return status("Clue squares stay white") end
        undo[#undo + 1] = { i, cur[i] }
        -- empty → shaded → dot → empty
        cur[i] = (cur[i] + 1) % 3
        showErr = false
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local function okSaved(t)
        if type(t) ~= "table" or t.N ~= SIZES[level] or type(t.clues) ~= "table" or type(t.cur) ~= "table" or type(t.sol) ~= "table" then return false end
        local n = t.N * t.N
        for i = 1, n do if not okn(t.cur[i], 0, 2) or not okn(t.sol[i], 0, 1) then return false end end
        for _, p in ipairs(t.clues) do
            if type(p) ~= "table" or not okn(p[1], 1, n) or type(p[2]) ~= "table" or #p[2] < 1 or #p[2] > 4 then return false end
            for _, v in ipairs(p[2]) do if not okn(v, 0, 8) then return false end end
        end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        N, sol, cur = saved.N, saved.sol, saved.cur
        clues = {}
        for _, p in ipairs(saved.clues) do clues[p[1]] = p[2] end
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Tapa", color = INK, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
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
                if not clues[i] and ((cur[i] == 1 and sol[i] ~= 1) or (cur[i] == 2 and sol[i] == 1)) then wrong = wrong + 1 end
            end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " square" .. (wrong == 1 and " is" or "s are") .. " wrong (red)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do
                if not clues[i] and ((cur[i] == 1 and sol[i] ~= 1) or (cur[i] == 2 and sol[i] == 1)) then pick = i break end
            end
            if not pick then
                -- a blank square that should be shaded, else any blank
                local want, any = {}, {}
                for i = 1, N * N do
                    if not clues[i] and cur[i] == 0 then any[#any + 1] = i; if sol[i] == 1 then want[#want + 1] = i end end
                end
                local from = #want > 0 and want or any
                if #from > 0 then pick = from[math.random(#from)] end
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
