-- Hidoku: fill in 1…N² so each number touches the next, sideways or diagonally
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("hidoku")
    local SIZES = { 5, 6, 7, 8 }
    local LEVELS = { "Easy 5×5", "Medium 6×6", "Hard 7×7", "Expert 8×8" }
    -- a damaged file must not stop the app from opening: bad settings go back to defaults, the solved
    -- counts keep every readable number, and a bad saved puzzle is dropped for a new one (checked below)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, 1e9) then solved[i] = 0 end end
    local N, given, sol, cur, undo, done, showErr, pen
    local G
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done or not cur then st:delSetting("game")
        else
            local g = {}
            for i, k in pairs(given) do g[#g + 1] = { i, k } end
            st:saveSetting("game", { N = N, given = g, sol = sol, cur = cur, pen = pen })
        end
        st:flush()
    end
    local function where()
        local t = {}
        for i = 1, N * N do if cur[i] > 0 then t[cur[i]] = i end end
        return t
    end
    -- the first number not yet on the board after k (wrapping round)
    local function nextMissing(k)
        local w = where()
        for d = 1, N * N do
            local x = (k + d - 1) % (N * N) + 1
            if not w[x] then return x end
        end
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.busy("Making a " .. N .. "×" .. N .. " puzzle…", function() return E.generate(N) end, function(p)
            given, sol, cur = p.given, p.sol, {}
            for i = 1, N * N do cur[i] = given[i] or 0 end
            undo, done, showErr = {}, false, false
            pen = nextMissing(1) or 1
            if cur and where()[1] == nil then pen = 1 end
            save()
            if after then after() end
        end)
    end
    local function rc(i) return math.floor((i - 1) / N) + 1, (i - 1) % N + 1 end
    -- numbers whose neighbour in the sequence is on the board but not touching
    local function breaks()
        local w = where()
        local bad = {}
        for k = 1, N * N - 1 do
            local a, b = w[k], w[k + 1]
            if a and b and E.cheb(N, a, b) ~= 1 then bad[a], bad[b] = true, true end
        end
        return bad
    end
    local function checkDone()
        for i = 1, N * N do if cur[i] ~= sol[i] then return end end
        done = true
        solved[level] = solved[level] + 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local left = 0
        for i = 1, N * N do if cur[i] == 0 then left = left + 1 end end
        G.set(string.format("Next: %d · tap a square · %d left%s", pen or 0, left, next(breaks()) and " · a broken link (red)" or ""))
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function paint(bb, x, y, w, h)
        if not cur then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xE6, 0xE0, 0xD2))
        K.fill(bb, x + ox, y + oy, cell * N, cell * N, K.WHITE)
        local w2 = where()
        local bad = breaks()
        -- where the pen number can go: next to the number before it (and the one after, if placed)
        local hint = {}
        if pen and not done then
            local a, b = w2[pen - 1], w2[pen + 1]
            for i = 1, N * N do
                if cur[i] == 0 and (a or b) and (not a or E.cheb(N, i, a) == 1) and (not b or E.cheb(N, i, b) == 1) then hint[i] = true end
            end
        end
        local fs = math.floor(cell * (N * N >= 100 and 0.36 or 0.42))
        for i = 1, N * N do
            local r, c = rc(i)
            local px, py = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            if given[i] then K.fill(bb, px, py, cell, cell, K.rgb(0xEC, 0xEC, 0xEC))
            elseif hint[i] then K.fill(bb, px, py, cell, cell, K.C.lyellow) end
            local v = cur[i]
            if v > 0 then
                local col
                if bad[i] then col = K.C.red
                elseif showErr and v ~= sol[i] then col = K.C.orange
                elseif given[i] then col = K.BLACK
                elseif done then col = K.rgb(0x2A, 0x6A, 0x3A)
                else col = K.C.blue end
                K.drawText(bb, tostring(v), fs, px, py, cell, cell, col, given[i] and true or false)
                if pen and v == pen - 1 and not done then K.border(bb, px + 4, py + 4, cell - 8, cell - 8, 3, K.C.orange, 10) end
            end
        end
        for k = 0, N do
            K.fill(bb, x + ox + k * cell - 1, y + oy, 2, cell * N, K.rgb(0x98, 0x98, 0x98))
            K.fill(bb, x + ox, y + oy + k * cell - 1, cell * N, 2, K.rgb(0x98, 0x98, 0x98))
        end
        K.border(bb, x + ox - 2, y + oy - 2, cell * N + 4, cell * N + 4, 4, K.BLACK)
    end
    local function tap(tx, ty)
        if done or not cur then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local i = (r - 1) * N + c
        showErr = false
        if given[i] then
            -- carry on from a given number
            pen = nextMissing(cur[i])
        elseif cur[i] > 0 then
            -- pick a placed number up again
            undo[#undo + 1] = { i, cur[i], pen }
            pen = cur[i]
            cur[i] = 0
        else
            if not pen then return end
            undo[#undo + 1] = { i, 0, pen }
            cur[i] = pen
            pen = nextMissing(pen)
            checkDone()
        end
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local function okSaved(t)
        if type(t) ~= "table" or t.N ~= SIZES[level] or type(t.cur) ~= "table" or type(t.sol) ~= "table" or type(t.given) ~= "table" then return false end
        local n = t.N * t.N
        if t.pen ~= nil and not okn(t.pen, 1, n) then return false end
        for i = 1, n do if not okn(t.cur[i], 0, n) or not okn(t.sol[i], 1, n) then return false end end
        for _, q in ipairs(t.given) do if type(q) ~= "table" or not okn(q[1], 1, n) or not okn(q[2], 1, n) then return false end end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        N, sol, cur, pen = saved.N, saved.sol, saved.cur, saved.pen
        given = {}
        for _, q in ipairs(saved.given) do given[q[1]] = q[2] end
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Hidoku", color = K.rgb(0x6A, 0x3A, 0x3A), paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            cur[u[1]] = u[2]; pen = u[3]; showErr = false
            save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
            if done then return end
            local wrong = 0
            for i = 1, N * N do if cur[i] > 0 and cur[i] ~= sol[i] then wrong = wrong + 1 end end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " number" .. (wrong == 1 and " is" or "s are") .. " wrong (orange)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do if cur[i] > 0 and cur[i] ~= sol[i] then pick = i break end end
            if not pick then
                -- the pen number, if it's missing; otherwise any
                for i = 1, N * N do if cur[i] == 0 and sol[i] == pen then pick = i end end
                if not pick then
                    local open = {}
                    for i = 1, N * N do if cur[i] == 0 then open[#open + 1] = i end end
                    if #open > 0 then pick = open[math.random(#open)] end
                end
            end
            if not pick then return end
            undo[#undo + 1] = { pick, cur[pick], pen }
            cur[pick] = 0
            for i = 1, N * N do if cur[i] == sol[pick] and i ~= pick then cur[i] = 0 end end
            cur[pick] = sol[pick]
            if pen == sol[pick] or not pen then pen = nextMissing(sol[pick]) end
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
            K.confirm("Clear your numbers?", function()
                for i = 1, N * N do if cur[i] > 0 and not given[i] then undo[#undo + 1] = { i, cur[i], pen }; cur[i] = 0 end end
                pen = nextMissing(1) or 1
                if where()[1] == nil then pen = 1 end
                showErr = false; save(); status(); G.redraw(true)
            end)
          end } } } }
    if cur then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
