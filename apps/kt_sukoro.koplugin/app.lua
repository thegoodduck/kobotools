-- Sukoro: choose the numbered squares; each number counts its numbered side neighbours, equal numbers never touch
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("sukoro")
    local SIZES = { { 5, 12 }, { 6, 17 }, { 7, 24 } }
    local LEVELS = { "Small 5×5", "Medium 6×6", "Large 7×7" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local P, mark, undo, done, helped, showErr
    local G
    local INK = K.rgb(0x18, 0x18, 0x20)
    local NUMC = { K.C.blue, K.C.green, K.C.purple, K.C.orange }

    local function filledSet()
        local f = {}
        for i = 1, P.N * P.N do f[i] = P.givens[i] ~= nil or mark[i] == 1 end
        return f
    end
    local function status(m)
        if m then return G.set(m) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved%s", LEVELS[level], solved[level], helped and "" or " · no hints ✓")) end
        G.set(LEVELS[level] .. " · tap: number square, ✕ empty, clear")
    end
    local function checkDone()
        local f = filledSet()
        for i = 1, P.N * P.N do if f[i] ~= (P.sol[i] > 0) then return end end
        done = true
        solved[level] = solved[level] + 1
        st:saveSetting("solved", solved); st:flush()
    end
    local function newPuzzle()
        local z = SIZES[level]
        P = E.generate(z[1], z[2])
        mark, undo, done, helped, showErr = {}, {}, false, false, false
        st:saveSetting("level", level); st:flush()
    end

    -- ---------------------------------------------------------------- painting
    local function geo(w, h)
        local L = {}
        L.cell = math.floor(math.min(w - 40, h - 40) / P.N)
        L.gx = math.floor((w - L.cell * P.N) / 2)
        L.gy = math.floor((h - L.cell * P.N) / 2)
        return L
    end
    local function paint(bb, x, y, w, h)
        if not P then return end
        local L = geo(w, h)
        local c, N = L.cell, P.N
        local ox, oy = x + L.gx, y + L.gy
        K.fill(bb, x, y, w, h, K.rgb(0xEC, 0xE8, 0xDE))
        local f = filledSet()
        local v = E.numbers(N, f)
        -- conflicts: equal numbers side by side, or a given whose count is off once its neighbours are all decided
        local clash = {}
        -- a square's count is final once every neighbour is decided (numbered or crossed out)
        local function final(i)
            for _, j in ipairs(E.nbrs(N, i)) do if not f[j] and mark[j] ~= 2 then return false end end
            return true
        end
        for i = 1, N * N do
            if f[i] then
                for _, j in ipairs(E.nbrs(N, i)) do if f[j] and v[j] == v[i] and final(i) and final(j) then clash[i] = true end end
                if P.givens[i] and v[i] > P.givens[i] then clash[i] = true end
            end
        end
        for i = 1, N * N do
            local cx, cy = (i - 1) % N, math.floor((i - 1) / N)
            local px, py = ox + cx * c, oy + cy * c
            local wrong = showErr and ((mark[i] == 1 and P.sol[i] == 0) or (mark[i] == 2 and P.sol[i] > 0))
            local bg = K.WHITE
            if f[i] then bg = P.givens[i] and K.rgb(0xE4, 0xE0, 0xD4) or K.C.lblue end
            if wrong then bg = K.C.lred end
            K.fill(bb, px, py, c, c, bg)
            if P.givens[i] then
                local g = P.givens[i]
                local ok = v[i] == g
                K.drawText(bb, tostring(g), math.floor(c * 0.56), px, py, c, c, clash[i] and K.C.red or (ok and INK or K.rgb(0x50, 0x50, 0x50)), true)
                if ok then K.fill(bb, px + c * 0.3, py + c - 14, c * 0.4, 5, K.C.green) end
            elseif mark[i] == 1 then
                local n = v[i]
                K.circle(bb, px + c / 2, py + c / 2, c * 0.34, K.WHITE)
                K.circle(bb, px + c / 2, py + c / 2, c * 0.34, clash[i] and K.C.red or (NUMC[n] or K.rgb(0x90, 0x90, 0x90)), 5)
                K.drawText(bb, n > 0 and tostring(n) or "·", math.floor(c * 0.42), px, py, c, c, clash[i] and K.C.red or (NUMC[n] or INK), true)
            elseif mark[i] == 2 then
                K.drawText(bb, "✕", math.floor(c * 0.36), px, py, c, c, K.rgb(0xA0, 0xA0, 0xA0), false)
            end
        end
        for k = 0, N do
            K.fill(bb, ox + k * c - 1, oy, 2, N * c, K.rgb(0x90, 0x90, 0x90))
            K.fill(bb, ox, oy + k * c - 1, N * c, 2, K.rgb(0x90, 0x90, 0x90))
        end
        K.border(bb, ox - 3, oy - 3, N * c + 6, N * c + 6, 4, INK)
    end
    local function setMark(i, val)
        undo[#undo + 1] = { i, mark[i] }
        mark[i] = val
        showErr = false
        checkDone()
        status(); G.redraw(done)
    end
    local function tap(tx, ty)
        if not P or done then return end
        local L = geo(G.bw, G.bh)
        local cx, cy = math.floor((tx - L.gx) / L.cell), math.floor((ty - L.gy) / L.cell)
        if cx < 0 or cy < 0 or cx >= P.N or cy >= P.N then return end
        local i = cy * P.N + cx + 1
        if P.givens[i] then return status("That number is given") end
        local m = mark[i]
        setMark(i, (m == nil) and 1 or ((m == 1) and 2 or nil))
    end

    G = K.game{ title = "Sukoro", color = K.rgb(0x2A, 0x4A, 0x7A), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "sukoro",
            get = function()
                if not P or done then return nil end
                local m, gv = {}, {}
                for i = 1, P.N * P.N do m[i] = mark[i] or 0; gv[i] = P.givens[i] or 0 end
                return { level = level, N = P.N, sol = P.sol, givens = gv, mark = m, helped = helped }
            end,
            set = function(t)
                if not SIZES[t.level or 0] or type(t.sol) ~= "table" or type(t.givens) ~= "table" or #t.sol ~= (t.N or 0) ^ 2 then return false end
                level = t.level
                P = { N = t.N, sol = t.sol, givens = {} }
                for i = 1, t.N * t.N do if (t.givens[i] or 0) > 0 then P.givens[i] = t.givens[i] end end
                mark = {}
                for i = 1, t.N * t.N do local v = (t.mark or {})[i]; if v and v > 0 then mark[i] = v end end
                undo, done, helped, showErr = {}, false, t.helped and true or false, false
            end },
        rows = { {
            { text = "Undo", callback = function()
                if done or not P then return end
                local u = table.remove(undo)
                if not u then return end
                mark[u[1]] = u[2]; showErr = false
                status(); G.redraw()
            end },
            { text = "Check", callback = function()
                if done or not P then return end
                local wrong = 0
                for i = 1, P.N * P.N do
                    if (mark[i] == 1 and P.sol[i] == 0) or (mark[i] == 2 and P.sol[i] > 0) then wrong = wrong + 1 end
                end
                showErr = true
                helped = helped or wrong > 0
                status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " square" .. (wrong == 1 and " is" or "s are") .. " wrong (red)"))
                G.redraw()
            end },
            { text = "Hint", callback = function()
                if done or not P then return end
                local pick
                for i = 1, P.N * P.N do
                    if not P.givens[i] and ((mark[i] == 1 and P.sol[i] == 0) or (mark[i] == 2 and P.sol[i] > 0)) then pick = i break end
                end
                if not pick then
                    -- a numbered square next to a given or a placed number, else any
                    for i = 1, P.N * P.N do
                        if not P.givens[i] and P.sol[i] > 0 and mark[i] ~= 1 then
                            for _, j in ipairs(E.nbrs(P.N, i)) do if P.givens[j] or mark[j] == 1 then pick = i break end end
                            if pick then break end
                        end
                    end
                end
                if not pick then
                    for i = 1, P.N * P.N do if not P.givens[i] and P.sol[i] == 0 and mark[i] ~= 2 then pick = i break end end
                end
                if not pick then return end
                helped = true
                setMark(pick, P.sol[pick] > 0 and 1 or 2)
                if not done then status(P.sol[pick] > 0 and ("Hint: that square holds a " .. P.sol[pick]) or "Hint: that square stays empty") end
            end },
            { text = "New…", callback = function()
                local names = {}
                for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and string.format("  ✓%d", solved[i]) or "") end
                K.choose("New puzzle", names, function(i) level = i; newPuzzle(); status(); G.redraw(true) end)
            end },
        } } }
    if not P then newPuzzle() end
    status()
    G.show()
end
