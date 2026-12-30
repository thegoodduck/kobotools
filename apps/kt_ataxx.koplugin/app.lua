-- Ataxx: clone or jump onto empty squares and flip every enemy piece around where you land
return function(on_close)
    local K = require("ktkit")
    -- ENGINE START
    local D = require("ktduel")
    local N = 7
    local LAYOUTS = {
        open = {},
        cross = { { 3, 4 }, { 4, 3 }, { 4, 5 }, { 5, 4 } },
        pillars = { { 3, 3 }, { 3, 5 }, { 5, 3 }, { 5, 5 } },
        wall = { { 4, 1 }, { 4, 2 }, { 4, 6 }, { 4, 7 } },
    }
    local function on(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    local BLOCK = 9
    local function counts(b)
        local n = { 0, 0 }
        local empty = 0
        for r = 1, N do for c = 1, N do
            local v = b[r][c]
            if v == 1 or v == 2 then n[v] = n[v] + 1 elseif v == 0 then empty = empty + 1 end
        end end
        return n, empty
    end
    local function moves(s)
        local b, p = s.b, s.turn
        local out, cloneTo = {}, {}
        for r = 1, N do for c = 1, N do
            if b[r][c] == p then
                for dr = -2, 2 do for dc = -2, 2 do
                    local rr, cc = r + dr, c + dc
                    if (dr ~= 0 or dc ~= 0) and on(rr, cc) and b[rr][cc] == 0 then
                        local far = math.max(math.abs(dr), math.abs(dc)) == 2
                        if far then out[#out + 1] = { r, c, rr, cc, jump = true }
                        elseif not cloneTo[rr * 8 + cc] then
                            -- clones to the same square are the same move: keep one
                            cloneTo[rr * 8 + cc] = true
                            out[#out + 1] = { r, c, rr, cc }
                        end
                    end
                end end
            end
        end end
        -- clones first: they are usually better, which helps the search
        table.sort(out, function(a, b2) return (a.jump and 1 or 0) < (b2.jump and 1 or 0) end)
        return out
    end
    local function play(s, m)
        local b = D.copy(s.b)
        local p = s.turn
        if m.jump then b[m[1]][m[2]] = 0 end
        b[m[3]][m[4]] = p
        local flipped = {}
        for dr = -1, 1 do for dc = -1, 1 do
            local rr, cc = m[3] + dr, m[4] + dc
            if on(rr, cc) and b[rr][cc] == 3 - p then b[rr][cc] = p; flipped[#flipped + 1] = { rr, cc } end
        end end
        -- quiet counts half-moves since the last clone (jumps alone can go round for ever)
        return { b = b, turn = 3 - p, ply = s.ply + 1, passes = 0, flipped = flipped, quiet = m.jump and (s.quiet or 0) + 1 or 0 }
    end
    local function pass(s)
        return { b = s.b, turn = 3 - s.turn, ply = s.ply + 1, passes = (s.passes or 0) + 1, flipped = {}, quiet = (s.quiet or 0) + 1 }
    end
    local QUIET = 100 -- 50 moves each with no clone: draw (the usual Ataxx 50-move rule)
    local function over(s)
        local n, empty = counts(s.b)
        if n[1] == 0 then return 2 end
        if n[2] == 0 then return 1 end
        if (s.quiet or 0) >= QUIET then return 0 end
        if empty == 0 or (s.passes or 0) >= 2 then
            if n[1] == n[2] then return 0 end
            return n[1] > n[2] and 1 or 2
        end
    end
    local function eval(s)
        local n = counts(s.b)
        return (n[1] - n[2]) * 100
    end
    local function newState(opt)
        local b = D.grid(N, N, 0)
        b[1][1], b[N][N], b[1][N], b[N][1] = 1, 1, 2, 2
        for _, q in ipairs(LAYOUTS[opt and opt.layout or "open"] or {}) do b[q[1]][q[2]] = BLOCK end
        return { b = b, turn = 1, ply = 0, passes = 0, flipped = {}, quiet = 0 }
    end
    -- ENGINE END
    local function geom(w, h)
        local cell = math.floor(math.min(w - 30, h - 30) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local COL = { K.C.blue, K.C.red }
    D.run{
        app = "ataxx", title = "Ataxx", color = K.rgb(0x2E, 0x4A, 0x6A), on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.4, 1.2, 3 }, ai_depth = { 1, 3, 30 }, noise = 60, pass = pass,
        options = { { key = "layout", label = "Board", choices = { "Open", "Cross in the middle", "Four pillars", "Wall with a gap" },
            values = { "open", "cross", "pillars", "wall" }, default = 1 } },
        rules = "A 7×7 board. Blue starts in the top-left and bottom-right corners, Red in the other two.\n\nOn your turn move one of your pieces to an empty square:\n• Clone: to a square right next to it (sideways or diagonally). The piece stays where it was too, so you gain a piece.\n• Jump: to a square exactly two away. The piece leaves its old square.\n\nThen every enemy piece touching the square you landed on (all 8 around it) turns into yours.\n\nIf you can't move, you pass. The game ends when the board is full, one side has no pieces left, or neither side can move. Whoever has more pieces wins. After 50 moves each with only jumps and no clone, the game is a draw.\n\nTap an empty square next to your pieces to clone there straight away. To jump, tap your piece first (its targets show: green dots for clones, orange rings for jumps), then the square.",
        new = newState,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s)
            local n, empty = counts(s.b)
            local q = s.quiet or 0
            -- jumps only for a while: say how close the 50-move draw is (short: the line is one row)
            if q >= QUIET - 20 and q < QUIET then return string.format("draw in %d · Blue %d · Red %d", QUIET - q, n[1], n[2]) end
            return string.format("Blue %d · Red %d · %d empty", n[1], n[2], empty)
        end,
        result_text = function(s, r, ctx)
            local n = counts(s.b)
            local sc = string.format(" (%d–%d)", n[1], n[2])
            if r == 0 then return "A draw" .. sc end
            if ctx.mode() == 3 then return (r == 1 and "Blue" or "Red") .. " wins" .. sc end
            return (ctx.human(r) and "You win! ★" or "The computer wins") .. sc
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local cell, ox, oy = geom(w, h)
            K.fill(bb, x, y, w, h, K.rgb(0xE8, 0xE4, 0xDA))
            local targets = {}
            if ui.sel then
                for _, m in ipairs(moves(s)) do
                    if m[1] == ui.sel[1] and m[2] == ui.sel[2] then targets[m[3] * 8 + m[4]] = m.jump and 2 or 1 end
                end
                -- clones from this piece were merged with clones from others: add them back
                for dr = -1, 1 do for dc = -1, 1 do
                    local rr, cc = ui.sel[1] + dr, ui.sel[2] + dc
                    if on(rr, cc) and s.b[rr][cc] == 0 then targets[rr * 8 + cc] = 1 end
                end end
            end
            local flipped = {}
            for _, q in ipairs(s.flipped or {}) do flipped[q[1] * 8 + q[2]] = true end
            local last = ui.last and not ui.last.pass and ui.last
            for r = 1, N do for c = 1, N do
                local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
                local v = s.b[r][c]
                K.fill(bb, cx, cy, cell, cell, v == BLOCK and K.rgb(0x50, 0x50, 0x58) or K.rgb(0xF8, 0xF6, 0xF0))
                K.border(bb, cx, cy, cell, cell, 2, K.rgb(0x90, 0x8C, 0x84))
                local mx, my = cx + math.floor(cell / 2), cy + math.floor(cell / 2)
                local rad = math.floor(cell * 0.38)
                if last and last.jump and last[1] == r and last[2] == c then
                    K.circle(bb, mx, my, math.floor(rad * 0.5), K.rgb(0xC8, 0xC4, 0xBC))
                end
                if v == 1 or v == 2 then
                    if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.circle(bb, mx, my, rad + 8, K.C.yellow) end
                    if last and last[3] == r and last[4] == c then K.circle(bb, mx, my, rad + 8, K.C.purple) end
                    D.stone(K, bb, mx, my, rad, COL[v])
                    if flipped[r * 8 + c] then K.circle(bb, mx, my, math.floor(rad * 0.3), K.WHITE) end
                end
                local t = targets[r * 8 + c]
                if t == 1 then D.dot(K, bb, mx, my, math.floor(cell * 0.14), K.C.green)
                elseif t == 2 then K.circle(bb, mx, my, math.floor(cell * 0.3), K.C.orange, 6) end
            end end
            K.border(bb, x + ox - 3, y + oy - 3, cell * N + 6, cell * N + 6, 4, K.BLACK)
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
            if not on(r, c) then return end
            local v = s.b[r][c]
            if v == s.turn then
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then ui.sel = nil else ui.sel = { r, c } end
                return true
            end
            if v ~= 0 then ui.sel = nil return true end
            if ui.sel then
                local dr, dc = math.abs(r - ui.sel[1]), math.abs(c - ui.sel[2])
                local d = math.max(dr, dc)
                if d == 1 then return { ui.sel[1], ui.sel[2], r, c } end
                if d == 2 then return { ui.sel[1], ui.sel[2], r, c, jump = true } end
            end
            -- no piece picked: an empty square next to one of yours clones straight away
            for dr = -1, 1 do for dc = -1, 1 do
                local rr, cc = r + dr, c + dc
                if on(rr, cc) and s.b[rr][cc] == s.turn then ui.sel = nil return { rr, cc, r, c } end
            end end
            ui.sel = nil
            return true
        end,
    }
end
