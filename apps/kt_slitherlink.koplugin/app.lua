-- Slitherlink: Draw one closed loop through the dots: each number says how many of its sides the loop uses. Levels
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("slitherlink")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level", 1)
    if not okn(level, 1, 1e6) then level = 1 end -- a damaged level starts again at 1
    local R, C, region, clue, H, V, G, won
    local function inR(r, c) return r >= 1 and r <= R and c >= 1 and c <= C and region[r][c] end
    local function outsideConnected()
        -- every non-region cell must reach the border through non-region cells (no holes)
        local seen, q = {}, {}
        for r = 1, R do seen[r] = {} end
        for r = 1, R do for c = 1, C do
            if not region[r][c] and (r == 1 or c == 1 or r == R or c == C) then seen[r][c] = true; q[#q + 1] = { r, c } end
        end end
        local i = 1
        while i <= #q do
            local r, c = q[i][1], q[i][2]; i = i + 1
            for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
                local rr, cc = r + d[1], c + d[2]
                if rr >= 1 and rr <= R and cc >= 1 and cc <= C and not region[rr][cc] and not seen[rr][cc] then seen[rr][cc] = true; q[#q + 1] = { rr, cc } end
            end
        end
        for r = 1, R do for c = 1, C do if not region[r][c] and not seen[r][c] then return false end end end
        return true
    end
    local function noPinch(r0, c0)
        -- no 2x2 block (incl. the outside) may hold exactly a diagonal pair
        for r = r0 - 1, r0 do for c = c0 - 1, c0 do
            local a, b, cc, d = inR(r, c), inR(r, c + 1), inR(r + 1, c), inR(r + 1, c + 1)
            if (a and d and not b and not cc) or (b and cc and not a and not d) then return false end
        end end
        return true
    end
    local function setup()
        R = level <= 2 and 5 or (level <= 4 and 6 or (level <= 7 and 7 or 8))
        C = R
        won = false
        region = {}
        for r = 1, R do region[r] = {} end
        region[math.random(2, R - 1)][math.random(2, C - 1)] = true
        local count, target = 1, math.floor(R * C * (0.4 + math.random() * 0.15))
        local tries = 0
        while count < target and tries < 4000 do
            tries = tries + 1
            local r, c = math.random(1, R), math.random(1, C)
            if not region[r][c] and (inR(r - 1, c) or inR(r + 1, c) or inR(r, c - 1) or inR(r, c + 1)) then
                region[r][c] = true
                if noPinch(r, c) and outsideConnected() then count = count + 1 else region[r][c] = nil end
            end
        end
        clue, H, V = {}, {}, {}
        local keep = math.max(0.55, 0.92 - level * 0.04)
        for r = 1, R do clue[r] = {} for c = 1, C do
            local k = 0
            local me = inR(r, c)
            if me ~= inR(r - 1, c) then k = k + 1 end
            if me ~= inR(r + 1, c) then k = k + 1 end
            if me ~= inR(r, c - 1) then k = k + 1 end
            if me ~= inR(r, c + 1) then k = k + 1 end
            clue[r][c] = math.random() < keep and k or -1
        end end
        for j = 0, R do H[j] = {} for i = 0, C - 1 do H[j][i] = 0 end end
        for j = 0, R - 1 do V[j] = {} for i = 0, C do V[j][i] = 0 end end
    end
    local function cellCount(r, c) -- r, c 1-based
        local k = 0
        if H[r - 1][c - 1] == 1 then k = k + 1 end
        if H[r][c - 1] == 1 then k = k + 1 end
        if V[r - 1][c - 1] == 1 then k = k + 1 end
        if V[r - 1][c] == 1 then k = k + 1 end
        return k
    end
    local function check()
        for r = 1, R do for c = 1, C do if clue[r][c] >= 0 and cellCount(r, c) ~= clue[r][c] then return false end end end
        -- vertex degrees 0 or 2, and one connected loop
        local deg, adj, total, start = {}, {}, 0, nil
        local function key(j, i) return j * 100 + i end
        local function add(a, b) adj[a] = adj[a] or {}; adj[b] = adj[b] or {}; table.insert(adj[a], b); table.insert(adj[b], a); deg[a] = (deg[a] or 0) + 1; deg[b] = (deg[b] or 0) + 1; total = total + 1; start = a end
        for j = 0, R do for i = 0, C - 1 do if H[j][i] == 1 then add(key(j, i), key(j, i + 1)) end end end
        for j = 0, R - 1 do for i = 0, C do if V[j][i] == 1 then add(key(j, i), key(j + 1, i)) end end end
        if total == 0 then return false end
        for _, d in pairs(deg) do if d ~= 2 then return false end end
        local seen, stack, n = { [start] = true }, { start }, 0
        while #stack > 0 do
            local v = table.remove(stack); n = n + 1
            for _, w in ipairs(adj[v]) do if not seen[w] then seen[w] = true; stack[#stack + 1] = w end end
        end
        local verts = 0
        for _ in pairs(deg) do verts = verts + 1 end
        return n == verts
    end
    local function status()
        G.set(won and ("Level " .. level .. " loop closed! ★ Next ▶") or ("Level " .. level .. " · " .. R .. "×" .. C .. " · tap an edge: line → ✕ → clear"))
        -- keep the puzzle in progress so closing the app loses nothing
        if won then st:delSetting("game") else st:saveSetting("game", { level = level, R = R, C = C, region = region, clue = clue, H = H, V = V }) end
        st:flush()
    end
    local function restore()
        local g = st:readSetting("game")
        if type(g) ~= "table" or g.level ~= level or type(g.H) ~= "table" or type(g.V) ~= "table" or type(g.clue) ~= "table" then return false end
        -- a damaged saved puzzle is checked whole before use (a new one is made instead)
        if not okn(g.R, 2, 20) or not okn(g.C, 2, 20) or (g.region ~= nil and type(g.region) ~= "table") then return false end
        local function rows(t, r0, r1, c0, c1, lo, hi)
            for r = r0, r1 do
                if type(t[r]) ~= "table" then return false end
                for c = c0, c1 do if not okn(t[r][c], lo, hi) then return false end end
            end
            return true
        end
        if not rows(g.clue, 1, g.R, 1, g.C, -1, 4) or not rows(g.H, 0, g.R, 0, g.C - 1, 0, 2) or not rows(g.V, 0, g.R - 1, 0, g.C, 0, 2) then return false end
        for r = 1, g.R do if g.region and g.region[r] ~= nil and type(g.region[r]) ~= "table" then return false end end
        R, C, region, clue, H, V, won = g.R, g.C, g.region or {}, g.clue, g.H, g.V, false
        for r = 1, R do region[r] = region[r] or {} end
        return true
    end
    local function geom(w, h)
        local cell = math.floor(math.min((w - 40) / C, (h - 40) / R))
        return cell, math.floor((w - cell * C) / 2), math.floor((h - cell * R) / 2)
    end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        ox, oy = x + ox, y + oy
        if won then for r = 1, R do for c = 1, C do if region[r][c] then K.fill(bb, ox + (c - 1) * cell, oy + (r - 1) * cell, cell, cell, K.C.lyellow) end end end end
        for r = 1, R do for c = 1, C do if clue[r][c] >= 0 then
            local k = cellCount(r, c)
            local col = k == clue[r][c] and K.C.green or (k > clue[r][c] and K.C.red or K.BLACK)
            K.drawText(bb, clue[r][c], math.floor(cell * 0.5), ox + (c - 1) * cell, oy + (r - 1) * cell, cell, cell, col, true)
        end end end
        local lt = math.max(5, math.floor(cell * 0.08))
        for j = 0, R do for i = 0, C - 1 do
            local x1, y1 = ox + i * cell, oy + j * cell
            if H[j][i] == 1 then K.fill(bb, x1, y1 - lt / 2, cell, lt, K.C.blue)
            elseif H[j][i] == 2 then K.drawText(bb, "✕", math.floor(cell * 0.22), x1, y1 - cell * 0.15, cell, cell * 0.3, K.C.red) end
        end end
        for j = 0, R - 1 do for i = 0, C do
            local x1, y1 = ox + i * cell, oy + j * cell
            if V[j][i] == 1 then K.fill(bb, x1 - lt / 2, y1, lt, cell, K.C.blue)
            elseif V[j][i] == 2 then K.drawText(bb, "✕", math.floor(cell * 0.22), x1 - cell * 0.15, y1, cell * 0.3, cell, K.C.red) end
        end end
        for j = 0, R do for i = 0, C do K.circle(bb, ox + i * cell, oy + j * cell, math.max(4, math.floor(cell * 0.06)), K.BLACK) end end
    end
    local function tap(tx, ty)
        if won then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local fx, fy = (tx - ox) / cell, (ty - oy) / cell
        local hj, hi = math.floor(fy + 0.5), math.floor(fx)
        local vi, vj = math.floor(fx + 0.5), math.floor(fy)
        local dh, dv = math.abs(fy - hj), math.abs(fx - vi)
        if dh <= dv then
            if dh > 0.38 or hj < 0 or hj > R or hi < 0 or hi > C - 1 then return end
            H[hj][hi] = (H[hj][hi] + 1) % 3
        else
            if dv > 0.38 or vi < 0 or vi > C or vj < 0 or vj > R - 1 then return end
            V[vj][vi] = (V[vj][vi] + 1) % 3
        end
        if check() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    if not restore() then setup() end
    local U = K.undo(function() return { H, V } end)
    G = K.game{ title = "Slitherlink", color = K.C.blue, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if won then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function()
              for j = 0, R do for i = 0, C - 1 do H[j][i] = 0 end end
              for j = 0, R - 1 do for i = 0, C do V[j][i] = 0 end end
              won = false; status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if won then G.set("Solved! Tap Next for a new puzzle"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Slitherlink", "Connect neighbouring dots with lines to make ONE closed loop that never crosses or branches.\n\nEach number tells how many of the four sides of its square are part of the loop. Squares without a number can have any count.\n\nTap between two dots to draw a line, tap again for a ✕ (no line here), and again to clear.\n\nNumbers turn green when satisfied and red when they have too many lines. The grid grows as you level up.") end } } } }
    status(); G.show()
end
