-- Tablut: Lapland Viking chess on 9×9: the Swedes get their king to the board's edge, the Muscovites try to trap him. AI or 2 players
return function(on_close)
    local K = require("ktkit")
    -- ENGINE START
    local D = require("ktduel")
    local N, MID = 9, 5
    -- squares: nil empty, 1 attacker (Muscovite, player 1, moves first), 2 defender (Swede, player 2), 3 king (player 2)
    local ATT, DEF, KING = 1, 2, 3
    local function owner(v) return v and (v == ATT and 1 or 2) end
    local function onBoard(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    local function isThrone(r, c) return r == MID and c == MID end
    local function isEdge(r, c) return r == 1 or r == N or c == 1 or c == N end
    local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }

    local function setup()
        local b = D.grid(N, N, nil)
        b[MID][MID] = KING
        for i = 1, 2 do
            b[MID - i][MID], b[MID + i][MID], b[MID][MID - i], b[MID][MID + i] = DEF, DEF, DEF, DEF
        end
        for _, c in ipairs({ 4, 5, 6 }) do b[1][c], b[N][c], b[c][1], b[c][N] = ATT, ATT, ATT, ATT end
        b[2][MID], b[N - 1][MID], b[MID][2], b[MID][N - 1] = ATT, ATT, ATT, ATT
        return b
    end

    -- enemy pieces taken by player p moving to tr, tc (the king never helps capture: keeps the rules simple)
    local function captures(b, tr, tc, p)
        local caps = {}
        for _, d in ipairs(ORTH) do
            local r1, c1 = tr + d[1], tc + d[2]
            if onBoard(r1, c1) then
                local v = b[r1][c1]
                if v and owner(v) ~= p then
                    if v == KING then
                        -- on or beside the throne: attackers on all four sides (the throne counts as one);
                        -- elsewhere two attackers on opposite sides take him
                        local nearThrone = math.abs(r1 - MID) + math.abs(c1 - MID) <= 1
                        if nearThrone then
                            local n = 0
                            for _, e in ipairs(ORTH) do
                                local r2, c2 = r1 + e[1], c1 + e[2]
                                if onBoard(r2, c2) and (b[r2][c2] == ATT or isThrone(r2, c2)) then n = n + 1 end
                            end
                            if n == 4 then caps[#caps + 1] = { r1, c1 } end
                        else
                            local r2, c2 = r1 + d[1], c1 + d[2]
                            if onBoard(r2, c2) and b[r2][c2] == ATT then caps[#caps + 1] = { r1, c1 } end
                        end
                    else
                        local r2, c2 = r1 + d[1], c1 + d[2]
                        if onBoard(r2, c2) then
                            local w = b[r2][c2]
                            local friend = w and owner(w) == p and not (w == KING)
                            if friend or (not w and isThrone(r2, c2)) then caps[#caps + 1] = { r1, c1 } end
                        end
                    end
                end
            end
        end
        return caps
    end

    local function pieceMoves(b, r, c, out)
        local v = b[r][c]
        for _, d in ipairs(ORTH) do
            local tr, tc = r + d[1], c + d[2]
            while onBoard(tr, tc) and not b[tr][tc] do
                if not isThrone(tr, tc) or v == KING then
                    -- mark captures so the search looks at them first
                    b[tr][tc], b[r][c] = v, nil
                    local caps = captures(b, tr, tc, owner(v))
                    b[r][c], b[tr][tc] = v, nil
                    out[#out + 1] = { r, c, tr, tc, cap = #caps > 0 and #caps or nil, esc = v == KING and isEdge(tr, tc) or nil }
                end
                tr, tc = tr + d[1], tc + d[2]
            end
        end
        return out
    end
    local function moves(s)
        local out = {}
        for r = 1, N do for c = 1, N do
            local v = s.b[r][c]
            if v and owner(v) == s.turn then pieceMoves(s.b, r, c, out) end
        end end
        return out
    end
    local function kingAt(b) for r = 1, N do for c = 1, N do if b[r][c] == KING then return r, c end end end end
    local function play(s, m)
        local b = D.copy(s.b)
        local v = b[m[1]][m[2]]
        b[m[3]][m[4]], b[m[1]][m[2]] = v, nil
        for _, q in ipairs(captures(b, m[3], m[4], owner(v))) do b[q[1]][q[2]] = nil end
        return { b = b, turn = 3 - s.turn, ply = s.ply + 1 }
    end
    local function over(s)
        local kr, kc = kingAt(s.b)
        if not kr then return 1 end
        if isEdge(kr, kc) then return 2 end
        if s.ply >= 300 then return 0 end
    end
    -- open lines from the king to the edge: one is a threat, two can't both be blocked
    local function kingLines(b, kr, kc)
        local n = 0
        for _, d in ipairs(ORTH) do
            local r, c = kr + d[1], kc + d[2]
            local clear = true
            while onBoard(r, c) do
                if b[r][c] then clear = false break end
                r, c = r + d[1], c + d[2]
            end
            if clear then n = n + 1 end
        end
        return n
    end
    local function eval(s)
        local b = s.b
        local kr, kc = kingAt(b)
        if not kr then return 100000 end
        if isEdge(kr, kc) then return -100000 end
        local a, d = 0, 0
        for r = 1, N do for c = 1, N do
            local v = b[r][c]
            if v == ATT then a = a + 1 elseif v == DEF then d = d + 1 end
        end end
        -- + is good for the attackers (player 1)
        local e = a * 100 - d * 160
        local lines = kingLines(b, kr, kc)
        if lines >= 2 then e = e - (s.turn == 2 and 5000 or 3000)
        elseif lines == 1 then e = e - (s.turn == 2 and 5000 or 400) end
        local edge = math.min(kr - 1, N - kr, kc - 1, N - kc)
        e = e + edge * 40
        for _, o in ipairs(ORTH) do
            local r, c = kr + o[1], kc + o[2]
            if onBoard(r, c) and b[r][c] == ATT then e = e + 60 end
        end
        -- attackers guarding the edges near the corners
        for _, q in ipairs({ { 2, 3 }, { 3, 2 }, { 2, 7 }, { 3, 8 }, { 7, 2 }, { 8, 3 }, { 7, 8 }, { 8, 7 } }) do
            if b[q[1]][q[2]] == ATT then e = e + 25 end
        end
        return e
    end
    local function newState() return { b = setup(), turn = 1, ply = 0 } end
    -- ENGINE END

    local function geom(w, h)
        local cell = math.floor(math.min((w - 10) / N, (h - 10) / N))
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local BOARD, LINE = K.rgb(0xEE, 0xDC, 0xB4), K.rgb(0x8A, 0x6A, 0x3A)
    local SPECIAL = K.rgb(0xD6, 0xB8, 0x80)
    local DARKP, LIGHTP = K.rgb(0x2A, 0x2A, 0x30), K.rgb(0xFF, 0xFF, 0xFF)
    D.run{
        app = "tablut", title = "Tablut", color = K.rgb(0x5D, 0x4A, 0x8C), on_close = on_close, square = true,
        names = { "Muscovites", "Swedes" }, ai = "ab", ai_time = { 0.5, 1.5, 4 }, ai_depth = { 2, 30, 30 }, noise = 40,
        order = function(s, m) return (m.esc and 1000 or 0) + (m.cap or 0) * 100 end,
        rules = "Lapland Viking chess, 9×9.\n\nThe Swedes (white, with the king ♚ in the middle) win when the king reaches any square on the edge of the board. The Muscovites (black, 16 pieces at the edges) win by capturing the king. The Muscovites move first.\n\nEvery piece moves like a chess rook: any distance in a straight line, without jumping. Only the king may stop on the throne (the centre square); others may pass over it when it is empty.\n\nCapture by sandwiching: an enemy piece is taken when you move a piece so that it lies between two of yours in a row or column. The empty throne counts as one of yours. Moving between two enemies yourself is safe. The king doesn't take part in captures.\n\nThe king is captured by Muscovites on all four sides — on the throne, or next to it where the throne counts as the fourth. Anywhere else two Muscovites on opposite sides are enough.\n\nThe game is a draw after 300 moves. A player who can't move loses.",
        new = newState,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s)
            local kr, kc = kingAt(s.b)
            if kr and kingLines(s.b, kr, kc) > 0 then return "The king sees the edge!" end
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local cell, ox, oy = geom(w, h)
            K.fill(bb, x, y, w, h, K.WHITE)
            K.fill(bb, x + ox, y + oy, cell * N, cell * N, BOARD)
            local legal = {}
            if ui.sel then
                local out = pieceMoves(s.b, ui.sel[1], ui.sel[2], {})
                for _, m in ipairs(out) do legal[m[3] * 16 + m[4]] = m end
            end
            for r = 1, N do for c = 1, N do
                local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
                if isThrone(r, c) or isEdge(r, c) then K.fill(bb, cx, cy, cell, cell, SPECIAL) end
                if isThrone(r, c) then
                    K.line(bb, cx + 8, cy + 8, cx + cell - 8, cy + cell - 8, 3, LINE)
                    K.line(bb, cx + cell - 8, cy + 8, cx + 8, cy + cell - 8, 3, LINE)
                end
                local m = ui.last
                if m and not m.pass and ((m[1] == r and m[2] == c) or (m[3] == r and m[4] == c)) then
                    K.rbox(bb, cx + 3, cy + 3, cell - 6, cell - 6, false, K.C.purple, 5, 4)
                end
            end end
            for i = 0, N do
                K.fill(bb, x + ox + i * cell - 1, y + oy, 2, N * cell, LINE)
                K.fill(bb, x + ox, y + oy + i * cell - 1, N * cell, 2, LINE)
            end
            local rad = math.floor(cell * 0.38)
            for r = 1, N do for c = 1, N do
                local mx, my = x + ox + (c - 1) * cell + math.floor(cell / 2), y + oy + (r - 1) * cell + math.floor(cell / 2)
                local v = s.b[r][c]
                if v then
                    if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.circle(bb, mx, my, rad + 7, K.C.yellow) end
                    K.circle(bb, mx + 2, my + 3, rad, K.rgb(0x90, 0x78, 0x50))
                    if v == ATT then
                        K.circle(bb, mx, my, rad, DARKP)
                    else
                        K.circle(bb, mx, my, rad, LIGHTP)
                        K.circle(bb, mx, my, rad, DARKP, 4)
                        if v == KING then K.drawText(bb, "♚", math.floor(cell * 0.55), mx - rad, my - rad, 2 * rad, 2 * rad, K.C.red) end
                    end
                end
                local l = legal[r * 16 + c]
                if l then
                    if l.cap or l.esc then D.mark(K, bb, mx, my, math.floor(cell * 0.3), l.esc and K.C.green or K.C.orange)
                    else D.dot(K, bb, mx, my, math.floor(cell * 0.12), K.C.green) end
                end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local c = math.floor((tx - ox) / cell) + 1
            local r = math.floor((ty - oy) / cell) + 1
            if not onBoard(r, c) then return end
            if ui.sel then
                for _, m in ipairs(pieceMoves(s.b, ui.sel[1], ui.sel[2], {})) do
                    if m[3] == r and m[4] == c then return m end
                end
            end
            local v = s.b[r][c]
            if v and owner(v) == s.turn then ui.sel = { r, c } return true end
            ui.sel = nil
            return true
        end,
    }
end
