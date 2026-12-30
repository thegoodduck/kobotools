-- Shakashaka: put black triangles in white squares so every white area becomes a rectangle (straight or 45°)
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("shakashaka")
    local SIZES = { 6, 7, 8 }
    local LEVELS = { "Easy 6×6", "Medium 7×7", "Hard 8×8" }
    -- a damaged file must not stop the app from opening: bad settings go back to defaults, the solved
    -- counts keep every readable number, and a bad saved puzzle is dropped for a new one (checked below)
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level")
    if not okn(level, 1, #SIZES) then level = 1 end
    local solved = st:readSetting("solved")
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #SIZES do if not okn(solved[i], 0, 1e9) then solved[i] = 0 end end
    local N, black, sol, cur, undo, done, showErr
    local G
    local DOT = 5 -- cur: 0 empty, 1..4 triangle (black corner TL, TR, BR, BL), 5 dot (sure it's white)
    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done or not cur then st:delSetting("game")
        else
            local b = {}
            for i, n in pairs(black) do b[#b + 1] = { i, n } end
            st:saveSetting("game", { N = N, black = b, sol = sol, cur = cur })
        end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.busy("Making a " .. N .. "×" .. N .. " puzzle…", function()
            local p
            for _ = 1, 20 do p = E.generate(N) if p then break end end
            return p
        end, function(p)
            if not p then return K.info("Couldn't make a puzzle, try again") end
            black, sol, cur = p.black, p.sol, {}
            for i = 1, N * N do cur[i] = 0 end
            undo, done, showErr = {}, false, false
            save()
            if after then after() end
        end)
    end
    local function rc(i) return math.floor((i - 1) / N) + 1, (i - 1) % N + 1 end
    local function val(i) local v = cur[i] return (v >= 1 and v <= 4) and v or 0 end
    -- grid corners where the white area bends the wrong way (all four squares round them filled in or dotted)
    local function badCorners()
        local bad = {}
        local function get(r, c)
            if r < 1 or r > N or c < 1 or c > N then return nil, true end
            local i = (r - 1) * N + c
            if black[i] then return nil, true end
            return val(i), false
        end
        for r = 0, N do for c = 0, N do
            local settled = true
            for _, q in ipairs({ { r, c }, { r, c + 1 }, { r + 1, c }, { r + 1, c + 1 } }) do
                local a, b = q[1], q[2]
                if a >= 1 and a <= N and b >= 1 and b <= N then
                    local i = (a - 1) * N + b
                    if not black[i] and cur[i] == 0 then settled = false end
                end
            end
            if settled and not E.vertexOK(get, r, c) then bad[#bad + 1] = { r, c } end
        end end
        return bad
    end
    local function triCount(i)
        local r, c = rc(i)
        local t = 0
        for _, d in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do
            local p, q = r + d[1], c + d[2]
            if p >= 1 and p <= N and q >= 1 and q <= N then
                local j = (p - 1) * N + q
                if not black[j] and val(j) > 0 then t = t + 1 end
            end
        end
        return t
    end
    local function checkDone()
        for i = 1, N * N do if not black[i] and val(i) ~= sol[i] then return end end
        done = true
        solved[level] = solved[level] + 1
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        local tri = 0
        for i = 1, N * N do if val(i) > 0 then tri = tri + 1 end end
        G.set(string.format("%s · %d triangles%s", LEVELS[level], tri, #badCorners() > 0 and " · a white area isn't a rectangle (red)" or ""))
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function triangle(bb, px, py, cell, v, col)
        local a, b = px, py
        local e = cell
        local pts
        if v == 1 then pts = { a, b, a + e, b, a, b + e }
        elseif v == 2 then pts = { a, b, a + e, b, a + e, b + e }
        elseif v == 3 then pts = { a + e, b, a + e, b + e, a, b + e }
        else pts = { a, b, a + e, b + e, a, b + e } end
        K.poly(bb, pts, col)
    end
    local function paint(bb, x, y, w, h)
        if not cur then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xE0, 0xE4, 0xE8))
        K.fill(bb, x + ox, y + oy, cell * N, cell * N, K.WHITE)
        for i = 1, N * N do
            local r, c = rc(i)
            local px, py = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            if black[i] then
                K.fill(bb, px, py, cell, cell, K.rgb(0x20, 0x20, 0x28))
                local n = black[i]
                if n >= 0 then
                    local t = triCount(i)
                    local col = t > n and K.C.red or (t == n and K.rgb(0x80, 0xC0, 0x90) or K.WHITE)
                    K.drawText(bb, tostring(n), math.floor(cell * 0.45), px, py, cell, cell, col, true)
                end
            else
                local v = cur[i]
                if v >= 1 and v <= 4 then
                    local col = (showErr and sol[i] ~= v) and K.C.orange or (done and K.rgb(0x2A, 0x5A, 0x3A) or K.rgb(0x30, 0x38, 0x48))
                    triangle(bb, px, py, cell, v, col)
                elseif v == DOT then
                    K.circle(bb, px + math.floor(cell / 2), py + math.floor(cell / 2), math.floor(cell * 0.08), (showErr and sol[i] ~= 0) and K.C.orange or K.rgb(0x70, 0x70, 0x70))
                end
            end
        end
        for k = 0, N do
            K.fill(bb, x + ox + k * cell - 1, y + oy, 2, cell * N, K.rgb(0xA0, 0xA4, 0xAC))
            K.fill(bb, x + ox, y + oy + k * cell - 1, cell * N, 2, K.rgb(0xA0, 0xA4, 0xAC))
        end
        K.border(bb, x + ox - 2, y + oy - 2, cell * N + 4, cell * N + 4, 4, K.BLACK)
        for _, q in ipairs(badCorners()) do K.circle(bb, x + ox + q[2] * cell, y + oy + q[1] * cell, math.floor(cell * 0.12), K.C.red) end
    end
    local function tap(tx, ty)
        if done or not cur then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local fx, fy = (tx - ox) / cell, (ty - oy) / cell
        local c, r = math.floor(fx) + 1, math.floor(fy) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        fx, fy = fx - (c - 1), fy - (r - 1)
        local i = (r - 1) * N + c
        if black[i] then return end
        -- the middle marks the square white; near a corner puts the triangle's black corner there
        local v
        if math.abs(fx - 0.5) < 0.2 and math.abs(fy - 0.5) < 0.2 then v = DOT
        elseif fy < 0.5 then v = fx < 0.5 and 1 or 2
        else v = fx < 0.5 and 4 or 3 end
        undo[#undo + 1] = { i, cur[i] }
        cur[i] = cur[i] == v and 0 or v
        showErr = false
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local function okSaved(t)
        if type(t) ~= "table" or t.N ~= SIZES[level] or type(t.cur) ~= "table" or type(t.sol) ~= "table" or type(t.black) ~= "table" then return false end
        local n = t.N * t.N
        for i = 1, n do if not okn(t.cur[i], 0, DOT) or not okn(t.sol[i], -1, 4) then return false end end
        for _, q in ipairs(t.black) do if type(q) ~= "table" or not okn(q[1], 1, n) or not okn(q[2], -1, 4) then return false end end
        return true
    end
    local saved = st:readSetting("game")
    if okSaved(saved) then
        N, sol, cur = saved.N, saved.sol, saved.cur
        black = {}
        for _, q in ipairs(saved.black) do black[q[1]] = q[2] end
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Shakashaka", color = K.rgb(0x3A, 0x3A, 0x4A), paint = paint, tap = tap, on_close = on_close, rows = {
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
                if not black[i] and cur[i] ~= 0 and ((cur[i] == DOT and sol[i] ~= 0) or (cur[i] ~= DOT and cur[i] ~= sol[i])) then wrong = wrong + 1 end
            end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " square" .. (wrong == 1 and " is" or "s are") .. " wrong (orange)"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            local pick
            for i = 1, N * N do
                if not black[i] and cur[i] ~= 0 and ((cur[i] == DOT and sol[i] ~= 0) or (cur[i] ~= DOT and cur[i] ~= sol[i])) then pick = i break end
            end
            if not pick then
                local open = {}
                for i = 1, N * N do if not black[i] and cur[i] == 0 and sol[i] > 0 then open[#open + 1] = i end end
                if #open == 0 then for i = 1, N * N do if not black[i] and cur[i] == 0 then open[#open + 1] = i end end end
                if #open > 0 then pick = open[math.random(#open)] end
            end
            if not pick then return end
            undo[#undo + 1] = { pick, cur[pick] }
            cur[pick] = sol[pick] > 0 and sol[pick] or DOT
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
