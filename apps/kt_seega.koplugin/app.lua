-- Seega: the Egyptian game. Place your pieces two at a time, then step and sandwich enemy pieces
return function(on_close)
    local K = require("ktkit")
    -- ENGINE START
    local D = require("ktduel")
    local N = 5
    local MID = 3
    local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    local function onBoard(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    local cache = setmetatable({}, { __mode = "k" })
    -- what a piece of p arriving on (r, c) captures (the middle square is safe)
    local function captures(b, p, r, c)
        local out = {}
        for _, d in ipairs(DIRS) do
            local r1, c1, r2, c2 = r + d[1], c + d[2], r + 2 * d[1], c + 2 * d[2]
            if onBoard(r2, c2) and b[r1][c1] == 3 - p and b[r2][c2] == p and not (r1 == MID and c1 == MID) then out[#out + 1] = { r1, c1 } end
        end
        return out
    end
    local function moves(s)
        local ms = cache[s]
        if ms then return ms end
        ms = {}
        if s.placing then
            for r = 1, N do for c = 1, N do
                if s.b[r][c] == 0 and not (r == MID and c == MID) then ms[#ms + 1] = { r, c, place = true } end
            end end
        else
            for r = 1, N do for c = 1, N do
                if s.b[r][c] == s.turn then
                    for _, d in ipairs(DIRS) do
                        local tr, tc = r + d[1], c + d[2]
                        if onBoard(tr, tc) and s.b[tr][tc] == 0 then
                            s.b[r][c] = 0
                            local cap = captures(s.b, s.turn, tr, tc)
                            s.b[r][c] = s.turn
                            ms[#ms + 1] = { r, c, tr, tc, cap = #cap > 0 and cap or nil }
                        end
                    end
                end
            end end
        end
        cache[s] = ms
        return ms
    end
    local function play(s, m)
        local b = D.copy(s.b)
        local p = s.turn
        local n = { s.n[1], s.n[2] }
        local t = { b = b, n = n, ply = s.ply + 1, quiet = s.quiet + 1 }
        if m.place then
            b[m[1]][m[2]] = p
            t.placed = s.placed + 1
            -- two pieces per turn; when the board is full (but the middle), moving starts
            if t.placed >= 24 then
                t.placing = false
                t.turn = 3 - p -- the player who didn't place last moves first
                t.quiet = 0
            else
                t.placing = true
                t.turn = (t.placed % 2 == 0) and 3 - p or p
            end
            return t
        end
        b[m[1]][m[2]] = 0
        b[m[3]][m[4]] = p
        for _, q in ipairs(m.cap or {}) do b[q[1]][q[2]] = 0; n[3 - p] = n[3 - p] - 1; t.quiet = 0 end
        t.placing, t.placed, t.turn = false, s.placed, 3 - p
        return t
    end
    -- blocked: the side to move can't step. It passes (ktduel calls pass).
    local function pass(s)
        return { b = D.copy(s.b), n = { s.n[1], s.n[2] }, ply = s.ply + 1, quiet = s.quiet + 1, placing = false, placed = s.placed, turn = 3 - s.turn, passes = (s.passes or 0) + 1 }
    end
    local function over(s)
        if s.placing then return end
        if s.n[1] == 0 then return 2 end
        if s.n[2] == 0 then return 1 end
        -- nobody can move, or 50 moves without a capture: more pieces wins
        local stuck = #moves(s) == 0 and #moves({ b = s.b, turn = 3 - s.turn, placing = false }) == 0
        if stuck or s.quiet >= 50 then
            if s.n[1] == s.n[2] then return 0 end
            return s.n[1] > s.n[2] and 1 or 2
        end
    end
    local function eval(s)
        local v = (s.n[1] - s.n[2]) * 100
        if not s.placing then
            local a = #moves({ b = s.b, turn = 1, placing = false })
            local c = #moves({ b = s.b, turn = 2, placing = false })
            v = v + (a - c) * 3
        else
            -- placing: avoid edges next to enemy pieces, prefer the squares around the middle
            for r = 1, N do for c = 1, N do
                local x = s.b[r][c]
                if x ~= 0 then
                    local w = (math.abs(r - MID) + math.abs(c - MID) == 1) and 4 or 0
                    v = v + (x == 1 and w or -w)
                end
            end end
        end
        return v
    end
    local function newState() return { b = D.grid(N, N, 0), turn = 1, ply = 0, n = { 12, 12 }, placing = true, placed = 0, quiet = 0 } end
    -- ENGINE END
    local function geom(w, h)
        local cell = math.floor(math.min(w - 40, h - 40) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local COL = { K.rgb(0x2A, 0x2A, 0x30), K.rgb(0xF4, 0xF0, 0xE6) }
    D.run{
        app = "seega", title = "Seega", color = K.rgb(0xA0, 0x7A, 0x3A), on_close = on_close,
        names = { "Black", "White" }, ai = "ab", ai_time = { 0.3, 1, 2.5 }, ai_depth = { 1, 30, 30 }, noise = 40, pass = pass,
        order = function(s, m) return m.cap and #m.cap * 10 or 0 end,
        rules = "A 5×5 board, twelve pieces each.\n\nPlacing: taking turns, each player puts two pieces at a time on any empty square except the middle one, until the board is full except the middle.\n\nMoving: the player who didn't place last moves first. On your turn, step one piece one square up, down, left or right onto an empty square.\n\nCapturing: if your move traps an enemy piece between the piece you moved and another of yours, in a straight line, the enemy piece is taken. One move can take pieces in several directions. A piece on the middle square can't be taken, and moving in between two enemy pieces is safe.\n\nIf you can't move, you pass. Take every enemy piece to win; if neither side can move, or 50 moves go by with no capture, the side with more pieces wins.\n\nTap an empty square to place; when moving, tap your piece, then where it goes.",
        new = newState,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s)
            if s.placing then return string.format("placing: piece %d of 2 · %d of 24 down", s.placed % 2 + 1, s.placed) end
            return string.format("Black %d · White %d", s.n[1], s.n[2])
        end,
        result_text = function(s, r, ctx)
            local who = r == 0 and "Draw" or (ctx.mode() == 3 and (r == 1 and "Black wins" or "White wins") or (ctx.human(r) and "You win! ★" or "The computer wins"))
            return string.format("%s · Black %d – White %d", who, s.n[1], s.n[2])
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local cell, ox, oy = geom(w, h)
            K.fill(bb, x, y, w, h, K.rgb(0xE8, 0xD6, 0xA8))
            local dest = {}
            if ui.sel then for _, m in ipairs(moves(s)) do if not m.place and m[1] == ui.sel[1] and m[2] == ui.sel[2] then dest[m[3] * 16 + m[4]] = m.cap and 2 or 1 end end end
            local last = ui.last
            for r = 1, N do for c = 1, N do
                local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
                K.fill(bb, cx, cy, cell, cell, (r == MID and c == MID) and K.rgb(0xC8, 0xA8, 0x70) or K.rgb(0xDE, 0xC2, 0x88))
                K.border(bb, cx, cy, cell, cell, 3, K.rgb(0x8A, 0x6A, 0x3A))
                if r == MID and c == MID then K.drawText(bb, "✕", math.floor(cell * 0.3), cx, cy, cell, cell, K.rgb(0x8A, 0x6A, 0x3A)) end
                local v = s.b[r][c]
                local mid = math.floor(cell / 2)
                if last and not last.pass and ((last.place and last[1] == r and last[2] == c) or (not last.place and last[3] == r and last[4] == c)) then
                    K.rbox(bb, cx + 6, cy + 6, cell - 12, cell - 12, false, K.C.purple, 4, 8)
                end
                if v ~= 0 then
                    K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.36), K.BLACK)
                    K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.36) - 4, COL[v])
                    if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.44), K.C.yellow, 6) end
                end
                local d = dest[r * 16 + c]
                if d then K.circle(bb, cx + mid, cy + mid, math.floor(cell * (d == 2 and 0.16 or 0.11)), d == 2 and K.C.orange or K.C.green) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
            if not onBoard(r, c) then return end
            if s.placing then
                for _, m in ipairs(moves(s)) do if m[1] == r and m[2] == c then return m end end
                return
            end
            if s.b[r][c] == s.turn then
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then ui.sel = nil else ui.sel = { r, c } end
                return true
            end
            if ui.sel then
                for _, m in ipairs(moves(s)) do if m[1] == ui.sel[1] and m[2] == ui.sel[2] and m[3] == r and m[4] == c then ui.sel = nil return m end end
            end
            ui.sel = nil
            return true
        end,
    }
end
