-- Snake Puzzle: shade one snake from head to tail; the numbers count its squares in each row and column
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("snakepuzzle")
    local SIZES = { { 6, 10, 16 }, { 8, 16, 26 }, { 10, 24, 38 } }
    local LEVELS = { "Small 6×6", "Medium 8×8", "Large 10×10" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local P, mark, isSol, undo, done, helped, showErr
    local G
    local INK = K.rgb(0x18, 0x18, 0x20)
    local SNAKE, SNAKE_D = K.rgb(0x30, 0x9A, 0x40), K.rgb(0x1A, 0x60, 0x28)

    local function key(x, y) return (y - 1) * P.N + x end
    local function setup()
        isSol = {}
        for _, p in ipairs(P.sol) do isSol[key(p[1], p[2])] = true end
    end
    local function isEnd(x, y)
        return (x == P.head[1] and y == P.head[2]) and "head" or ((x == P.tail[1] and y == P.tail[2]) and "tail" or nil)
    end
    local function shaded(x, y) return isEnd(x, y) ~= nil or mark[key(x, y)] == 1 end
    local function lineCounts()
        local rs, cs = {}, {}
        for k = 1, P.N do rs[k], cs[k] = 0, 0 end
        for y = 1, P.N do for x = 1, P.N do if shaded(x, y) then rs[y] = rs[y] + 1; cs[x] = cs[x] + 1 end end end
        return rs, cs
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved%s", LEVELS[level], solved[level], helped and "" or " · no hints ✓")) end
        local n = 0
        for y = 1, P.N do for x = 1, P.N do if shaded(x, y) then n = n + 1 end end end
        G.set(string.format("%s · snake %d of %d squares · tap: snake, ✕, clear", LEVELS[level], n, #P.sol))
    end
    local function checkDone()
        for y = 1, P.N do for x = 1, P.N do if shaded(x, y) ~= (isSol[key(x, y)] == true) then return end end end
        done = true
        solved[level] = solved[level] + 1
        st:saveSetting("solved", solved); st:flush()
    end
    local function newPuzzle()
        local z = SIZES[level]
        P = E.generate(z[1], z[2], z[3])
        mark, undo, done, helped, showErr = {}, {}, false, false, false
        setup()
        st:saveSetting("level", level); st:flush()
    end

    -- ---------------------------------------------------------------- painting
    local function geo(w, h)
        local L = {}
        local n = P.N + 1
        L.cell = math.floor(math.min((w - 30) / n, (h - 30) / n))
        L.gx = math.floor((w - L.cell * n) / 2) + L.cell
        L.gy = math.floor((h - L.cell * n) / 2) + L.cell
        return L
    end
    local function paint(bb, x, y, w, h)
        if not P then return end
        local L = geo(w, h)
        local c, N = L.cell, P.N
        local ox, oy = x + L.gx, y + L.gy
        K.fill(bb, x, y, w, h, K.rgb(0xEC, 0xE8, 0xDC))
        K.fill(bb, ox, oy, c * N, c * N, K.WHITE)
        local rs, cs = lineCounts()
        -- clues
        for k = 1, N do
            local function clue(have, want, px, py)
                local col = (have == want) and K.C.green or ((have > want) and K.C.red or INK)
                K.drawText(bb, tostring(want), math.floor(c * 0.46), px, py, c, c, col, true)
            end
            clue(cs[k], P.cols[k], ox + (k - 1) * c, oy - c)
            clue(rs[k], P.rows[k], ox - c, oy + (k - 1) * c)
        end
        for k = 0, N do
            K.fill(bb, ox + k * c - 1, oy, 2, N * c, K.rgb(0xB0, 0xB0, 0xB0))
            K.fill(bb, ox, oy + k * c - 1, N * c, 2, K.rgb(0xB0, 0xB0, 0xB0))
        end
        -- the snake: rounded squares joined to their snake neighbours
        local pad = math.floor(c * 0.14)
        for yy = 1, N do
            for xx = 1, N do
                local px, py = ox + (xx - 1) * c, oy + (yy - 1) * c
                local i = key(xx, yy)
                local wrong = showErr and shaded(xx, yy) and not isSol[i]
                if shaded(xx, yy) then
                    local col = wrong and K.C.red or SNAKE
                    K.rrect(bb, px + pad, py + pad, c - 2 * pad, c - 2 * pad, col, math.floor(c * 0.2))
                    if xx < N and shaded(xx + 1, yy) then K.fill(bb, px + c - pad - 2, py + pad + 4, 2 * pad + 4, c - 2 * pad - 8, col) end
                    if yy < N and shaded(xx, yy + 1) then K.fill(bb, px + pad + 4, py + c - pad - 2, c - 2 * pad - 8, 2 * pad + 4, col) end
                    local e = isEnd(xx, yy)
                    if e == "head" then
                        K.rrect(bb, px + pad, py + pad, c - 2 * pad, c - 2 * pad, SNAKE_D, math.floor(c * 0.3))
                        K.circle(bb, px + c * 0.36, py + c * 0.42, c * 0.09, K.WHITE)
                        K.circle(bb, px + c * 0.64, py + c * 0.42, c * 0.09, K.WHITE)
                        K.circle(bb, px + c * 0.36, py + c * 0.42, c * 0.04, INK)
                        K.circle(bb, px + c * 0.64, py + c * 0.42, c * 0.04, INK)
                    elseif e == "tail" then
                        K.rrect(bb, px + pad, py + pad, c - 2 * pad, c - 2 * pad, SNAKE_D, math.floor(c * 0.3))
                        K.circle(bb, px + c / 2, py + c / 2, c * 0.12, K.C.yellow)
                    end
                elseif mark[i] == 2 then
                    K.drawText(bb, "✕", math.floor(c * 0.4), px, py, c, c, K.rgb(0x90, 0x90, 0x90), false)
                end
            end
        end
        K.border(bb, ox - 3, oy - 3, N * c + 6, N * c + 6, 4, INK)
    end
    local function setMark(i, v)
        undo[#undo + 1] = { i, mark[i] }
        mark[i] = v
        showErr = false
        checkDone()
        status(); G.redraw(done)
    end
    local function tap(tx, ty)
        if not P or done then return end
        local L = geo(G.bw, G.bh)
        local cx, cy = math.floor((tx - L.gx) / L.cell) + 1, math.floor((ty - L.gy) / L.cell) + 1
        if cx < 1 or cy < 1 or cx > P.N or cy > P.N then return end
        if isEnd(cx, cy) then return status("The head and the tail are given") end
        local i = key(cx, cy)
        local v = mark[i]
        setMark(i, (v == nil) and 1 or ((v == 1) and 2 or nil))
    end

    G = K.game{ title = "Snake Puzzle", color = K.rgb(0x1A, 0x60, 0x28), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "snakepuzzle",
            get = function()
                if not P or done then return nil end
                local m = {}
                for i = 1, P.N * P.N do m[i] = mark[i] or 0 end
                return { level = level, P = P, mark = m, helped = helped }
            end,
            set = function(t)
                local p = t.P
                if not SIZES[t.level or 0] or type(p) ~= "table" or type(p.sol) ~= "table" or type(p.rows) ~= "table" then return false end
                level, P = t.level, p
                setup()
                mark = {}
                for i = 1, P.N * P.N do local v = (t.mark or {})[i]; if v and v > 0 then mark[i] = v end end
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
                for y = 1, P.N do for x = 1, P.N do
                    local i = key(x, y)
                    if (mark[i] == 1 and not isSol[i]) or (mark[i] == 2 and isSol[i]) then wrong = wrong + 1 end
                end end
                showErr = true
                helped = helped or wrong > 0
                status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " square" .. (wrong == 1 and " is" or "s are") .. " wrong (snake in red, or a ✕ on the snake)"))
                G.redraw()
            end },
            { text = "Hint", callback = function()
                if done or not P then return end
                -- fix a wrong mark first, else shade the next snake square from the head
                for y = 1, P.N do for x = 1, P.N do
                    local i = key(x, y)
                    if (mark[i] == 1 and not isSol[i]) or (mark[i] == 2 and isSol[i]) then
                        helped = true
                        setMark(i, isSol[i] and 1 or 2)
                        return status("Hint: fixed a wrong square")
                    end
                end end
                for _, p in ipairs(P.sol) do
                    local i = key(p[1], p[2])
                    if not isEnd(p[1], p[2]) and mark[i] ~= 1 then
                        helped = true
                        setMark(i, 1)
                        if not done then status("Hint: that square is part of the snake") end
                        return
                    end
                end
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
