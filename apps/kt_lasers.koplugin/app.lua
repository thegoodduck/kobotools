-- Laser Mirrors: Turn the mirrors to bounce the laser through every crystal. Generated levels, bigger each time
return function(on_close)
    local K = require("ktkit")
    local seed = K.seed()
    local st = K.settings("lasers")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level", 1)
    if not okn(level, 1, 1e6) then level = 1 end -- a damaged level starts again at 1
    local N, mir, target, wall, startRow, moves, G, won
    local function setup()
        N = math.min(9, 5 + math.floor((level - 1) / 2))
        for _ = 1, 200 do
            mir, target, wall = {}, {}, {}
            for r = 1, N do mir[r], target[r], wall[r] = {}, {}, {} end
            startRow = math.random(1, N)
            local r, c, dx, dy = startRow, 1, 1, 0
            local seen, path = {}, {}
            local lastTurn = 0
            local okPath = true
            for step = 1, N * N do
                if r < 1 or r > N or c < 1 or c > N then break end
                if seen[r * 100 + c] then okPath = false break end
                seen[r * 100 + c] = true
                path[#path + 1] = { r, c }
                if step - lastTurn > 1 and math.random() < 0.4 then
                    local kind = math.random() < 0.5 and "/" or "\\"
                    local ndx, ndy
                    if kind == "/" then ndx, ndy = -dy, -dx else ndx, ndy = dy, dx end
                    local nr, nc = r + ndy, c + ndx
                    if nr >= 1 and nr <= N and nc >= 1 and nc <= N and not seen[nr * 100 + nc] then
                        mir[r][c] = { sol = kind, cur = kind }; dx, dy = ndx, ndy; lastTurn = step
                    end
                end
                r, c = r + dy, c + dx
            end
            local turns = 0
            for _, p in ipairs(path) do if mir[p[1]][p[2]] then turns = turns + 1 end end
            if okPath and turns >= math.min(2 + math.floor(level / 2), N) and #path >= N + 2 then
                -- crystals on straight cells of the path
                local free = {}
                for _, p in ipairs(path) do if not mir[p[1]][p[2]] then free[#free + 1] = p end end
                K.shuffle(free)
                for i = 1, math.min(#free, 2 + math.floor(level / 2), 6) do target[free[i][1]][free[i][2]] = true end
                -- decoy mirrors and walls off the path
                local off = {}
                for rr = 1, N do for cc = 1, N do if not seen[rr * 100 + cc] then off[#off + 1] = { rr, cc } end end end
                K.shuffle(off)
                local nd = math.min(#off, 1 + level)
                for i = 1, nd do local p = off[i]; mir[p[1]][p[2]] = { sol = "/", cur = "/", decoy = true } end
                for i = nd + 1, math.min(#off, nd + math.floor(level / 3)) do wall[off[i][1]][off[i][2]] = true end
                -- scramble every mirror
                for rr = 1, N do for cc = 1, N do local m = mir[rr][cc]; if m then m.cur = math.random() < 0.5 and "/" or "\\" end end end
                break
            end
        end
        moves, won = 0, false
    end
    local trace
    local function scrambleCheck()
        -- never start already solved: flip on-path mirrors until some crystal is dark
        for _ = 1, 20 do
            local _, hit = trace()
            local all = true
            for r = 1, N do for c = 1, N do if target[r][c] and not hit[r * 100 + c] then all = false end end end
            if not all then return end
            local ms = {}
            for r = 1, N do for c = 1, N do if mir[r][c] and not mir[r][c].decoy then ms[#ms + 1] = mir[r][c] end end end
            if #ms == 0 then return end
            local m = ms[math.random(#ms)]
            m.cur = m.cur == "/" and "\\" or "/"
        end
    end
    function trace()
        local r, c, dx, dy = startRow, 1, 1, 0
        local pts, hit, seen = { { r, 0 } }, {}, {}
        for _ = 1, N * N * 4 do
            if r < 1 or r > N or c < 1 or c > N then break end
            local key = r * 1000 + c * 10 + (dx + 1) * 3 + (dy + 1)
            if seen[key] then break end
            seen[key] = true
            if wall[r][c] then pts[#pts + 1] = { r, c, wall = true } break end
            if target[r][c] then hit[r * 100 + c] = true end
            local m = mir[r][c]
            if m then
                pts[#pts + 1] = { r, c }
                if m.cur == "/" then dx, dy = -dy, -dx else dx, dy = dy, dx end
            end
            r, c = r + dy, c + dx
        end
        pts[#pts + 1] = { r, c }
        return pts, hit
    end
    local function allHit(hit)
        for r = 1, N do for c = 1, N do if target[r][c] and not hit[r * 100 + c] then return false end end end
        return true
    end
    local function status(hit)
        local n, t = 0, 0
        for r = 1, N do for c = 1, N do if target[r][c] then t = t + 1; if hit[r * 100 + c] then n = n + 1 end end end end
        G.set(won and ("Level " .. level .. " solved in " .. moves .. " turns! ★ Next ▶") or ("Level " .. level .. " · crystals lit " .. n .. "/" .. t .. " · tap a mirror to turn it"))
    end
    local function geom(w, h) local cell = math.floor(math.min((w - 60) / N, h / N)); return cell, math.floor((w - cell * N) / 2) + 20, math.floor((h - cell * N) / 2) end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        ox, oy = x + ox, y + oy
        K.fill(bb, x, y, w, h, K.rgb(0x14, 0x18, 0x2A))
        for r = 1, N do for c = 1, N do
            local cx, cy = ox + (c - 1) * cell, oy + (r - 1) * cell
            K.fill(bb, cx + 2, cy + 2, cell - 4, cell - 4, wall[r][c] and K.rgb(0x60, 0x50, 0x48) or K.rgb(0x24, 0x2A, 0x40))
        end end
        local pts, hit = trace()
        -- beam
        local function centre(r, c) return ox + (c - 0.5) * cell, oy + (r - 0.5) * cell end
        for i = 2, #pts do
            local x1, y1 = centre(pts[i - 1][1], pts[i - 1][2])
            local x2, y2 = centre(pts[i][1], pts[i][2])
            if pts[i].wall then x2, y2 = (x1 + x2) / 2 + (x2 - x1) / 2 * 0.6, (y1 + y2) / 2 + (y2 - y1) / 2 * 0.6 end
            K.line(bb, x1, y1, x2, y2, 9, K.rgb(0xFF, 0x50, 0x50))
            K.line(bb, x1, y1, x2, y2, 3, K.rgb(0xFF, 0xE0, 0xE0))
        end
        -- emitter
        local ex, ey = centre(startRow, 0)
        K.rrect(bb, ex - cell * 0.3, ey - cell * 0.25, cell * 0.5, cell * 0.5, K.C.red, 8)
        for r = 1, N do for c = 1, N do
            local cx, cy = centre(r, c)
            if target[r][c] then
                local lit = hit[r * 100 + c]
                local s = cell * 0.28
                K.poly(bb, { cx, cy - s, cx + s, cy, cx, cy + s, cx - s, cy }, lit and K.C.yellow or K.rgb(0x60, 0x70, 0x90))
                if lit then K.ring(bb, cx, cy, s * 1.3, K.C.yellow, 3) end
            end
            local m = mir[r][c]
            if m then
                local s = cell * 0.36
                if m.cur == "/" then K.line(bb, cx - s, cy + s, cx + s, cy - s, 10, K.rgb(0xA0, 0xD0, 0xFF))
                else K.line(bb, cx - s, cy - s, cx + s, cy + s, 10, K.rgb(0xA0, 0xD0, 0xFF)) end
            end
        end end
    end
    local function tap(tx, ty)
        if won then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N or not mir[r][c] then return end
        mir[r][c].cur = mir[r][c].cur == "/" and "\\" or "/"
        moves = moves + 1
        local _, hit = trace()
        if allHit(hit) then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(hit); G.redraw(won)
    end
    seed = K.seed(); setup(); scrambleCheck()
    local U = K.undo(function() return { mir = mir, moves = moves, won = won } end, 300, function(t) mir, moves, won = t.mir, t.moves, t.won end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup) -- new level: fresh history
    G = K.game{ keep = { app = "lasers",
        get = function() if won then return nil end return { level = level, N = N, mir = mir, target = target, wall = wall, startRow = startRow, moves = moves } end,
        set = function(t)
            -- a damaged saved level is checked whole before use (ktkit then makes a new one)
            if t.level ~= level or t.N ~= math.min(9, 5 + math.floor((level - 1) / 2)) or not okn(t.startRow, 1, t.N) then return false end
            for _, k in ipairs({ "mir", "target", "wall" }) do
                if type(t[k]) ~= "table" then return false end
                for r = 1, t.N do if type(t[k][r]) ~= "table" then return false end end
            end
            for r = 1, t.N do for c = 1, t.N do
                local m = t.mir[r][c]
                if m ~= nil and (type(m) ~= "table" or (m.cur ~= "/" and m.cur ~= "\\")) then return false end
            end end
            N, mir, target, wall, startRow, moves, won = t.N, t.mir, t.target, t.wall, t.startRow, okn(t.moves, 0, 1e9) and t.moves or 0, false
        end },
        title = "Laser Mirrors", color = K.C.red, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "↶ Undo", callback = function() if U.pop() then local _, hit = trace(); status(hit); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "Next ▶", callback = function() if won then level = level + 1 end seed = K.seed(); setup(); scrambleCheck(); local _, hit = trace(); status(hit); G.redraw(true) end },
          { text = "Reset", callback = function() K.seed(seed); setup(); scrambleCheck(); local _, hit = trace(); status(hit); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Laser Mirrors", "The laser fires from the red box on the left. Tap a mirror to flip it between / and \\. Light up every diamond crystal with the beam.\n\nBrown squares are walls that stop the beam. Not every mirror is needed — some are decoys.\n\nEach level adds crystals, mirrors and walls, and the grid grows every two levels.") end } } } }
    do local _, hit = trace(); status(hit) end
    G.show()
end
