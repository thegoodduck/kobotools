-- Makruk: Thai chess, with short-stepping queens and bishops, pawns on the third row that promote early. AI or 2 players
return function(on_close)
    local K = require("ktkit")
    -- ENGINE START
    local D = require("ktduel")
    local N = 8
    -- pieces: side * 10 + kind. Side 1 = White (bottom, moves first), 2 = Black (top). Row 1 is the top.
    local KHUN, MET, KHON, MA, RUEA, BIA, PMET = 1, 2, 3, 4, 5, 6, 7 -- PMET: a promoted pawn, moves as a Met
    local NAMES = { "Khun", "Met", "Khon", "Ma", "Ruea", "Bia", "Met" }
    local LETTER = { "K", "M", "S", "N", "R", "P", "M" }
    local GL_OUT = { "♔", "♕", "♗", "♘", "♖", "♙", "♕" }
    local GL_FILL = { "♚", "♛", "♝", "♞", "♜", "♟", "♛" }
    local VAL = { 10000, 180, 260, 320, 520, 100, 170 }
    local function side(v) return v and math.floor(v / 10) end
    local function kind(v) return v % 10 end
    local function fwd(s) return s == 1 and -1 or 1 end
    local function onBoard(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    local function promoRow(s) return s == 1 and 3 or 6 end
    local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
    local DIAG = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }
    local KNIGHT = { { -2, -1 }, { -2, 1 }, { 2, -1 }, { 2, 1 }, { -1, -2 }, { 1, -2 }, { -1, 2 }, { 1, 2 } }

    local function pieceMoves(b, r, c, out)
        local v = b[r][c]
        local s, k = side(v), kind(v)
        local function add(tr, tc, quiet)
            if not onBoard(tr, tc) then return end
            local t = b[tr][tc]
            if t and (side(t) == s or quiet) then return end
            local m = { r, c, tr, tc, cap = t and VAL[kind(t)] or nil }
            if k == BIA and tr == promoRow(s) then m.promo = true end
            out[#out + 1] = m
        end
        if k == KHUN then
            for _, d in ipairs(ORTH) do add(r + d[1], c + d[2]) end
            for _, d in ipairs(DIAG) do add(r + d[1], c + d[2]) end
        elseif k == MET or k == PMET then
            for _, d in ipairs(DIAG) do add(r + d[1], c + d[2]) end
        elseif k == KHON then
            for _, d in ipairs(DIAG) do add(r + d[1], c + d[2]) end
            add(r + fwd(s), c)
        elseif k == MA then
            for _, d in ipairs(KNIGHT) do add(r + d[1], c + d[2]) end
        elseif k == RUEA then
            for _, d in ipairs(ORTH) do
                local tr, tc = r + d[1], c + d[2]
                while onBoard(tr, tc) do
                    local t = b[tr][tc]
                    add(tr, tc)
                    if t then break end
                    tr, tc = tr + d[1], tc + d[2]
                end
            end
        elseif k == BIA then
            local f = fwd(s)
            add(r + f, c, true)
            for _, dc in ipairs({ -1, 1 }) do
                local tr, tc = r + f, c + dc
                if onBoard(tr, tc) and b[tr][tc] then add(tr, tc) end
            end
        end
        return out
    end

    local function at(b, r, c, by, k1, k2)
        if not onBoard(r, c) then return false end
        local t = b[r][c]
        if not t or side(t) ~= by then return false end
        local k = kind(t)
        return k == k1 or k == k2
    end
    -- is square r, c attacked by side `by`?
    local function attacked(b, r, c, by)
        for _, d in ipairs(ORTH) do
            if at(b, r + d[1], c + d[2], by, KHUN) then return true end
            local tr, tc = r + d[1], c + d[2]
            while onBoard(tr, tc) do
                local t = b[tr][tc]
                if t then
                    if side(t) == by and kind(t) == RUEA then return true end
                    break
                end
                tr, tc = tr + d[1], tc + d[2]
            end
        end
        for _, d in ipairs(DIAG) do
            -- Khun, Met and Khon all take one step diagonally, any direction
            local tr, tc = r + d[1], c + d[2]
            if onBoard(tr, tc) then
                local t = b[tr][tc]
                if t and side(t) == by then
                    local k = kind(t)
                    if k == KHUN or k == MET or k == PMET or k == KHON then return true end
                end
            end
        end
        for _, d in ipairs(KNIGHT) do if at(b, r + d[1], c + d[2], by, MA) then return true end end
        local f = fwd(by)
        -- a Khon also steps straight forward; a Bia captures one square diagonally forward
        if at(b, r - f, c, by, KHON) then return true end
        if at(b, r - f, c - 1, by, BIA) or at(b, r - f, c + 1, by, BIA) then return true end
        return false
    end
    local function kingPos(b, s)
        for r = 1, N do for c = 1, N do if b[r][c] == s * 10 + KHUN then return r, c end end end
    end
    local function inCheck(b, s)
        local r, c = kingPos(b, s)
        return not r or attacked(b, r, c, 3 - s)
    end
    local function legalFrom(b, r, c)
        local s = side(b[r][c])
        local out = {}
        for _, m in ipairs(pieceMoves(b, r, c, {})) do
            local from, to = b[m[1]][m[2]], b[m[3]][m[4]]
            b[m[3]][m[4]], b[m[1]][m[2]] = from, nil
            local bad = inCheck(b, s)
            b[m[1]][m[2]], b[m[3]][m[4]] = from, to
            if not bad then out[#out + 1] = m end
        end
        return out
    end
    local cache = setmetatable({}, { __mode = "k" })
    local function moves(s)
        local ms = cache[s]
        if ms then return ms end
        ms = {}
        for r = 1, N do for c = 1, N do
            local v = s.b[r][c]
            if v and side(v) == s.turn then for _, m in ipairs(legalFrom(s.b, r, c)) do ms[#ms + 1] = m end end
        end end
        cache[s] = ms
        return ms
    end
    local function play(s, m)
        local b = D.copy(s.b)
        local v = b[m[1]][m[2]]
        local pawn = kind(v) == BIA
        if m.promo then v = side(v) * 10 + PMET end
        b[m[3]][m[4]] = v; b[m[1]][m[2]] = nil
        return { b = b, turn = 3 - s.turn, ply = s.ply + 1, quiet = (m.cap or pawn) and 0 or (s.quiet or 0) + 1 }
    end
    -- draws: stalemate, bare kings, no capture or pawn move for 64 moves each (a simple form of the counting rule)
    local function over(s)
        if (s.quiet or 0) >= 128 or s.ply >= 400 then return 0 end
        local others = 0
        for r = 1, N do for c = 1, N do local v = s.b[r][c] if v and kind(v) ~= KHUN then others = others + 1 end end end
        if others == 0 then return 0 end
        if #moves(s) == 0 and not inCheck(s.b, s.turn) then return 0 end
    end
    local CENTER = { 0, 1, 2, 3, 3, 2, 1, 0 }
    local function eval(s)
        local e = 0
        for r = 1, N do for c = 1, N do
            local v = s.b[r][c]
            if v then
                local p, k = side(v), kind(v)
                local x = VAL[k]
                if k == MA or k == KHON or k == MET or k == PMET then x = x + (CENTER[r] + CENTER[c]) * 5
                elseif k == BIA then
                    local adv = p == 1 and (6 - r) or (r - 3)
                    x = x + adv * 12 + CENTER[c] * 3
                elseif k == RUEA then
                    -- open files
                    local open = true
                    for rr = 1, N do local t = s.b[rr][c] if t and kind(t) == BIA and side(t) == p then open = false break end end
                    if open then x = x + 20 end
                elseif k == KHUN and s.ply < 60 then
                    x = x - CENTER[r] * 6
                end
                e = e + (p == 1 and x or -x)
            end
        end end
        return e
    end
    local function setup()
        local b = D.grid(N, N, nil)
        local white = { RUEA, MA, KHON, KHUN, MET, KHON, MA, RUEA }
        local black = { RUEA, MA, KHON, MET, KHUN, KHON, MA, RUEA }
        for c = 1, N do
            b[8][c] = 10 + white[c]; b[1][c] = 20 + black[c]
            b[6][c] = 10 + BIA; b[3][c] = 20 + BIA
        end
        return b
    end
    local function newState() return { b = setup(), turn = 1, ply = 0, quiet = 0 } end
    -- ENGINE END

    local glyphs
    local function hasGlyphs()
        if glyphs ~= nil then return glyphs end
        local ok, res = pcall(function()
            local Font = require("ui/font")
            local face = Font:getFace("cfont", 60)
            if face.ftsize:hasGlyph(0x265A) and face.ftsize:hasGlyph(0x2654) then return true end
            for _, font in pairs(Font.fallbacks) do
                local fb = Font:getFace(font, face.orig_size)
                if fb and fb.ftsize:hasGlyph(0x265A) and fb.ftsize:hasGlyph(0x2654) then return true end
            end
            return false
        end)
        glyphs = ok and res or false
        return glyphs
    end
    local function geom(w, h)
        local cell = math.floor(math.min((w - 10) / N, (h - 10) / N))
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local LIGHT, DARK = K.rgb(0xF3, 0xE2, 0xBF), K.rgb(0xB5, 0x83, 0x52)
    local CREAM = K.rgb(0xFB, 0xF4, 0xE4)
    local INK = K.rgb(0x22, 0x22, 0x2A)
    D.run{
        app = "makruk", title = "Makruk", color = K.rgb(0xA0, 0x5A, 0x2C), on_close = on_close, square = true,
        names = { "White", "Black" }, ai = "ab", ai_time = { 0.4, 1.5, 4 }, ai_depth = { 2, 30, 30 }, noise = 40,
        options = { { key = "look", label = "Pieces", choices = { "Chess symbols", "Letters" }, values = { "sym", "abc" }, default = 1 } },
        order = function(s, m) return (m.cap or 0) + (m.promo and 150 or 0) end,
        rules = "Thai chess. Checkmate the enemy Khun (king) to win. White moves first. A player who can't move but isn't in check (stalemate) draws.\n\n• Khun ♔ (K): one step any direction, like a chess king.\n• Met ♕ (M): ONE step diagonally — much weaker than a chess queen.\n• Khon ♗ (S): one step diagonally, or one step straight forward (five directions).\n• Ma ♘ (N): jumps like a chess knight.\n• Ruea ♖ (R): any distance along a row or column, like a rook.\n• Bia ♙ (P): one step forward, captures one step diagonally forward. Pawns start on the third row, never move two steps, and turn into a Met as soon as they reach the sixth row (the enemy pawns' starting row).\n\nNo castling, no en passant. The two Khuns start on different files (d1 and e8).\n\nThe game is drawn when only the kings are left, or after 64 moves by each side without a capture or a pawn move (a simple form of the Thai counting rule).\n\nTap a piece, then tap where it goes.",
        new = newState,
        moves = moves, play = play, over = over, eval = eval,
        result_text = function(s, r) if r == 0 then return "Draw" end end,
        status = function(s) if inCheck(s.b, s.turn) then return "Check!" end end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cell, ox, oy = geom(w, h)
            K.fill(bb, x, y, w, h, K.WHITE)
            local sym = ctx.opt.look ~= "abc" and hasGlyphs()
            local legal = {}
            if ui.sel then for _, m in ipairs(legalFrom(s.b, ui.sel[1], ui.sel[2])) do legal[m[3] * 16 + m[4]] = m.cap and true or false end end
            -- Makruk boards are traditionally one colour; light lines keep the squares readable
            for r = 1, N do for c = 1, N do
                local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
                K.fill(bb, cx, cy, cell, cell, (r + c) % 2 == 0 and LIGHT or DARK)
                local m = ui.last
                if m and not m.pass and ((m[1] == r and m[2] == c) or (m[3] == r and m[4] == c)) then
                    K.rbox(bb, cx + 3, cy + 3, cell - 6, cell - 6, false, K.C.purple, 5, 4)
                end
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.fill(bb, cx, cy, cell, cell, K.C.yellow) end
                local v = s.b[r][c]
                local mx, my = cx + math.floor(cell / 2), cy + math.floor(cell / 2)
                if v then
                    local p, k = side(v), kind(v)
                    if k == KHUN and inCheck(s.b, p) then K.circle(bb, mx, my, math.floor(cell * 0.47), K.C.red) end
                    if sym then
                        local px = math.floor(cell * 0.82)
                        if p == 1 then
                            K.drawText(bb, GL_FILL[k], px, cx, cy + 2, cell, cell, K.WHITE)
                            K.drawText(bb, GL_OUT[k], px, cx, cy + 2, cell, cell, INK)
                        else
                            K.drawText(bb, GL_FILL[k], px, cx, cy + 2, cell, cell, INK)
                        end
                    else
                        local rad = math.floor(cell * 0.4)
                        K.circle(bb, mx, my, rad, p == 1 and CREAM or INK)
                        K.circle(bb, mx, my, rad, INK, 4)
                        K.drawText(bb, LETTER[k], math.floor(cell * 0.45), mx - rad, my - rad, 2 * rad, 2 * rad, p == 1 and INK or K.WHITE, true)
                    end
                    -- a promoted pawn: small dot under it
                    if k == PMET then K.circle(bb, cx + cell - 14, cy + cell - 14, 8, K.C.orange) end
                end
                local l = legal[r * 16 + c]
                if l ~= nil then
                    if l then D.mark(K, bb, mx, my, math.floor(cell * 0.46), K.C.orange) else D.dot(K, bb, mx, my, math.floor(cell * 0.14), K.C.green) end
                end
            end end
            -- file letters and rank numbers
            for i = 1, N do
                local fx = x + ox + (i - 1) * cell
                K.drawText(bb, string.char(96 + i), 18, fx + cell - 18, y + oy + N * cell - 24, 16, 22, (8 + i) % 2 == 0 and DARK or LIGHT)
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local c = math.floor((tx - ox) / cell) + 1
            local r = math.floor((ty - oy) / cell) + 1
            if not onBoard(r, c) then return end
            if ui.sel then
                for _, m in ipairs(legalFrom(s.b, ui.sel[1], ui.sel[2])) do
                    if m[3] == r and m[4] == c then return m end
                end
            end
            local v = s.b[r][c]
            if v and side(v) == s.turn then ui.sel = { r, c } return true end
            ui.sel = nil
            return true
        end,
    }
end
