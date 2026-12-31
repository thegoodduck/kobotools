-- Quoridor: race your pawn to the far side; spend ten walls to make the other pawn's way longer
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local Q = dofile(here .. "/rules.lua")
    local N = 9
    local COL = { K.C.blue, K.C.red }
    local WALLCOL = { K.rgb(0x1E, 0x4E, 0x9E), K.rgb(0xA8, 0x2A, 0x22) }
    local function geom(w, h)
        local cell = math.floor((math.min(w, h) - 30) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local function drawWall(bb, x, y, cell, ox, oy, kind, r, c, col, thick)
        if kind == "h" then
            K.fill(bb, x + ox + (c - 1) * cell + 4, y + oy + r * cell - math.floor(thick / 2), 2 * cell - 8, thick, col)
        else
            K.fill(bb, x + ox + c * cell - math.floor(thick / 2), y + oy + (r - 1) * cell + 4, thick, 2 * cell - 8, col)
        end
    end
    local function sameWall(a, b) return a and b and a.kind == b.kind and a.r == b.r and a.c == b.c end
    -- a damaged saved file must not stop the app from opening: ktduel resumes whatever it reads, so a bad
    -- saved game is dropped here for a new one, bad settings go back to defaults, the score keeps its readable counts
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okGrid(b, R, C, okv)
        if type(b) ~= "table" then return false end
        for r = 1, R do
            if type(b[r]) ~= "table" then return false end
            for c = 1, C do if not okv(b[r][c]) then return false end end
        end
        return true
    end
    local function fixSave(app, okGame)
        local st, bad = K.settings(app), false
        local function chk(k, ok) local v = st:readSetting(k) if v ~= nil and not ok(v) then st:delSetting(k); bad = true end end
        chk("mode", function(v) return okn(v, 1, 3) end)
        chk("level", function(v) return okn(v, 1, 3) end)
        for _, k in ipairs({ "score_cpu", "score_2p" }) do
            local v = st:readSetting(k)
            if v ~= nil then
                local t = type(v) == "table" and v or {}
                local f = { 0, 0, 0 }
                for i = 1, 3 do if okn(t[i], 0, 1e9) then f[i] = t[i] end end
                if type(v) ~= "table" or f[1] ~= v[1] or f[2] ~= v[2] or f[3] ~= v[3] then st:saveSetting(k, f); bad = true end
            end
        end
        chk("game", function(v) if type(v) ~= "table" or type(v.S) ~= "table" then return false end local ok, r = pcall(okGame, v.S) return ok and r end)
        if bad then st:flush() end
    end
    fixSave("quoridor", function(s)
        local N = Q.N
        local function pt(p) return type(p) == "table" and okn(p[1], 1, N) and okn(p[2], 1, N) end
        if type(s.pos) ~= "table" or not pt(s.pos[1]) or not pt(s.pos[2]) or not okn(s.turn, 1, 2) or not okn(s.ply, 0, 1e6) then return false end
        if type(s.walls) ~= "table" or not okn(s.walls[1], 0, 10) or not okn(s.walls[2], 0, 10) then return false end
        for _, k in ipairs({ "h", "v" }) do
            local w = s[k]
            if type(w) ~= "table" then return false end
            for k, x in pairs(w) do if not okn(k, 1, 64) or not (x == 1 or x == 2 or x == true) then return false end end
        end
        return true
    end)
    D.run{
        app = "quoridor", title = "Quoridor", color = K.rgb(0x5A, 0x44, 0x2E), on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.5, 1.5, 3.5 }, ai_depth = { 1, 3, 30 }, noise = 120,
        rules = "Each player has a pawn and ten walls. Blue starts at the bottom and must reach the top row; Red starts at the top and must reach the bottom row. First to the far side wins.\n\nOn your turn either:\n• move your pawn one square up, down, left or right (not through a wall), or\n• place one of your walls. A wall is two squares long and lies in the grooves between squares. Walls can't overlap or cross, and you may never cut a player off completely: there must always be some way through.\n\nPawns can't share a square. If the other pawn is right next to you, you may jump over it; if a wall or the edge is behind it, you may step diagonally to either side of it instead.\n\nTap a square to move there (green dots show where you can go). Tap near the edge of a square, in a groove, to see a wall there; tap the same spot again to place it.",
        new = function() return Q.new() end,
        moves = Q.moves, play = Q.play, over = Q.over, eval = Q.eval,
        status = function(s)
            return string.format("Walls left: Blue %d · Red %d · steps to go %d / %d", s.walls[1], s.walls[2], Q.dist(s, 1) or 0, Q.dist(s, 2) or 0)
        end,
        result_text = function(s, r, ctx)
            if r == 0 then return "A draw (300 moves)" end
            if ctx.mode() == 3 then return (r == 1 and "Blue" or "Red") .. " reaches the far side and wins" end
            return ctx.human(r) and "You win! ★ Across the board" or "The computer got across first"
        end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cell, ox, oy = geom(w, h)
            K.fill(bb, x, y, w, h, K.rgb(0x8A, 0x6A, 0x48))
            local steps = {}
            if not ctx.thinking() and ctx.human(s.turn) and not Q.over(s) then
                for _, m in ipairs(Q.steps(s)) do steps[m[1] * 16 + m[2]] = true end
            end
            for r = 1, N do for c = 1, N do
                local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
                local col = K.rgb(0xF2, 0xE8, 0xD8)
                if r == 1 then col = K.rgb(0xD8, 0xE4, 0xF6) elseif r == N then col = K.rgb(0xF6, 0xDC, 0xD8) end
                K.fill(bb, cx + 5, cy + 5, cell - 10, cell - 10, col)
                if steps[r * 16 + c] then D.dot(K, bb, cx + math.floor(cell / 2), cy + math.floor(cell / 2), math.floor(cell * 0.13), K.C.green) end
            end end
            for k, p in pairs(s.h) do drawWall(bb, x, y, cell, ox, oy, "h", math.floor((k - 1) / 8) + 1, (k - 1) % 8 + 1, WALLCOL[p] or K.BLACK, 12) end
            for k, p in pairs(s.v) do drawWall(bb, x, y, cell, ox, oy, "v", math.floor((k - 1) / 8) + 1, (k - 1) % 8 + 1, WALLCOL[p] or K.BLACK, 12) end
            local last = ui.last
            if last and last.wall then drawWall(bb, x, y, cell, ox, oy, last.wall, last[1], last[2], K.C.yellow, 4) end
            if ui.wall then
                local wl = ui.wall
                drawWall(bb, x, y, cell, ox, oy, wl.kind, wl.r, wl.c, wl.ok and K.C.green or K.rgb(0xF0, 0x90, 0x88), 16)
            end
            for p = 1, 2 do
                local cx = x + ox + (s.pos[p][2] - 1) * cell + math.floor(cell / 2)
                local cy = y + oy + (s.pos[p][1] - 1) * cell + math.floor(cell / 2)
                local rad = math.floor(cell * 0.34)
                if last and not last.wall and not last.pass and last[1] == s.pos[p][1] and last[2] == s.pos[p][2] then K.circle(bb, cx, cy, rad + 7, K.C.purple) end
                D.stone(K, bb, cx, cy, rad, COL[p])
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local fx, fy = (tx - ox) / cell, (ty - oy) / cell
            if fx < -0.3 or fy < -0.3 or fx > N + 0.3 or fy > N + 0.3 then return end
            local c, r = math.floor(fx) + 1, math.floor(fy) + 1
            local u, v = fx - (c - 1), fy - (r - 1)
            local E = 0.25
            local nearH = math.min(v, 1 - v) -- distance to the top/bottom groove
            local nearV = math.min(u, 1 - u)
            local want
            if nearH < E and nearH <= nearV then
                local wr = v < 0.5 and r - 1 or r
                local wc = u < 0.5 and c - 1 or c
                wc = math.max(1, math.min(8, wc))
                want = { kind = "h", r = wr, c = wc }
            elseif nearV < E then
                local wc = u < 0.5 and c - 1 or c
                local wr = v < 0.5 and r - 1 or r
                wr = math.max(1, math.min(8, wr))
                want = { kind = "v", r = wr, c = wc }
            end
            if want then
                if want.r < 1 or want.r > 8 or want.c < 1 or want.c > 8 then ui.wall = nil return true end
                if sameWall(want, ui.wall) and ui.wall.ok then
                    ui.wall = nil
                    return { want.r, want.c, wall = want.kind }
                end
                want.ok = Q.wallOK(s, want.kind, want.r, want.c)
                ui.wall = want
                return true
            end
            ui.wall = nil
            for _, m in ipairs(Q.steps(s)) do if m[1] == r and m[2] == c then return { r, c } end end
            return true
        end,
    }
end
