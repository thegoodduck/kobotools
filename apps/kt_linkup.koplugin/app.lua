-- Link Up: Numberlink: join each pair of same-coloured dots with a path; fill every square. Levels grow
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("linkup")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level", 1)
    if not okn(level, 1, 1e6) then level = 1 end -- a damaged level starts again at 1
    local N, ends, owner, paths, active, G, won
    local COLS = { K.C.red, K.C.blue, K.C.green, K.C.yellow, K.C.orange, K.C.purple, K.C.cyan, K.C.pink, K.C.brown, K.C.lime, K.C.navy, K.C.teal }
    local function setup()
        N = math.min(9, 5 + math.floor((level - 1) / 2))
        -- random Hamiltonian path: serpentine + backbite moves
        local path = {}
        for r = 1, N do
            if r % 2 == 1 then for c = 1, N do path[#path + 1] = { r, c } end
            else for c = N, 1, -1 do path[#path + 1] = { r, c } end end
        end
        local function idxOf(p) for i, q in ipairs(path) do if q[1] == p[1] and q[2] == p[2] then return i end end end
        for _ = 1, N * N * 12 do
            if math.random() < 0.5 then
                local e = path[1]
                local d = ({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } })[math.random(4)]
                local v = { e[1] + d[1], e[2] + d[2] }
                if v[1] >= 1 and v[1] <= N and v[2] >= 1 and v[2] <= N then
                    local i = idxOf(v)
                    if i and i > 2 then
                        local np = {}
                        for k = i - 1, 1, -1 do np[#np + 1] = path[k] end
                        for k = i, #path do np[#np + 1] = path[k] end
                        path = np
                    end
                end
            else
                local n = #path
                local e = path[n]
                local d = ({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } })[math.random(4)]
                local v = { e[1] + d[1], e[2] + d[2] }
                if v[1] >= 1 and v[1] <= N and v[2] >= 1 and v[2] <= N then
                    local i = idxOf(v)
                    if i and i < n - 1 then
                        local np = {}
                        for k = 1, i do np[#np + 1] = path[k] end
                        for k = n, i + 1, -1 do np[#np + 1] = path[k] end
                        path = np
                    end
                end
            end
        end
        -- cut into segments of length >= 3
        local k = math.min(#COLS, N + math.random(0, 2))
        local cuts
        for _ = 1, 500 do
            local c = {}
            for _ = 1, k - 1 do c[#c + 1] = math.random(3, #path - 3) end
            table.sort(c)
            local ok, prev = true, 0
            for _, v in ipairs(c) do if v - prev < 3 then ok = false end prev = v end
            if ok and #path - prev >= 3 then cuts = c break end
        end
        cuts = cuts or {}
        ends, owner, paths = {}, {}, {}
        for r = 1, N do ends[r], owner[r] = {}, {} end
        local s = 1
        local color = 1
        table.insert(cuts, #path)
        for _, e in ipairs(cuts) do
            ends[path[s][1]][path[s][2]] = color
            ends[path[e][1]][path[e][2]] = color
            paths[color] = {}
            color = color + 1
            s = e + 1
        end
        active, won = nil, false
    end
    local function rebuildOwner()
        for r = 1, N do for c = 1, N do owner[r][c] = nil end end
        for col, p in pairs(paths) do for _, q in ipairs(p) do owner[q[1]][q[2]] = col end end
    end
    local function complete(col)
        local p = paths[col]
        if #p < 2 then return false end
        local a, b = p[1], p[#p]
        return ends[a[1]][a[2]] == col and ends[b[1]][b[2]] == col and not (a[1] == b[1] and a[2] == b[2])
    end
    local function check()
        for col in pairs(paths) do if not complete(col) then return false end end
        for r = 1, N do for c = 1, N do if not owner[r][c] then return false end end end
        return true
    end
    local function status()
        local done, tot, filled = 0, 0, 0
        for col in pairs(paths) do tot = tot + 1; if complete(col) then done = done + 1 end end
        for r = 1, N do for c = 1, N do if owner[r][c] then filled = filled + 1 end end end
        G.set(won and ("Level " .. level .. " linked! ★ Next ▶") or string.format("Level %d · pairs %d/%d · filled %d%%", level, done, tot, math.floor(filled * 100 / (N * N))))
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local o = owner[r][c]
            K.box(bb, ax, ay, gr.cell, gr.cell, K.rgb(0xF6, 0xF6, 0xF6), K.LIGHT, 1)
            if o then
                local cc = COLS[o]
                -- light tint of the path colour
                K.fill(bb, ax + 1, ay + 1, gr.cell - 2, gr.cell - 2, K.LSEQ and (({ [1] = K.C.lred, [2] = K.C.lblue, [3] = K.C.lgreen, [4] = K.C.lyellow, [5] = K.C.lorange, [6] = K.C.lpurple, [8] = K.C.lpink, [9] = K.C.lbrown })[o] or K.rgb(0xE8, 0xE8, 0xE8)) or cc)
            end
        end end
        for col, p in pairs(paths) do
            for i = 2, #p do
                local x1, y1 = gr.xy(p[i - 1][1], p[i - 1][2])
                local x2, y2 = gr.xy(p[i][1], p[i][2])
                K.line(bb, x + x1 + gr.cell / 2, y + y1 + gr.cell / 2, x + x2 + gr.cell / 2, y + y2 + gr.cell / 2, math.floor(gr.cell * 0.3), COLS[col])
            end
        end
        for r = 1, N do for c = 1, N do
            local e = ends[r][c]
            if e then
                local ax, ay = gr.xy(r, c)
                K.circle(bb, x + ax + gr.cell / 2, y + ay + gr.cell / 2, gr.cell * 0.36, COLS[e])
                if active == e then K.ring(bb, x + ax + gr.cell / 2, y + ay + gr.cell / 2, gr.cell * 0.44, K.BLACK, 4) end
            end
        end end
        if active and #paths[active] > 0 then
            local q = paths[active][#paths[active]]
            local ax, ay = gr.xy(q[1], q[2])
            K.border(bb, x + ax + 3, y + ay + 3, gr.cell - 6, gr.cell - 6, 5, K.BLACK)
        end
        K.border(bb, x + gr.ox, y + gr.oy, gr.cell * N, gr.cell * N, 3, K.BLACK)
    end
    local function tap(tx, ty)
        if won then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        local e = ends[r][c]
        local o = owner[r][c]
        local ap = active and paths[active]
        local last = ap and ap[#ap]
        local adjacent = last and (math.abs(last[1] - r) + math.abs(last[2] - c) == 1)
        if ap and adjacent and not complete(active) and (not e or e == active) then
            -- extend the active path, cutting through any other colour
            if o and o ~= active then
                local p = paths[o]
                for i, q in ipairs(p) do if q[1] == r and q[2] == c then for _ = #p, i, -1 do table.remove(p) end break end end
            elseif o == active then
                for i, q in ipairs(ap) do if q[1] == r and q[2] == c then for _ = #ap, i + 1, -1 do table.remove(ap) end break end end
                rebuildOwner(); status(); G.redraw(); return
            end
            ap[#ap + 1] = { r, c }
            if e == active then active = nil end
        elseif e then
            paths[e] = { { r, c } }
            active = e
        elseif o then
            local p = paths[o]
            for i, q in ipairs(p) do if q[1] == r and q[2] == c then for _ = #p, i + 1, -1 do table.remove(p) end break end end
            active = o
        else return end
        rebuildOwner()
        if check() then won = true; active = nil; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    setup(); rebuildOwner()
    local U = K.undo(function() return { paths } end)
    G = K.game{ keep = { app = "linkup",
        get = function() if won then return nil end return { level = level, N = N, ends = ends, owner = owner, paths = paths } end,
        set = function(t)
            -- a damaged saved puzzle is checked whole before use (ktkit then makes a new one)
            if t.level ~= level or type(t.ends) ~= "table" or type(t.owner) ~= "table" or type(t.paths) ~= "table" or #t.owner ~= t.N then return false end
            if t.N ~= math.min(9, 5 + math.floor((level - 1) / 2)) then return false end
            local function col(v) return v == nil or okn(v, 1, #COLS) end
            for r = 1, t.N do
                if type(t.ends[r]) ~= "table" or type(t.owner[r]) ~= "table" then return false end
                for c = 1, t.N do if not col(t.ends[r][c]) or not col(t.owner[r][c]) then return false end end
            end
            for k, p in pairs(t.paths) do
                if not okn(k, 1, #COLS) or type(p) ~= "table" then return false end
                for _, q in ipairs(p) do if type(q) ~= "table" or not okn(q[1], 1, t.N) or not okn(q[2], 1, t.N) then return false end end
            end
            N, ends, owner, paths, active, won = t.N, t.ends, t.owner, t.paths, nil, false
        end },
        title = "Link Up", color = K.C.blue, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if won then level = level + 1 end setup(); rebuildOwner(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for col in pairs(paths) do paths[col] = {} end active = nil; won = false; rebuildOwner(); status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if won then G.set("Solved! Tap Next for a new puzzle"); return G.redraw() end if U.pop() then active = nil; rebuildOwner(); status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Link Up", "Connect each pair of dots of the same colour with a path. Paths go up, down, left and right, can't cross, and together they must fill every square.\n\nTap a dot to start its path, then tap the next squares one at a time. Tapping a square on an existing path cuts it back to there. Drawing through another colour cuts that path.\n\nGrids grow every two levels, up to 9×9.") end } } } }
    status(); G.show()
end
