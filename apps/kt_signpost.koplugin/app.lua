-- Signpost: link the squares into one path 1, 2, 3 … where each next square lies along the arrow
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("signpost")
    local SIZES = { 4, 5, 6, 7 }
    local EXTRA = { 3, 3, 2, 0 }
    local LEVELS = { "Easy 4×4", "Medium 5×5", "Hard 6×6", "Expert 7×7" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0, 0 }
    local N, arrow, given, sol, nxt, sel, undo, done
    local G
    local INK = K.rgb(0x2A, 0x4A, 0x5A)
    local CHAIN = { K.rgb(0xF6, 0xDC, 0xC0), K.rgb(0xD4, 0xE8, 0xF6), K.rgb(0xE6, 0xD8, 0xF2), K.rgb(0xF6, 0xF0, 0xC0), K.rgb(0xD6, 0xF0, 0xE6), K.rgb(0xF6, 0xD4, 0xE0) }

    local function save()
        st:saveSetting("level", level)
        st:saveSetting("solved", solved)
        if done then st:delSetting("game")
        else
            local gl, nl = {}, {}
            for i, n in pairs(given) do gl[#gl + 1] = { i, n } end
            for i = 1, N * N do nl[i] = nxt[i] or 0 end
            st:saveSetting("game", { N = N, arrow = arrow, given = gl, sol = sol, nxt = nl })
        end
        st:flush()
    end
    local function newPuzzle(after)
        N = SIZES[level]
        K.work("Making a " .. N .. "×" .. N .. " puzzle…", function() return E.generate(N, EXTRA[level]) end, function(a, g, s)
            if not a then return K.info("Couldn't make a puzzle, try again.") end
            arrow, given, sol = a, g, s
            nxt, sel, undo, done = {}, nil, {}, false
            save()
            if after then after() end
        end)
    end
    local function prevOf()
        local p = {}
        for i = 1, N * N do if nxt[i] then p[nxt[i]] = i end end
        return p
    end
    -- labels: numbers where a chain holds a given, else "a", "a+1", …; also conflicts
    local function labels()
        local p = prevOf()
        local lab, chainOf, bad = {}, {}, {}
        local letter = 0
        local nchain = 0
        for i = 1, N * N do
            if not p[i] then
                nchain = nchain + 1
                local cells = {}
                local j = i
                local guard = 0
                while j and guard <= N * N do cells[#cells + 1] = j; j = nxt[j]; guard = guard + 1 end
                local off
                for k, c in ipairs(cells) do
                    if given[c] then
                        local o = given[c] - k
                        if off and off ~= o then for _, x in ipairs(cells) do bad[x] = true end end
                        off = off or o
                    end
                end
                if off and (off + 1 < 1 or off + #cells > N * N) then for _, x in ipairs(cells) do bad[x] = true end end
                local name
                if not off and #cells > 1 then letter = letter + 1; name = string.char(96 + ((letter - 1) % 26) + 1) end
                for k, c in ipairs(cells) do
                    chainOf[c] = #cells > 1 and nchain or nil
                    if off then lab[c] = tostring(off + k)
                    elseif name then lab[c] = k == 1 and name or (name .. "+" .. (k - 1)) end
                end
            end
        end
        -- the same number twice (a chain's number clashing with a given elsewhere)
        local seen = {}
        for i = 1, N * N do
            local t = given[i] and tostring(given[i]) or lab[i]
            if t and tonumber(t) then
                if seen[t] then bad[i] = true; bad[seen[t]] = true else seen[t] = i end
            end
        end
        return lab, chainOf, bad
    end
    local function solNext(i)
        if sol[i] == N * N then return nil end
        for j = 1, N * N do if sol[j] == sol[i] + 1 then return j end end
    end
    local function linked()
        local n = 0
        for i = 1, N * N do if nxt[i] then n = n + 1 end end
        return n
    end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("Solved! ★ %s · %d solved · New for another", LEVELS[level], solved[level])) end
        G.set(string.format("%s · %d of %d links%s", LEVELS[level], linked(), N * N - 1, sel and " · tap a square along the arrow" or ""))
    end
    local function checkDone()
        for i = 1, N * N do if nxt[i] ~= solNext(i) then return end end
        done = true
        solved[level] = solved[level] + 1
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 30, h - 30) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function center(i, cell, x, y)
        local r, c = math.floor((i - 1) / N), (i - 1) % N
        return x + c * cell + math.floor(cell / 2), y + r * cell + math.floor(cell / 2)
    end
    local function paint(bb, x, y, w, h)
        if not arrow then return end
        local cell, ox, oy = geom(w, h)
        K.fill(bb, x, y, w, h, K.rgb(0xE0, 0xE2, 0xE6))
        local lab, chainOf, bad = labels()
        local targets = {}
        if sel then for _, j in ipairs(E.ray(N, sel, arrow[sel])) do targets[j] = true end end
        local bx, by = x + ox, y + oy
        for i = 1, N * N do
            local r, c = math.floor((i - 1) / N), (i - 1) % N
            local cx, cy = bx + c * cell, by + r * cell
            local col = K.rgb(0xFA, 0xF8, 0xF4)
            if done then col = K.rgb(0xDC, 0xF0, 0xD6)
            elseif chainOf[i] then col = CHAIN[(chainOf[i] - 1) % #CHAIN + 1] end
            if bad[i] then col = K.rgb(0xF6, 0xC4, 0xBC) end
            K.fill(bb, cx, cy, cell, cell, col)
            K.border(bb, cx, cy, cell, cell, 2, K.rgb(0x98, 0x9C, 0xA4))
            if i == sel then K.border(bb, cx + 3, cy + 3, cell - 6, cell - 6, 6, K.C.orange) end
            if targets[i] then K.circle(bb, cx + cell - 22, cy + 22, 9, K.C.green) end
        end
        -- links
        for i = 1, N * N do
            if nxt[i] then
                local x1, y1 = center(i, cell, bx, by)
                local x2, y2 = center(nxt[i], cell, bx, by)
                K.line(bb, x1, y1 + math.floor(cell * 0.18), x2, y2 + math.floor(cell * 0.18), 3, K.rgb(0x9A, 0x9E, 0xAA))
            end
        end
        for i = 1, N * N do
            local mx, my = center(i, cell, bx, by)
            -- arrow in the lower half
            local d = arrow[i]
            local ay = my + math.floor(cell * 0.18)
            if d and d > 0 then
                local dr, dc = E.DIRS[d][1], E.DIRS[d][2]
                local len = math.floor(cell * 0.26)
                local k = (dr ~= 0 and dc ~= 0) and 0.72 or 1
                local hx, hy = mx + math.floor(dc * len * k), ay + math.floor(dr * len * k)
                local tx, ty = mx - math.floor(dc * len * k), ay - math.floor(dr * len * k)
                K.line(bb, tx, ty, hx, hy, 5, INK)
                -- arrow head: two short strokes back from the tip
                local ang = math.atan2(dr, dc)
                for _, s in ipairs{ 2.5, -2.5 } do
                    local a2 = ang + s
                    K.line(bb, hx, hy, hx + math.floor(math.cos(a2) * cell * 0.13), hy + math.floor(math.sin(a2) * cell * 0.13), 5, INK)
                end
            else
                K.drawText(bb, "★", math.floor(cell * 0.32), mx - math.floor(cell / 2), ay - math.floor(cell * 0.2), cell, math.floor(cell * 0.4), K.C.orange, true)
            end
            local t = given[i] and tostring(given[i]) or lab[i]
            if t then
                local fs = math.floor(cell * (#t > 3 and 0.22 or 0.3))
                local tc = given[i] and K.BLACK or (tonumber(t) and K.C.blue or K.rgb(0x70, 0x74, 0x80))
                K.drawText(bb, t, fs, mx - math.floor(cell / 2), my - math.floor(cell * 0.46), cell, math.floor(cell * 0.42), tc, given[i] ~= nil)
            end
        end
        K.border(bb, bx - 3, by - 3, cell * N + 6, cell * N + 6, 4, K.BLACK)
    end
    local function link(a, b)
        -- no loops: following b's chain must not come back to a
        local j, guard = b, 0
        while j and guard <= N * N do
            if j == a then return status("That would make a loop") end
            j = nxt[j]; guard = guard + 1
        end
        local p = prevOf()
        undo[#undo + 1] = { a, nxt[a], p[b] }
        if p[b] then nxt[p[b]] = nil end -- b gets a new square before it
        nxt[a] = b
        sel = nil
        checkDone(); save(); status(); G.redraw(done)
    end
    local function tap(tx, ty)
        if done or not arrow then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then sel = nil; status(); return G.redraw() end
        local i = (r - 1) * N + c
        if sel == i then
            -- tap again: cut its link onward
            if nxt[i] then undo[#undo + 1] = { i, nxt[i], nil }; nxt[i] = nil end
            sel = nil; save(); status(); return G.redraw()
        end
        if sel then
            for _, j in ipairs(E.ray(N, sel, arrow[sel])) do if j == i then return link(sel, i) end end
        end
        if arrow[i] and arrow[i] > 0 then sel = i else sel = nil; status("The ★ square is the end of the path") return G.redraw() end
        status(); G.redraw()
    end
    local function fresh() newPuzzle(function() status(); G.redraw(true) end) end
    local saved = st:readSetting("game")
    if type(saved) == "table" and saved.N == SIZES[level] and type(saved.arrow) == "table" and type(saved.given) == "table"
        and type(saved.sol) == "table" and type(saved.nxt) == "table" then
        N, arrow, sol = saved.N, saved.arrow, saved.sol
        given, nxt = {}, {}
        for _, p in ipairs(saved.given) do given[p[1]] = p[2] end
        for i = 1, N * N do if (saved.nxt[i] or 0) > 0 then nxt[i] = saved.nxt[i] end end
        sel, undo, done = nil, {}, false
    end
    G = K.game{ title = "Signpost", color = INK, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Undo", callback = function()
            local u = table.remove(undo)
            if not u or done then return end
            local a, oldNext, oldPrev = u[1], u[2], u[3]
            local b = nxt[a]
            nxt[a] = oldNext
            if oldPrev and b then nxt[oldPrev] = b end
            sel = nil; save(); status(); G.redraw()
          end },
          { text = "Hint", callback = function()
            if done then return end
            -- a wrong link first, else one that's missing
            local pick
            for i = 1, N * N do if nxt[i] and nxt[i] ~= solNext(i) then pick = i break end end
            if not pick then
                local miss = {}
                for i = 1, N * N do if not nxt[i] and solNext(i) then miss[#miss + 1] = i end end
                if #miss > 0 then pick = miss[math.random(#miss)] end
            end
            if not pick then return end
            local b = solNext(pick)
            if not b then nxt[pick] = nil; return G.redraw() end
            -- clear whatever else points at b, then link
            local p = prevOf()
            undo[#undo + 1] = { pick, nxt[pick], p[b] }
            if p[b] then nxt[p[b]] = nil end
            nxt[pick] = b
            sel = nil
            checkDone(); save(); status(); G.redraw(done)
          end },
          { text = "New", callback = fresh },
          { text = "Size…", callback = function()
            local names = {}
            for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and ("  ✓" .. solved[i]) or "") end
            K.choose("Size", names, function(i) level = i; fresh() end)
          end } } } }
    if arrow then status(); G.show()
    else
        G.show()
        newPuzzle(function() status(); G.redraw(true) end)
    end
end
