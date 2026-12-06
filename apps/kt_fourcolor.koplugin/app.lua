-- Four Colours: colour the map with four colours so that no two neighbouring regions match
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("fourcolor")
    local SIZES = { { 14, 20 }, { 16, 32 }, { 20, 48 } } -- grid side, regions
    local LEVELS = { "Small · 20 regions", "Medium · 32 regions", "Large · 48 regions" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local COLS = { K.C.red, K.C.yellow, K.C.green, K.C.blue }
    local SYM = { "●", "▲", "■", "◆" }
    local NAMES = { "red", "yellow", "green", "blue" }
    local N, n, reg, adj, sol, given, col, centre, pen, undo, done, helped, showErr
    local G

    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved%s", LEVELS[level], solved[level], helped and "" or " · no hints ✓")) end
        local left = 0
        for r = 1, n do if not col[r] then left = left + 1 end end
        G.set(string.format("%s · %d to colour · pen: %s %s", LEVELS[level], left, SYM[pen] or "", pen and NAMES[pen] or "eraser"))
    end
    local function clashes()
        local bad = {}
        for r = 1, n do
            if col[r] then for _, s in ipairs(adj[r]) do if col[s] == col[r] then bad[r] = true end end end
        end
        return bad
    end
    local function checkDone()
        for r = 1, n do if not col[r] then return end end
        if next((clashes())) then return end
        done = true
        solved[level] = solved[level] + 1
        st:saveSetting("solved", solved); st:flush()
    end
    local function setup()
        centre = E.centres(reg, N, N, n)
    end
    local function newPuzzle()
        N, n = SIZES[level][1], SIZES[level][2]
        reg, adj, sol, given = E.generate(N, N, n)
        col = {}
        for r in pairs(given) do col[r] = sol[r] end
        pen = pen or 1
        undo, done, helped, showErr = {}, false, false, false
        setup()
        st:saveSetting("level", level); st:flush()
    end

    -- ---------------------------------------------------------------- painting
    local function geo(w, h)
        local L = {}
        L.palH = 104
        local mapH = h - L.palH - 20
        L.cell = math.floor(math.min(w, mapH) / N)
        L.ms = L.cell * N
        L.mx, L.my = math.floor((w - L.ms) / 2), math.floor((mapH - L.ms) / 2)
        L.py = mapH + 14
        L.pw = math.floor((w - 40) / 5)
        return L
    end
    local INK = K.rgb(0x18, 0x18, 0x20)
    local function paint(bb, x, y, w, h)
        if not reg then return end
        local L = geo(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xE8, 0xE4, 0xDA))
        local cell = L.cell
        local mx, my = x + L.mx, y + L.my
        local bad = showErr and clashes() or {}
        for i = 1, N * N do
            local cx, cy = (i - 1) % N, math.floor((i - 1) / N)
            local r = reg[i]
            local c = col[r]
            local fillc = c and COLS[c] or K.WHITE
            if done and not c then fillc = K.WHITE end
            K.fill(bb, mx + cx * cell, my + cy * cell, cell, cell, fillc)
        end
        -- borders between regions (red where two neighbours share a colour, after Check)
        local t = math.max(3, math.floor(cell / 9))
        for i = 1, N * N do
            local cx, cy = (i - 1) % N, math.floor((i - 1) / N)
            local a = reg[i]
            if cx < N - 1 and reg[i + 1] ~= a then
                local b = reg[i + 1]
                local red = col[a] and col[a] == col[b]
                K.fill(bb, mx + (cx + 1) * cell - math.floor(t / 2), my + cy * cell - math.floor(t / 2), red and t + 4 or t, cell + t, red and K.C.red or INK)
            end
            if cy < N - 1 and reg[i + N] ~= a then
                local b = reg[i + N]
                local red = col[a] and col[a] == col[b]
                K.fill(bb, mx + cx * cell - math.floor(t / 2), my + (cy + 1) * cell - math.floor(t / 2), cell + t, red and t + 4 or t, red and K.C.red or INK)
            end
        end
        K.border(bb, mx - 3, my - 3, L.ms + 6, L.ms + 6, 5, INK)
        -- symbols: given regions in black with a ring, yours in dark grey
        local fs = math.max(18, math.floor(cell * 0.62))
        for r = 1, n do
            local c = col[r]
            if c then
                local i = centre[r]
                local cx, cy = (i - 1) % N, math.floor((i - 1) / N)
                local px, py = mx + cx * cell, my + cy * cell
                if given[r] then
                    K.drawText(bb, SYM[c], fs, px, py, cell, cell, INK, true)
                else
                    K.drawText(bb, SYM[c], math.floor(fs * 0.8), px, py, cell, cell, K.rgb(0x50, 0x50, 0x58), false)
                end
            end
        end
        -- the palette: four colours and the eraser
        for k = 1, 5 do
            local px = x + 20 + (k - 1) * L.pw
            local on = (k <= 4 and pen == k) or (k == 5 and not pen)
            local fillc = k <= 4 and COLS[k] or K.WHITE
            K.rbox(bb, px + 6, y + L.py, L.pw - 12, L.palH - 10, fillc, on and INK or K.rgb(0x90, 0x90, 0x90), on and 7 or 2, 16)
            K.drawText(bb, k <= 4 and SYM[k] or "⌫", 44, px + 6, y + L.py, L.pw - 12, L.palH - 10, INK, true)
        end
    end
    local function tap(tx, ty)
        if not reg then return end
        local L = geo(G.bw, G.bh)
        if ty >= L.py then
            local k = math.floor((tx - 20) / L.pw) + 1
            if k >= 1 and k <= 5 then pen = k <= 4 and k or nil; status(); G.redraw() end
            return
        end
        if done then return end
        local cx, cy = math.floor((tx - L.mx) / L.cell), math.floor((ty - L.my) / L.cell)
        if cx < 0 or cy < 0 or cx >= N or cy >= N then return end
        local r = reg[cy * N + cx + 1]
        if given[r] then return status("That region was given") end
        local new = pen
        if col[r] == pen then new = nil end -- the same colour again clears it
        undo[#undo + 1] = { r, col[r] }
        col[r] = new
        showErr = false
        checkDone()
        status(); G.redraw(done)
    end

    G = K.game{ title = "Four Colours", color = K.rgb(0x3A, 0x34, 0x5A), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "fourcolor",
            get = function()
                if not reg or done then return nil end
                local rg, cl, gv = {}, {}, {}
                for i = 1, N * N do rg[i] = reg[i] end
                for r = 1, n do cl[r] = col[r] or 0; gv[r] = given[r] and 1 or 0 end
                return { level = level, reg = rg, sol = sol, col = cl, given = gv, helped = helped }
            end,
            set = function(t)
                if not SIZES[t.level or 0] or type(t.reg) ~= "table" or type(t.sol) ~= "table" then return false end
                level = t.level
                N, n = SIZES[level][1], SIZES[level][2]
                if #t.reg ~= N * N or #t.sol ~= n then return false end
                reg, sol, col, given = t.reg, t.sol, {}, {}
                for r = 1, n do
                    if (t.col or {})[r] and t.col[r] > 0 then col[r] = t.col[r] end
                    if (t.given or {})[r] == 1 then given[r] = true end
                end
                adj = E.adjacency(reg, N, N, n)
                pen, undo, done, helped, showErr = 1, {}, false, t.helped and true or false, false
                setup()
            end },
        rows = { {
            { text = "Undo", callback = function()
                if done or not reg then return end
                local u = table.remove(undo)
                if not u then return end
                col[u[1]] = u[2]; showErr = false
                status(); G.redraw()
            end },
            { text = "Check", callback = function()
                if done or not reg then return end
                local bad, wrong = 0, 0
                for r = 1, n do if col[r] and col[r] ~= sol[r] then wrong = wrong + 1 end end
                for _ in pairs(clashes()) do bad = bad + 1 end
                showErr = true
                helped = helped or wrong > 0
                if bad > 0 then status(bad .. " regions touch a neighbour of the same colour (red borders)")
                elseif wrong > 0 then status(wrong .. " region" .. (wrong == 1 and " is" or "s are") .. " coloured differently from the answer")
                else status("No mistakes so far ✓") end
                G.redraw()
            end },
            { text = "Hint", callback = function()
                if done or not reg then return end
                local pick
                for r = 1, n do if col[r] and col[r] ~= sol[r] then pick = r break end end
                if not pick then
                    -- the region with the fewest colours left
                    local best, bo
                    for r = 1, n do
                        if not col[r] then
                            local used, k = {}, 0
                            for _, s in ipairs(adj[r]) do if col[s] and not used[col[s]] then used[col[s]] = true; k = k + 1 end end
                            if not bo or k > bo then best, bo = r, k end
                        end
                    end
                    pick = best
                end
                if not pick then return end
                helped = true
                undo[#undo + 1] = { pick, col[pick] }
                col[pick] = sol[pick]
                showErr = false
                checkDone()
                status(done and nil or ("Hint: that region is " .. NAMES[sol[pick]] .. " " .. SYM[sol[pick]])); G.redraw(done)
            end },
            { text = "New…", callback = function()
                local names = {}
                for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and string.format("  ✓%d", solved[i]) or "") end
                K.choose("New map", names, function(i) level = i; newPuzzle(); status(); G.redraw(true) end)
            end },
        } } }
    if not reg then newPuzzle() end
    status()
    G.show()
end
