-- Palisade: draw walls to split the grid into regions of equal size; numbers count the walls around a square
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("palisade")
    local CFG = { { 5, 5 }, { 6, 4 }, { 8, 4 } }
    local LEVELS = { "Easy 5×5 · regions of 5", "Medium 6×6 · regions of 4", "Hard 8×8 · regions of 4" }
    local level = st:readSetting("level") or 1
    if not CFG[level] then level = 1 end
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    -- damaged counts read as 0; readable ones are kept
    if type(solved) ~= "table" then solved = {} end
    for i = 1, #LEVELS do if type(solved[i]) ~= "number" or solved[i] < 0 then solved[i] = 0 end end
    -- edges: h[(r-1)*N+c] between (r,c) and (r+1,c); v[(r-1)*N+c] between (r,c) and (r,c+1). 0 blank, 1 wall, 2 no wall
    local N, RK, clue, sol, h, v, undo, done, showErr
    local G
    local INK = K.rgb(0x5A, 0x3E, 0x2A)

    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game")
        else
            local cl = {}
            for i, k in pairs(clue) do cl[#cl + 1] = { i, k } end
            st:saveSetting("game", { N = N, RK = RK, clues = cl, sol = sol, h = h, v = v })
        end
        st:flush()
    end
    local function newPuzzle(after)
        N, RK = CFG[level][1], CFG[level][2]
        K.work("Making a " .. N .. "×" .. N .. " puzzle…", function() return E.generate(N, RK) end, function(c, s)
            if not c then return K.info("Couldn't make a puzzle, try again.") end
            clue, sol = c, s
            h, v, undo, done, showErr = {}, {}, {}, false, false
            for i = 1, N * N do h[i] = 0; v[i] = 0 end
            save()
            if after then after() end
        end)
    end
    local function solWall(kind, i)
        if kind == "h" then return sol[i] ~= sol[i + N] end
        return sol[i] ~= sol[i + 1]
    end
    -- regions: squares joined where there is no wall
    local function regions()
        local id, sizes, closed = {}, {}, {}
        local n = 0
        for i = 1, N * N do
            if not id[i] then
                n = n + 1
                local stack, cnt = { i }, 0
                id[i] = n
                while #stack > 0 do
                    local a = table.remove(stack); cnt = cnt + 1
                    local r, c = math.floor((a - 1) / N), (a - 1) % N
                    local links = {
                        r > 0 and { a - N, h[a - N] } or false, r < N - 1 and { a + N, h[a] } or false,
                        c > 0 and { a - 1, v[a - 1] } or false, c < N - 1 and { a + 1, v[a] } or false }
                    for k = 1, 4 do
                        local l = links[k]
                        if l then
                            if l[2] ~= 1 then
                                if not id[l[1]] then id[l[1]] = n; stack[#stack + 1] = l[1] end
                            end
                        end
                    end
                end
                -- walled in on every side (it can't grow): right if it has exactly RK squares
                sizes[n], closed[n] = cnt, cnt <= RK
            end
        end
        return id, sizes, closed
    end
    local function wallState(i)
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        local walls, open = 0, 0
        local sides = { r > 0 and h[i - N] or 1, r < N - 1 and h[i] or 1, c > 0 and v[i - 1] or 1, c < N - 1 and v[i] or 1 }
        for k = 1, 4 do if sides[k] == 1 then walls = walls + 1 elseif sides[k] == 0 then open = open + 1 end end
        return walls, open
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved", LEVELS[level], solved[level])) end
        local _, sizes, closed = regions()
        local good, bad = 0, 0
        for k = 1, #sizes do if closed[k] then if sizes[k] == RK then good = good + 1 else bad = bad + 1 end end end
        local s = string.format("%s · %d of %d regions closed", LEVELS[level], good, N * N / RK)
        if bad > 0 then s = s .. " · " .. bad .. " wrong size" end
        G.set(s)
    end
    local function checkDone()
        for i = 1, N * N do
            if math.floor((i - 1) / N) < N - 1 and ((h[i] == 1) ~= solWall("h", i)) then return end
            if (i - 1) % N < N - 1 and ((v[i] == 1) ~= solWall("v", i)) then return end
        end
        done = true
        solved[level] = solved[level] + 1
    end
    local function geom(w, hh)
        local cell = math.floor(math.min(w - 40, hh - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((hh - cell * N) / 2)
    end
    local TINT = { K.rgb(0xF4, 0xE2, 0xC8), K.rgb(0xDC, 0xEC, 0xD4), K.rgb(0xD8, 0xE4, 0xF2), K.rgb(0xEC, 0xDC, 0xEE), K.rgb(0xF2, 0xEE, 0xC8), K.rgb(0xD4, 0xEE, 0xEC) }
    local function paint(bb, x, y, w, hh)
        if not clue then return end
        local cell, ox, oy = geom(w, hh)
        K.fill(bb, x, y, w, hh, K.rgb(0xE2, 0xDE, 0xD6))
        local id, sizes, closed = regions()
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            local k = id[i]
            local col = K.rgb(0xFA, 0xF8, 0xF2)
            if closed[k] then col = sizes[k] == RK and TINT[(k - 1) % #TINT + 1] or K.rgb(0xF6, 0xC8, 0xC0) end
            K.fill(bb, cx, cy, cell, cell, col)
            local kq = clue[i]
            if kq then
                local walls, open = wallState(i)
                local tc = K.BLACK
                if done then tc = K.rgb(0x2A, 0x8A, 0x3A)
                elseif walls > kq or walls + open < kq then tc = K.C.red elseif open == 0 then tc = K.rgb(0x2A, 0x8A, 0x3A) end
                K.drawText(bb, tostring(kq), math.floor(cell * 0.45), cx, cy, cell, cell, tc, true)
            end
        end end
        -- grid dots and edges
        local thick = math.max(6, math.floor(cell / 12))
        for r = 1, N do for c = 1, N do
            local i = (r - 1) * N + c
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            if r < N then
                local e = h[i]
                local ex, ey = cx, cy + cell
                if e == 1 then
                    local wrong = showErr and not solWall("h", i)
                    K.fill(bb, ex - math.floor(thick / 2), ey - math.floor(thick / 2), cell + thick, thick, wrong and K.C.red or INK)
                else
                    K.fill(bb, ex, ey - 1, cell, 2, K.rgb(0xC8, 0xC4, 0xBC))
                    if e == 2 then
                        local mx = ex + math.floor(cell / 2)
                        K.line(bb, mx - 8, ey - 8, mx + 8, ey + 8, 3, K.rgb(0x70, 0x74, 0x80)); K.line(bb, mx - 8, ey + 8, mx + 8, ey - 8, 3, K.rgb(0x70, 0x74, 0x80))
                    end
                end
            end
            if c < N then
                local e = v[i]
                local ex, ey = cx + cell, cy
                if e == 1 then
                    local wrong = showErr and not solWall("v", i)
                    K.fill(bb, ex - math.floor(thick / 2), ey - math.floor(thick / 2), thick, cell + thick, wrong and K.C.red or INK)
                else
                    K.fill(bb, ex - 1, ey, 2, cell, K.rgb(0xC8, 0xC4, 0xBC))
                    if e == 2 then
                        local my = ey + math.floor(cell / 2)
                        K.line(bb, ex - 8, my - 8, ex + 8, my + 8, 3, K.rgb(0x70, 0x74, 0x80)); K.line(bb, ex - 8, my + 8, ex + 8, my - 8, 3, K.rgb(0x70, 0x74, 0x80))
                    end
                end
            end
        end end
        K.border(bb, x + ox - math.floor(thick / 2), y + oy - math.floor(thick / 2), cell * N + thick, cell * N + thick, thick, INK)
    end
    local function tap(tx, ty)
        if done or not clue then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local fx, fy = (tx - ox) / cell, (ty - oy) / cell
        if fx < 0 or fy < 0 or fx >= N or fy >= N then return end
        local c, r = math.floor(fx) + 1, math.floor(fy) + 1
        local u, w = fx - (c - 1), fy - (r - 1)
        local dH, dV = math.min(w, 1 - w), math.min(u, 1 - u)
        local kind, i
        if dH <= dV then
            local rr = w < 0.5 and r - 1 or r
            if rr < 1 or rr > N - 1 then return status("The outside edge is always a wall") end
            kind, i = "h", (rr - 1) * N + c
        else
            local cc = u < 0.5 and c - 1 or c
            if cc < 1 or cc > N - 1 then return status("The outside edge is always a wall") end
            kind, i = "v", (r - 1) * N + cc
        end
        local t = kind == "h" and h or v
        undo[#undo + 1] = { kind, i, t[i] }
        -- blank → wall → ✕ (no wall) → blank
        t[i] = (t[i] + 1) % 3
        showErr = false
        checkDone()
        save(); status(); G.redraw(done)
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local saved = st:readSetting("game")
    -- a damaged saved puzzle is replaced by a new one instead of stopping the app from opening
    local function okSaved(t)
        local function okn(x, lo, hi) return type(x) == "number" and x % 1 == 0 and x >= lo and x <= hi end
        if type(t) ~= "table" or t.N ~= CFG[level][1] or t.RK ~= CFG[level][2] or type(t.clues) ~= "table" then return false end
        if type(t.sol) ~= "table" or type(t.h) ~= "table" or type(t.v) ~= "table" then return false end
        for i = 1, t.N * t.N do
            if type(t.sol[i]) ~= "number" or not okn(t.h[i], 0, 2) or not okn(t.v[i], 0, 2) then return false end
        end
        for _, p in ipairs(t.clues) do if type(p) ~= "table" or not okn(p[1], 1, t.N * t.N) or not okn(p[2], 0, 4) then return false end end
        return true
    end
    if okSaved(saved) then
        N, RK, sol, h, v = saved.N, saved.RK, saved.sol, saved.h, saved.v
        clue = {}
        for _, p in ipairs(saved.clues) do clue[p[1]] = p[2] end
        undo, done, showErr = {}, false, false
    end
    G = K.game{ title = "Palisade", color = INK, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            local t = u[1] == "h" and h or v
            t[u[2]] = u[3]; showErr = false
            save(); status(); G.redraw()
          end },
          { text = "Check", callback = function()
            if done then return end
            local wrong = 0
            for i = 1, N * N do
                if math.floor((i - 1) / N) < N - 1 and ((h[i] == 1 and not solWall("h", i)) or (h[i] == 2 and solWall("h", i))) then wrong = wrong + 1 end
                if (i - 1) % N < N - 1 and ((v[i] == 1 and not solWall("v", i)) or (v[i] == 2 and solWall("v", i))) then wrong = wrong + 1 end
            end
            showErr = true
            status(wrong == 0 and "No mistakes so far ✓" or (wrong .. " edge" .. (wrong == 1 and " is" or "s are") .. " wrong"))
            G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            -- a wrong mark first, else a missing wall
            local pick
            for i = 1, N * N do
                if math.floor((i - 1) / N) < N - 1 and ((h[i] == 1) ~= solWall("h", i)) and h[i] ~= 0 then pick = { "h", i } break end
                if (i - 1) % N < N - 1 and ((v[i] == 1) ~= solWall("v", i)) and v[i] ~= 0 then pick = { "v", i } break end
            end
            if not pick then
                local miss = {}
                for i = 1, N * N do
                    if math.floor((i - 1) / N) < N - 1 and h[i] == 0 and solWall("h", i) then miss[#miss + 1] = { "h", i } end
                    if (i - 1) % N < N - 1 and v[i] == 0 and solWall("v", i) then miss[#miss + 1] = { "v", i } end
                end
                if #miss > 0 then pick = miss[math.random(#miss)] end
            end
            if not pick then return end
            local t = pick[1] == "h" and h or v
            undo[#undo + 1] = { pick[1], pick[2], t[pick[2]] }
            t[pick[2]] = solWall(pick[1], pick[2]) and 1 or 0
            showErr = false
            checkDone(); save(); status(); G.redraw(done)
          end } },
        { { text = "New", callback = fresh },
          { text = "Size…", callback = function()
            local names = {}
            for i, l in ipairs(LEVELS) do names[i] = l .. ((solved[i] or 0) > 0 and ("  ✓" .. solved[i]) or "") end
            K.choose("Size", names, function(i) level = i; fresh() end)
          end },
          { text = "Clear", callback = function()
            if done then return end
            K.confirm("Clear all your walls?", function()
                for i = 1, N * N do
                    if h[i] ~= 0 then undo[#undo + 1] = { "h", i, h[i] }; h[i] = 0 end
                    if v[i] ~= 0 then undo[#undo + 1] = { "v", i, v[i] }; v[i] = 0 end
                end
                showErr = false; save(); status(); G.redraw(true)
            end)
          end } } } }
    if clue then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
