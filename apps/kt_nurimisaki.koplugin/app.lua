-- Nurimisaki: shade squares so the rest is one connected area with no 2×2 block and its dead ends are the circles
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("nurimisaki")
    local SIZES = { 5, 6, 7 }
    local LEVELS = { "Easy 5×5", "Medium 6×6", "Hard 7×7" }
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    -- a damaged tally keeps what is readable
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, math.huge) then solved[i] = 0 end end
    local N, circ, sol, cur, undo, done, showErr
    local G
    -- cur: 0 empty, 1 shaded, 2 dot (unshaded)
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done or not cur then st:delSetting("game")
        else
            local cs = {}
            for i, n in pairs(circ) do cs[#cs + 1] = { i, n } end
            st:saveSetting("game", { N = N, circ = cs, sol = sol, cur = cur })
        end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.work("Making a " .. N .. "×" .. N .. " puzzle…", function()
            local p
            for _ = 1, 20 do p = E.generate(N) if p then break end end
            return p
        end, function(p)
            if not p then return K.info("Couldn't make a puzzle, try again") end
            circ, sol, cur = p.circ, p.sol, {}
            for i = 1, N * N do cur[i] = 0 end
            undo, done, showErr = {}, false, false
            save()
            if after then after() end
        end)
    end
    local function rc(i) return math.floor((i - 1) / N) + 1, (i - 1) % N + 1 end
    local function white(i) return cur[i] ~= 1 end
    -- 2×2 blocks of definitely unshaded squares (dots or circles)
    local function blocks()
        local bad = {}
        for r = 1, N - 1 do for c = 1, N - 1 do
            local i = (r - 1) * N + c
            local function wd(j) return cur[j] == 2 or circ[j] end
            if wd(i) and wd(i + 1) and wd(i + N) and wd(i + N + 1) then bad[i], bad[i + 1], bad[i + N], bad[i + N + 1] = true, true, true, true end
        end end
        return bad
    end
    local function checkDone()
        for i = 1, N * N do if (cur[i] == 1) ~= (sol[i] == 0) then return end end
        done = true
        solved[level] = solved[level] + 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local shaded = 0
        for i = 1, N * N do if cur[i] == 1 then shaded = shaded + 1 end end
        G.set(string.format("%s · %d shaded%s", LEVELS[level], shaded, next(blocks()) and " · a 2×2 open block (red)" or ""))
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function paint(bb, x, y, w, h)
        if not cur then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xD6, 0xE2, 0xEA))
        K.fill(bb, x + ox, y + oy, cell * N, cell * N, K.WHITE)
        local bad = blocks()
        for i = 1, N * N do
            local r, c = rc(i)
            local px, py = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            if cur[i] == 1 then
                K.fill(bb, px + 2, py + 2, cell - 4, cell - 4, (showErr and sol[i] == 1) and K.C.orange or (done and K.rgb(0x2A, 0x5A, 0x3A) or K.rgb(0x30, 0x40, 0x50)))
            elseif bad[i] then
                K.fill(bb, px + 2, py + 2, cell - 4, cell - 4, K.rgb(0xF8, 0xC8, 0xC0))
            end
            if circ[i] then
                local rad = math.floor(cell * 0.36)
                K.circle(bb, px + math.floor(cell / 2), py + math.floor(cell / 2), rad, K.BLACK)
                K.circle(bb, px + math.floor(cell / 2), py + math.floor(cell / 2), rad - 4, K.WHITE)
                if circ[i] > 0 then K.drawText(bb, tostring(circ[i]), math.floor(cell * 0.4), px, py, cell, cell, K.BLACK, true) end
            elseif cur[i] == 2 then
                K.circle(bb, px + math.floor(cell / 2), py + math.floor(cell / 2), math.floor(cell * 0.08), (showErr and sol[i] == 0) and K.C.orange or K.rgb(0x60, 0x60, 0x60))
            end
        end
        for k = 0, N do
            K.fill(bb, x + ox + k * cell - 1, y + oy, 2, cell * N, K.rgb(0x90, 0x98, 0xA0))
            K.fill(bb, x + ox, y + oy + k * cell - 1, cell * N, 2, K.rgb(0x90, 0x98, 0xA0))
        end
        K.border(bb, x + ox - 2, y + oy - 2, cell * N + 4, cell * N + 4, 4, K.BLACK)
    end
    local function tap(tx, ty)
        if done or not cur then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local i = (r - 1) * N + c
        if circ[i] then return status("Circles are always open (unshaded)") end
        undo[#undo + 1] = { i, cur[i] }
        -- empty → shaded → dot → empty
        cur[i] = (cur[i] + 1) % 3
        showErr = false
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local saved = st:readSetting("game")
    -- a damaged saved puzzle is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        if type(t) ~= "table" or t.N ~= SIZES[level] or type(t.cur) ~= "table" or type(t.sol) ~= "table" then return false end
        for i = 1, t.N * t.N do if not okn(t.cur[i], 0, 2) or not okn(t.sol[i], 0, 1) then return false end end
        if t.circ ~= nil and type(t.circ) ~= "table" then return false end
        for _, q in ipairs(t.circ or {}) do
            if type(q) ~= "table" or not okn(q[1], 1, t.N * t.N) or not okn(q[2], 0, 2 * t.N) then return false end
        end
        return true
    end
    if okSaved(saved) then
        N, sol, cur = saved.N, saved.sol, saved.cur
        circ = {}
        for _, q in ipairs(saved.circ or {}) do circ[q[1]] = q[2] end
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Nurimisaki", color = K.rgb(0x2A, 0x4A, 0x6A), paint = paint, tap = tap, on_close = on_close, rows = {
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
                if (cur[i] == 1 and sol[i] == 1) or (cur[i] == 2 and sol[i] == 0) then wrong = wrong + 1 end
            end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " square" .. (wrong == 1 and " is" or "s are") .. " wrong (orange)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do
                if (cur[i] == 1 and sol[i] == 1) or (cur[i] == 2 and sol[i] == 0) then pick = i break end
            end
            if not pick then
                local open = {}
                for i = 1, N * N do if not circ[i] and cur[i] == 0 then open[#open + 1] = i end end
                if #open > 0 then pick = open[math.random(#open)] end
            end
            if not pick then return end
            undo[#undo + 1] = { pick, cur[pick] }
            cur[pick] = sol[pick] == 0 and 1 or 2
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
            K.confirm("Clear the grid?", function()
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
