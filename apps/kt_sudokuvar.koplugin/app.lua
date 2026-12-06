-- Sudoku Variants: Diagonal (X), Thermo and Sandwich sudoku, generated with unique answers
return function(on_close)
    local K = require("ktkit")
    local bit = require("bit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("sudokuvar")
    local KINDS = { "x", "thermo", "sandwich" }
    local KNAMES = { x = "Diagonal", thermo = "Thermo", sandwich = "Sandwich" }
    local LEVELS = { "Easy", "Medium", "Hard" }
    local kind = st:readSetting("kind") or "x"
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or {}
    local P, giv, sol, cur, marks, sel, pencil, undo, done, wrong, helped
    local G

    local function key() return kind .. level end
    local function left()
        local n = 0
        for i = 1, 81 do if cur[i] == 0 then n = n + 1 end end
        return n
    end
    local function status(msg)
        if msg then return G.set(msg) end
        local name = KNAMES[kind] .. " · " .. LEVELS[level]
        if done then return G.set(string.format("Solved! ★ %s · %d solved%s", name, solved[key()] or 0, helped and "" or " · no help ✓")) end
        G.set(string.format("%s · %d to fill%s", name, left(), pencil and " · ✎ pencil marks" or ""))
    end
    local function checkDone()
        for i = 1, 81 do if cur[i] ~= sol[i] then return end end
        done = true
        solved[key()] = (solved[key()] or 0) + 1
        st:saveSetting("solved", solved); st:flush()
    end
    local function newPuzzle()
        local g
        P, g, sol = E.generate(kind, level)
        giv, cur, marks = {}, {}, {}
        for i = 1, 81 do giv[i] = g[i] > 0; cur[i] = g[i]; marks[i] = 0 end
        sel, undo, done, wrong, helped = nil, {}, false, {}, false
        st:saveSetting("kind", kind); st:saveSetting("level", level); st:flush()
    end

    -- ---------------------------------------------------------------- layout & painting
    local function geo(w, h)
        local L = {}
        L.padH = 96
        L.m = kind == "sandwich" and 56 or 0
        L.cell = math.floor(math.min((w - L.m - 8) / 9, (h - L.padH - L.m - 24) / 9))
        L.gs = L.cell * 9
        L.gx = math.floor((w - L.gs - L.m) / 2) + L.m
        L.gy = L.m + 4
        L.py = L.gy + L.gs + 14
        L.kw = math.floor(w / 10)
        return L
    end
    local INK = K.rgb(0x18, 0x1C, 0x28)
    local THERMO = K.rgb(0xC4, 0xC6, 0xCE)
    local DIAG = K.rgb(0xDC, 0xE8, 0xF8)
    local function paint(bb, x, y, w, h)
        if not P then return end
        local L = geo(w, h)
        local cell = L.cell
        K.fill(bb, x, y, w, h, K.rgb(0xEE, 0xEC, 0xE6))
        local gx, gy = x + L.gx, y + L.gy
        local selD = sel and cur[sel] > 0 and cur[sel] or nil
        for i = 1, 81 do
            local r, c = math.floor((i - 1) / 9), (i - 1) % 9
            local bg = K.WHITE
            if kind == "x" and (r == c or r + c == 8) then bg = DIAG end
            if done then bg = K.C.lgreen
            elseif sel == i then bg = K.C.yellow
            elseif selD and cur[i] == selD then bg = K.C.lyellow end
            K.fill(bb, gx + c * cell, gy + r * cell, cell, cell, bg)
        end
        if kind == "x" then
            -- the two diagonals as faint lines too (for black and white)
            K.line(bb, gx + 4, gy + 4, gx + L.gs - 4, gy + L.gs - 4, 2, K.rgb(0x90, 0xA8, 0xD0))
            K.line(bb, gx + L.gs - 4, gy + 4, gx + 4, gy + L.gs - 4, 2, K.rgb(0x90, 0xA8, 0xD0))
        end
        if kind == "thermo" then
            for _, th in ipairs(P.thermos) do
                local function ctr(i) local r, c = math.floor((i - 1) / 9), (i - 1) % 9 return gx + c * cell + cell / 2, gy + r * cell + cell / 2 end
                for k = 1, #th - 1 do
                    local x1, y1 = ctr(th[k]); local x2, y2 = ctr(th[k + 1])
                    K.line(bb, math.floor(x1), math.floor(y1), math.floor(x2), math.floor(y2), math.floor(cell * 0.26), THERMO)
                end
                local bx, by = ctr(th[1])
                K.circle(bb, math.floor(bx), math.floor(by), math.floor(cell * 0.36), THERMO)
            end
        end
        -- grid lines
        for k = 0, 9 do
            local t = (k % 3 == 0) and 5 or 1
            local col = (k % 3 == 0) and INK or K.rgb(0x90, 0x90, 0x98)
            K.fill(bb, gx + k * cell - math.floor(t / 2), gy, t, L.gs, col)
            K.fill(bb, gx, gy + k * cell - math.floor(t / 2), L.gs, t, col)
        end
        if kind == "sandwich" then
            for k = 1, 9 do
                K.drawText(bb, tostring(P.colSum[k]), 30, gx + (k - 1) * cell, y + 2, cell, L.m, INK, true)
                K.drawText(bb, tostring(P.rowSum[k]), 30, gx - L.m - 4, gy + (k - 1) * cell, L.m, cell, INK, true)
            end
        end
        local fs = math.floor(cell * 0.56)
        local ms = math.max(14, math.floor(cell * 0.24))
        for i = 1, 81 do
            local r, c = math.floor((i - 1) / 9), (i - 1) % 9
            local px, py = gx + c * cell, gy + r * cell
            if cur[i] > 0 then
                local col = giv[i] and INK or (wrong[i] and K.C.red or K.C.blue)
                K.drawText(bb, tostring(cur[i]), fs, px, py, cell, cell, col, giv[i])
            elseif marks[i] ~= 0 then
                for d = 1, 9 do
                    if bit.band(marks[i], bit.lshift(1, d)) ~= 0 then
                        local mr, mc = math.floor((d - 1) / 3), (d - 1) % 3
                        K.drawText(bb, tostring(d), ms, px + mc * cell / 3, py + mr * cell / 3, cell / 3, cell / 3, K.rgb(0x50, 0x50, 0x60))
                    end
                end
            end
        end
        -- the number pad
        for k = 1, 10 do
            local kx = x + (k - 1) * L.kw
            local label = k <= 9 and tostring(k) or "⌫"
            local full = 0
            if k <= 9 then for i = 1, 81 do if cur[i] == k then full = full + 1 end end end
            K.rbox(bb, kx + 4, y + L.py, L.kw - 8, L.padH - 8, pencil and K.C.lyellow or K.WHITE, INK, 2, 12)
            K.drawText(bb, label, 40, kx + 4, y + L.py, L.kw - 8, L.padH - 8, full >= 9 and K.rgb(0xB0, 0xB0, 0xB0) or INK, true)
        end
    end
    local function enter(d)
        if done or not sel or giv[sel] then return end
        if pencil and d > 0 then
            if cur[sel] > 0 then return end
            undo[#undo + 1] = { sel, cur[sel], marks[sel] }
            marks[sel] = bit.bxor(marks[sel], bit.lshift(1, d))
        else
            undo[#undo + 1] = { sel, cur[sel], marks[sel] }
            if d == 0 then cur[sel], marks[sel] = 0, 0
            else
                cur[sel] = cur[sel] == d and 0 or d
                -- the digit leaves the pencil marks of its row, column and box
                if cur[sel] > 0 then
                    local r, c = math.floor((sel - 1) / 9), (sel - 1) % 9
                    local b = bit.bnot(bit.lshift(1, d))
                    for i = 1, 81 do
                        local r2, c2 = math.floor((i - 1) / 9), (i - 1) % 9
                        if r2 == r or c2 == c or (math.floor(r2 / 3) == math.floor(r / 3) and math.floor(c2 / 3) == math.floor(c / 3)) then marks[i] = bit.band(marks[i], b) end
                    end
                end
            end
            wrong[sel] = nil
            checkDone()
        end
        status(); G.redraw(done)
    end
    local function tap(tx, ty)
        if not P then return end
        local L = geo(G.bw, G.bh)
        if ty >= L.py then
            local k = math.floor(tx / L.kw) + 1
            if k >= 1 and k <= 10 then enter(k <= 9 and k or 0) end
            return
        end
        local c, r = math.floor((tx - L.gx) / L.cell), math.floor((ty - L.gy) / L.cell)
        if r < 0 or c < 0 or r > 8 or c > 8 or done then return end
        sel = r * 9 + c + 1
        G.redraw()
    end

    -- ---------------------------------------------------------------- saving
    local function str(t, f) local o = {} for i = 1, 81 do o[i] = f(t[i]) end return table.concat(o, ",") end
    local function unstr(s) local o = {} for v in (s or ""):gmatch("[^,]+") do o[#o + 1] = tonumber(v) or 0 end return o end
    G = K.game{ title = "Sudoku Variants", color = K.rgb(0x34, 0x40, 0x66), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "sudokuvar",
            get = function()
                if not P or done then return nil end
                local th = {}
                for k, t in ipairs(P.thermos or {}) do th[k] = table.concat(t, ",") end
                return { kind = kind, level = level, thermos = th, rowSum = P.rowSum, colSum = P.colSum,
                    giv = str(giv, function(v) return v and 1 or 0 end), sol = str(sol, tostring), cur = str(cur, tostring),
                    marks = str(marks, tostring), helped = helped }
            end,
            set = function(t)
                if not KNAMES[t.kind or ""] or type(t.sol) ~= "string" then return false end
                kind, level = t.kind, t.level or 1
                P = { kind = kind, rowSum = t.rowSum, colSum = t.colSum }
                if kind == "thermo" then
                    P.thermos = {}
                    for k, s in ipairs(t.thermos or {}) do P.thermos[k] = unstr(s) end
                end
                if kind == "sandwich" and (type(P.rowSum) ~= "table" or type(P.colSum) ~= "table") then return false end
                sol, cur, marks = unstr(t.sol), unstr(t.cur), unstr(t.marks)
                local g = unstr(t.giv)
                if #sol ~= 81 or #cur ~= 81 or #g ~= 81 then return false end
                if #marks ~= 81 then marks = {} for i = 1, 81 do marks[i] = 0 end end
                giv = {}
                for i = 1, 81 do giv[i] = g[i] == 1 end
                sel, undo, done, wrong, helped = nil, {}, false, {}, t.helped and true or false
            end },
        rows = { {
            { text = "Undo", callback = function()
                if done or not P then return end
                local u = table.remove(undo)
                if not u then return end
                cur[u[1]], marks[u[1]] = u[2], u[3]
                sel = u[1]
                status(); G.redraw()
            end },
            { text = "✎ Pencil", callback = function() pencil = not pencil; status(); G.redraw() end },
            { text = "Check", callback = function()
                if done or not P then return end
                local n = 0
                for i = 1, 81 do if cur[i] > 0 and cur[i] ~= sol[i] then wrong[i] = true; n = n + 1 end end
                if n > 0 then helped = true end
                status(n == 0 and "No mistakes so far ✓" or (n .. " wrong digit" .. (n == 1 and "" or "s") .. " (red)"))
                G.redraw()
            end },
            { text = "Hint", callback = function()
                if done or not P then return end
                local pick
                for i = 1, 81 do if cur[i] > 0 and cur[i] ~= sol[i] then pick = i break end end
                if not pick and sel and cur[sel] == 0 then pick = sel end
                if not pick then
                    local open = {}
                    for i = 1, 81 do if cur[i] == 0 then open[#open + 1] = i end end
                    if #open == 0 then return end
                    pick = open[math.random(#open)]
                end
                helped = true
                undo[#undo + 1] = { pick, cur[pick], marks[pick] }
                cur[pick] = sol[pick]; wrong[pick] = nil; sel = pick
                checkDone(); status(); G.redraw(done)
            end },
            { text = "New…", callback = function()
                local names = {}
                for i, k in ipairs(KINDS) do names[i] = KNAMES[k] .. ({ x = "  — 1 to 9 on both diagonals too", thermo = "  — rising along thermometers", sandwich = "  — sums between 1 and 9" })[k] end
                K.choose("Variant", names, function(i)
                    local ln = {}
                    for l, nm in ipairs(LEVELS) do ln[l] = nm .. ((solved[KINDS[i] .. l] or 0) > 0 and ("  ✓" .. solved[KINDS[i] .. l]) or "") end
                    K.choose(KNAMES[KINDS[i]] .. " sudoku", ln, function(l)
                        kind, level = KINDS[i], l
                        newPuzzle(); status(); G.redraw(true)
                    end)
                end)
            end },
        } } }
    if not P then newPuzzle() end
    status()
    G.show()
end
