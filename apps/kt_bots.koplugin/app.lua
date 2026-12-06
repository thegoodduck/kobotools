-- Park the Bot: slide robots until they bump into each other and park the red one on the centre square
return function(on_close)
    local K = require("ktkit")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local E = dofile(here .. "/engine.lua")
    K.seed()
    local st = K.settings("bots")
    local LEVELS = { { 4, 3, 5, "Easy · 3-5 moves" }, { 5, 5, 7, "Medium · 5-7 moves" }, { 6, 7, 10, "Hard · 7-10 moves" } }
    local level = st:readSetting("level") or 1
    local solved = st:readSetting("solved") or { 0, 0, 0 }
    local stars = st:readSetting("stars") or { 0, 0, 0 }
    local start, pos, par, moves, undo, sel, done, helped, lastMove
    local G
    local INK = K.rgb(0x18, 0x18, 0x20)
    local BODY = { K.C.red, K.C.blue, K.C.green, K.C.yellow, K.C.purple, K.C.teal }
    local SYM = { "", "●", "▲", "■", "◆", "★" }
    local ARROW = { "↑", "→", "↓", "←" }

    local function status(m)
        if m then return G.set(m) end
        if done then
            local s = (moves <= par) and "★★★" or ((moves <= par + 2) and "★★" or "★")
            return G.set(string.format("Parked in %d moves (best %d) %s · %d solved%s", moves, par, s, solved[level], helped and "" or ""))
        end
        G.set(string.format("%s · moves %d · best %d · %s", LEVELS[level][4], moves, par, sel and "tap where it should slide" or "tap a robot"))
    end
    local function newPuzzle()
        local L = LEVELS[level]
        local p, n = E.generate(L[1], L[2], L[3])
        start, pos, par = p, {}, n
        for k, v in ipairs(p) do pos[k] = v end
        moves, undo, sel, done, helped, lastMove = 0, {}, nil, false, false, nil
        st:saveSetting("level", level); st:flush()
    end

    -- ---------------------------------------------------------------- painting
    local function geo(w, h)
        local L = {}
        L.cell = math.floor(math.min(w - 40, h - 40) / 5)
        L.gx = math.floor((w - L.cell * 5) / 2)
        L.gy = math.floor((h - L.cell * 5) / 2)
        return L
    end
    local function drawBot(bb, cx, cy, r, k, selected)
        local col = BODY[k] or K.C.brown
        if selected then K.circle(bb, cx, cy, r + 16, K.C.lyellow); K.circle(bb, cx, cy, r + 16, K.C.orange, 6) end
        -- antenna
        K.line(bb, cx, cy - r * 0.95, cx, cy - r * 0.6, 5, INK)
        K.circle(bb, cx, cy - r * 1.0, r * 0.12, col)
        -- head
        K.rrect(bb, cx - r * 0.8, cy - r * 0.62, r * 1.6, r * 1.4, INK, math.floor(r * 0.35))
        K.rrect(bb, cx - r * 0.72, cy - r * 0.54, r * 1.44, r * 1.24, col, math.floor(r * 0.3))
        -- face plate, eyes, mouth
        K.rrect(bb, cx - r * 0.52, cy - r * 0.36, r * 1.04, r * 0.62, K.WHITE, math.floor(r * 0.16))
        K.circle(bb, cx - r * 0.24, cy - r * 0.08, r * 0.13, INK)
        K.circle(bb, cx + r * 0.24, cy - r * 0.08, r * 0.13, INK)
        K.fill(bb, cx - r * 0.3, cy + r * 0.4, r * 0.6, math.max(4, r * 0.08), INK)
        if k > 1 then K.drawText(bb, SYM[k] or "", math.floor(r * 0.42), cx - r * 0.5, cy + r * 0.48, r, r * 0.4, INK, true) end
    end
    local function paint(bb, x, y, w, h)
        if not pos then return end
        local L = geo(w, h)
        local c = L.cell
        local ox, oy = x + L.gx, y + L.gy
        K.fill(bb, x, y, w, h, K.rgb(0xE4, 0xE8, 0xEC))
        for i = 1, 25 do
            local cx, cy = (i - 1) % 5, math.floor((i - 1) / 5)
            local px, py = ox + cx * c, oy + cy * c
            K.fill(bb, px + 3, py + 3, c - 6, c - 6, ((cx + cy) % 2 == 0) and K.rgb(0x9A, 0xA8, 0xB8) or K.rgb(0x88, 0x96, 0xA8))
            if i == E.CENTRE then
                K.circle(bb, px + c / 2, py + c / 2, c * 0.42, K.C.lred)
                K.circle(bb, px + c / 2, py + c / 2, c * 0.42, K.C.red, 6)
                K.circle(bb, px + c / 2, py + c / 2, c * 0.24, K.C.red, 6)
            end
        end
        -- the last slide, as a faint trail
        if lastMove then
            local a, b = lastMove[1], lastMove[2]
            local ax, ay = ox + ((a - 1) % 5) * c + c / 2, oy + math.floor((a - 1) / 5) * c + c / 2
            local bx, by = ox + ((b - 1) % 5) * c + c / 2, oy + math.floor((b - 1) / 5) * c + c / 2
            K.line(bb, ax, ay, bx, by, 8, K.rgb(0xC8, 0xD0, 0xD8))
        end
        for k, p in ipairs(pos) do
            local px, py = ox + ((p - 1) % 5) * c + c / 2, oy + math.floor((p - 1) / 5) * c + c / 2
            drawBot(bb, px, py, c * 0.34, k, sel == k)
        end
        -- where the chosen robot can go
        if sel then
            for d = 1, 4 do
                local to = E.slide(pos, sel, d)
                if to then
                    local px, py = ox + ((to - 1) % 5) * c, oy + math.floor((to - 1) / 5) * c
                    K.circle(bb, px + c / 2, py + c / 2, c * 0.2, K.C.lgreen)
                    K.circle(bb, px + c / 2, py + c / 2, c * 0.2, K.C.green, 4)
                    K.drawText(bb, ARROW[d], math.floor(c * 0.24), px, py, c, c, INK, true)
                end
            end
        end
        K.border(bb, ox - 4, oy - 4, c * 5 + 8, c * 5 + 8, 5, INK)
    end
    local function tap(tx, ty)
        if not pos or done then return end
        local L = geo(G.bw, G.bh)
        local cx, cy = math.floor((tx - L.gx) / L.cell), math.floor((ty - L.gy) / L.cell)
        if cx < 0 or cy < 0 or cx > 4 or cy > 4 then return end
        local i = cy * 5 + cx + 1
        for k, p in ipairs(pos) do
            if p == i then sel = (sel ~= k) and k or nil; status(); return G.redraw() end
        end
        if not sel then return status("Tap a robot first") end
        local sx, sy = (pos[sel] - 1) % 5, math.floor((pos[sel] - 1) / 5)
        local d
        if cx == sx then d = (cy < sy) and 1 or 3 elseif cy == sy then d = (cx > sx) and 2 or 4 end
        if not d then return status("Robots slide in straight lines: tap a square in the same row or column") end
        local to = E.slide(pos, sel, d)
        if not to then return status("Nothing would stop it that way: it would roll off the board") end
        undo[#undo + 1] = { sel, pos[sel] }
        lastMove = { pos[sel], to }
        pos[sel] = to
        moves = moves + 1
        if pos[1] == E.CENTRE then
            done = true
            solved[level] = solved[level] + 1
            local s = (moves <= par) and 3 or ((moves <= par + 2) and 2 or 1)
            if not helped then stars[level] = stars[level] + s end
            st:saveSetting("solved", solved); st:saveSetting("stars", stars); st:flush()
            sel = nil
        end
        status(); G.redraw(done)
    end

    G = K.game{ title = "Park the Bot", color = K.rgb(0x3A, 0x4A, 0x6A), paint = paint, tap = tap, on_close = on_close,
        keep = { app = "bots",
            get = function()
                if not pos or done then return nil end
                return { level = level, start = start, pos = pos, par = par, moves = moves, helped = helped }
            end,
            set = function(t)
                if not LEVELS[t.level or 0] or type(t.start) ~= "table" or type(t.pos) ~= "table" or #t.pos ~= #t.start then return false end
                level, start, pos, par = t.level, t.start, t.pos, t.par or 0
                moves, undo, sel, done, helped, lastMove = t.moves or 0, {}, nil, false, t.helped and true or false, nil
            end },
        rows = { {
            { text = "Undo", callback = function()
                if not pos or done then return end
                local u = table.remove(undo)
                if not u then return end
                pos[u[1]] = u[2]; moves = moves + 1; sel, lastMove = nil, nil
                status(); G.redraw()
            end },
            { text = "Hint", callback = function()
                if not pos or done then return end
                local n, first = E.solve(pos, 16)
                if not first then return status("No way from here: Undo or Restart") end
                helped = true
                sel = first[1]
                local to = E.slide(pos, first[1], first[2])
                status(string.format("Hint: slide this robot %s (%d move%s to go)", ({ "up", "right", "down", "left" })[first[2]], n, n == 1 and "" or "s"))
                G.redraw()
                return to
            end },
            { text = "Restart", callback = function()
                if not pos then return end
                pos = {}
                for k, v in ipairs(start) do pos[k] = v end
                moves, undo, sel, done, lastMove = 0, {}, nil, false, nil
                status(); G.redraw(true)
            end },
            { text = "New…", callback = function()
                local names = {}
                for i, l in ipairs(LEVELS) do names[i] = l[4] .. (solved[i] > 0 and string.format("  ✓%d · ★%d", solved[i], stars[i]) or "") end
                K.choose("New puzzle", names, function(i) level = i; newPuzzle(); status(); G.redraw(true) end)
            end },
        } } }
    if not pos then newPuzzle() end
    status()
    G.show()
end
