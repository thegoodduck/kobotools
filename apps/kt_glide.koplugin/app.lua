-- Gem Glide: roll the ball to pick up every gem; it only stops at walls and stop rings, and mines end the run
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("glide")
    local SIZES = { { 8, 10 }, { 10, 13 }, { 12, 16 } }
    local LEVELS = { "Small 8×10", "Medium 10×13", "Large 12×16" }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local P, core, at, gems, total, moves, undo, dead, done, trail, hintDir, helped
    local G
    local INK = K.rgb(0x18, 0x18, 0x20)

    local function left() local n = 0 for _ in pairs(gems) do n = n + 1 end return n end
    local function status(msg)
        if msg then return G.set(msg) end
        if done then return G.set(string.format("All %d gems in %d moves! ★ %d solved%s", total, moves, solved[level], helped and "" or " · no hints ✓")) end
        if dead then return G.set("Boom! That was a mine. Undo to step back") end
        G.set(string.format("%s · gems %d/%d · moves %d · tap where to roll", LEVELS[level], total - left(), total, moves))
    end
    local function start(p)
        P = p
        core = E.core(E.graph(P, P.start), P.start)
        at, gems, total = P.start, {}, 0
        for i in pairs(P.gems) do gems[i] = true; total = total + 1 end
        moves, undo, dead, done, trail, hintDir, helped = 0, {}, false, false, nil, nil, false
    end
    local function newPuzzle()
        local sz = SIZES[level]
        start(E.generate(sz[1], sz[2]))
        st:saveSetting("level", level); st:flush()
    end

    -- ---------------------------------------------------------------- painting
    local function geo(w, h)
        local L = {}
        L.cell = math.floor(math.min((w - 20) / P.W, (h - 20) / P.H))
        L.gx = math.floor((w - L.cell * P.W) / 2)
        L.gy = math.floor((h - L.cell * P.H) / 2)
        return L
    end
    local function centre(L, x, y, i)
        local cx, cy = (i - 1) % P.W, math.floor((i - 1) / P.W)
        return x + L.gx + cx * L.cell + L.cell / 2, y + L.gy + cy * L.cell + L.cell / 2
    end
    local function paint(bb, x, y, w, h)
        if not P then return end
        local L = geo(w, h)
        local c = L.cell
        K.fill(bb, x, y, w, h, K.rgb(0xE8, 0xE4, 0xDA))
        K.fill(bb, x + L.gx, y + L.gy, c * P.W, c * P.H, K.WHITE)
        for k = 0, P.W do K.fill(bb, x + L.gx + k * c, y + L.gy, 1, c * P.H, K.rgb(0xC8, 0xC8, 0xC8)) end
        for k = 0, P.H do K.fill(bb, x + L.gx, y + L.gy + k * c, c * P.W, 1, K.rgb(0xC8, 0xC8, 0xC8)) end
        -- the last slide, as a grey track
        if trail then
            local ax, ay = centre(L, x, y, trail[1])
            local bx, by = centre(L, x, y, trail[2])
            K.line(bb, ax, ay, bx, by, math.max(4, math.floor(c / 10)), K.rgb(0xB8, 0xB8, 0xB8))
        end
        for i = 1, P.W * P.H do
            local px, py = x + L.gx + ((i - 1) % P.W) * c, y + L.gy + math.floor((i - 1) / P.W) * c
            local cx, cy = px + c / 2, py + c / 2
            local t = P.g[i]
            if t == "#" then
                K.fill(bb, px + 1, py + 1, c - 1, c - 1, K.rgb(0x48, 0x48, 0x52))
                K.fill(bb, px + 4, py + 4, c - 8, 3, K.rgb(0x70, 0x70, 0x7A))
            elseif t == "o" then
                K.circle(bb, cx, cy, c * 0.36, K.rgb(0x8B, 0x50, 0x20), math.max(3, math.floor(c / 14)))
            elseif t == "x" then
                K.circle(bb, cx, cy, c * 0.34, K.C.red)
                K.circle(bb, cx, cy, c * 0.22, INK)
                for d = 1, 8 do
                    local v = E.DIRS[d]
                    local s = (d % 2 == 0) and 0.28 or 0.4
                    K.line(bb, cx, cy, cx + v[1] * c * s, cy + v[2] * c * s, 3, INK)
                end
            end
            if gems[i] then K.drawText(bb, "◆", math.floor(c * 0.62), px, py, c, c, K.C.blue, true) end
        end
        -- the ball
        local bx, by = centre(L, x, y, at)
        if dead then
            K.circle(bb, bx, by, c * 0.46, K.C.orange, 5)
            K.drawText(bb, "✗", math.floor(c * 0.6), bx - c / 2, by - c / 2, c, c, K.WHITE, true)
        else
            K.circle(bb, bx, by, c * 0.38, K.C.green)
            K.circle(bb, bx, by, c * 0.38, INK, 3)
            K.circle(bb, bx - c * 0.1, by - c * 0.1, c * 0.08, K.WHITE)
        end
        if hintDir and not dead then
            local v = E.DIRS[hintDir]
            local hx, hy = bx + v[1] * c, by + v[2] * c
            K.circle(bb, hx, hy, c * 0.42, K.C.yellow)
            K.circle(bb, hx, hy, c * 0.42, INK, 3)
            K.drawText(bb, E.ARROW[hintDir], math.floor(c * 0.55), hx - c / 2, hy - c / 2, c, c, INK, true)
        end
        K.border(bb, x + L.gx - 3, y + L.gy - 3, c * P.W + 6, c * P.H + 6, 3, INK)
    end

    local function roll(d)
        local j, path, boom = E.slide(P, at, d)
        if #path == 0 then return status("The ball can't roll that way: a wall is in the way") end
        local got = {}
        for _, i in ipairs(path) do if gems[i] then gems[i] = nil; got[#got + 1] = i end end
        undo[#undo + 1] = { at = at, got = got }
        trail = { at, j }
        at, moves, hintDir = j, moves + 1, nil
        if boom then dead = true end
        if not dead and not next(gems) then
            done = true
            solved[level] = solved[level] + 1
            st:saveSetting("solved", solved); st:flush()
        end
        status()
        if not dead and not done and not core[at] then status("No way back from here: some gems are out of reach. Undo") end
        G.redraw(done or moves % 12 == 0)
    end
    local function tap(tx, ty)
        if not P or done then return end
        if dead then return status("Boom! Undo to step back") end
        local L = geo(G.bw, G.bh)
        local bx, by = centre(L, 0, 0, at)
        local dx, dy = tx - bx, ty - by
        if dx * dx + dy * dy < (L.cell * 0.5) ^ 2 then return status("Tap on the side you want the ball to roll to") end
        local a = math.atan2(dx, -dy)
        local d = math.floor((a + math.pi / 8) / (math.pi / 4)) % 8 + 1
        roll(d)
    end

    G = K.game{ title = "Gem Glide", color = K.rgb(0x20, 0x50, 0x90), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "glide",
            get = function()
                if not P or done then return nil end
                local gl, u = {}, {}
                for i in pairs(gems) do gl[#gl + 1] = i end
                local og = {}
                for i in pairs(P.gems) do og[#og + 1] = i end
                for k, e in ipairs(undo) do u[k] = { at = e.at, got = e.got } end
                return { level = level, W = P.W, H = P.H, g = table.concat(P.g), start = P.start, all = og,
                    at = at, gems = gl, moves = moves, undo = u, dead = dead, helped = helped }
            end,
            set = function(t)
                if not SIZES[t.level or 0] or type(t.g) ~= "string" or #t.g ~= (t.W or 0) * (t.H or 0) then return false end
                level = t.level
                local g = {}
                for k = 1, #t.g do g[k] = t.g:sub(k, k) end
                local og = {}
                for _, i in ipairs(t.all or {}) do og[i] = true end
                start({ W = t.W, H = t.H, g = g, start = t.start, gems = og })
                gems = {}
                for _, i in ipairs(t.gems or {}) do gems[i] = true end
                at, moves, undo, dead, helped = t.at or P.start, t.moves or 0, t.undo or {}, t.dead and true or false, t.helped and true or false
            end },
        rows = { {
            { text = "Undo", callback = function()
                if not P or done then return end
                local u = table.remove(undo)
                if not u then return status("Nothing to undo") end
                for _, i in ipairs(u.got) do gems[i] = true end
                at, dead, hintDir, trail = u.at, false, nil, nil
                moves = moves + 1 -- an undo still counts as a move
                status(); G.redraw()
            end },
            { text = "Hint", callback = function()
                if not P or done then return end
                if dead then return status("Undo first: the ball hit a mine") end
                local d = E.hint(P, at, gems, core)
                if not d then return status("No way back from here: undo a few moves") end
                hintDir, helped = d, true
                status("Hint: roll " .. E.ARROW[d] .. " (the yellow ring)")
                G.redraw()
            end },
            { text = "Restart", callback = function()
                if not P then return end
                K.confirm("Start this board again from the beginning?", function()
                    local h = helped
                    start(P); helped = h
                    status(); G.redraw(true)
                end)
            end },
            { text = "New…", callback = function()
                local names = {}
                for i, l in ipairs(LEVELS) do names[i] = l .. (solved[i] > 0 and string.format("  ✓%d", solved[i]) or "") end
                K.choose("New board", names, function(i) level = i; newPuzzle(); status(); G.redraw(true) end)
            end },
        } } }
    if not P then newPuzzle() end
    status()
    G.show()
end
