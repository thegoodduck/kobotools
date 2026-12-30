-- Shogi: Japanese chess: captured pieces change sides and can be dropped back in, promotion near the far side. AI or 2 players
return function(on_close)
    local K = require("ktkit")
    -- ENGINE START
    local D = require("ktduel")
    local N = 9
    -- piece = side * 20 + kind. Kinds: 1 King, 2 Rook, 3 Bishop, 4 Gold, 5 Silver, 6 Knight, 7 Lance,
    -- 8 Pawn; promoted = kind + 8 (10 Dragon, 11 Horse, 13..16 move like Gold).
    -- Side 1 (Sente, moves first) sits at the bottom and moves up (row - 1).
    local KING, ROOK, BISHOP, GOLD, SILVER, KNIGHT, LANCE, PAWN = 1, 2, 3, 4, 5, 6, 7, 8
    local function side(v) return math.floor(v / 20) end
    local function kind(v) return v % 20 end
    local function base(k) return k > 8 and k - 8 or k end
    local ZH = { "玉", "飛", "角", "金", "銀", "桂", "香", "歩", nil, "龍", "馬", nil, "全", "圭", "杏", "と" }
    local EN = { "K", "R", "B", "G", "S", "N", "L", "P", nil, "+R", "+B", nil, "+S", "+N", "+L", "+P" }
    local VAL = { 0, 1000, 800, 550, 500, 350, 300, 100, 0, 1250, 1050, 0, 550, 550, 550, 550 }
    local HANDVAL = { 0, 1100, 900, 600, 550, 380, 330, 115 }
    local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
    local DIAG = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }
    local ALL8 = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
    local GOLDS = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, 0 } }
    -- steps and slides as seen by Sente (forward = row - 1); Gote's are mirrored
    local STEP = { [KING] = ALL8, [GOLD] = GOLDS, [SILVER] = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 1, -1 }, { 1, 1 } },
        [PAWN] = { { -1, 0 } }, [10] = DIAG, [11] = ORTH, [13] = GOLDS, [14] = GOLDS, [15] = GOLDS, [16] = GOLDS }
    local SLIDE = { [ROOK] = ORTH, [BISHOP] = DIAG, [LANCE] = { { -1, 0 } }, [10] = ORTH, [11] = DIAG }
    local function set(list) local t = {} for _, d in ipairs(list or {}) do t[(d[1] + 2) * 5 + d[2] + 2] = true end return t end
    local STEPSET, SLIDESET = {}, {}
    for k = 1, 16 do STEPSET[k] = set(STEP[k]); SLIDESET[k] = set(SLIDE[k]) end
    local function onBoard(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    local function zone(s, r) return s == 1 and r <= 3 or s == 2 and r >= 7 end
    local function deadEnd(s, k, r) -- squares a piece could never leave
        if k == PAWN or k == LANCE then return s == 1 and r == 1 or s == 2 and r == 9 end
        if k == KNIGHT then return s == 1 and r <= 2 or s == 2 and r >= 8 end
        return false
    end

    -- is square r, c attacked by side `by`?
    local function attacked(b, r, c, by)
        local sg = by == 1 and 1 or -1
        for _, d in ipairs(ALL8) do
            local tr, tc, dist = r + d[1], c + d[2], 1
            while onBoard(tr, tc) do
                local t = b[tr][tc]
                if t then
                    if side(t) == by then
                        local k = kind(t)
                        local key = (-d[1] * sg + 2) * 5 - d[2] + 2 -- direction from t to the square, Sente's view
                        if (dist == 1 and STEPSET[k][key]) or SLIDESET[k][key] then return true end
                    end
                    break
                end
                tr, tc, dist = tr + d[1], tc + d[2], dist + 1
            end
        end
        local nr = r + 2 * sg -- a knight two rows "behind" the square, from by's side
        if onBoard(nr, 1) then
            for _, dc in ipairs({ -1, 1 }) do
                local t = onBoard(nr, c + dc) and b[nr][c + dc]
                if t and t == by * 20 + KNIGHT then return true end
            end
        end
        return false
    end
    local function kingPos(b, s)
        local kv = s * 20 + KING
        for r = 1, N do for c = 1, N do if b[r][c] == kv then return r, c end end end
    end
    local function inCheck(b, s)
        local r, c = kingPos(b, s)
        return r and attacked(b, r, c, 3 - s)
    end

    local moves -- forward
    local function play(s, m)
        local b = D.copy(s.b)
        local hand = { D.copy1(s.hand[1]), D.copy1(s.hand[2]) }
        local p = s.turn
        if m.drop then
            b[m[3]][m[4]] = p * 20 + m.drop
            hand[p][m.drop] = hand[p][m.drop] - 1
        else
            local v, t = b[m[1]][m[2]], b[m[3]][m[4]]
            if t then local k = base(kind(t)) hand[p][k] = hand[p][k] + 1 end
            b[m[1]][m[2]] = nil
            b[m[3]][m[4]] = m.pro and v + 8 or v
        end
        return { b = b, hand = hand, turn = 3 - p, ply = s.ply + 1 }
    end
    -- all legal moves for s.turn; stopAt1 = only tell whether there is one
    moves = function(s, stopAt1)
        local b, p = s.b, s.turn
        local sg = p == 1 and 1 or -1
        local out = {}
        local kr, kc = kingPos(b, p)
        local checked = kr and attacked(b, kr, kc, 3 - p)
        local function try(m, isKing)
            local from, to = b[m[1]][m[2]], b[m[3]][m[4]]
            b[m[3]][m[4]], b[m[1]][m[2]] = from, nil
            local bad = kr and (isKing and attacked(b, m[3], m[4], 3 - p) or (not isKing and attacked(b, kr, kc, 3 - p)))
            b[m[1]][m[2]], b[m[3]][m[4]] = from, to
            if not bad then out[#out + 1] = m end
        end
        for r = 1, N do for c = 1, N do
            local v = b[r][c]
            if v and side(v) == p then
                local k = kind(v)
                local promotable = k >= ROOK and k <= PAWN and k ~= GOLD
                local function add(tr, tc)
                    local t = b[tr][tc]
                    if t and side(t) == p then return false end
                    local cap = t and VAL[kind(t)] or nil
                    if promotable and (zone(p, r) or zone(p, tr)) then try({ r, c, tr, tc, pro = true, cap = cap }) end
                    if not (promotable and deadEnd(p, k, tr)) then try({ r, c, tr, tc, cap = cap }, k == KING) end
                    return not t
                end
                for _, d in ipairs(STEP[k] or {}) do
                    local tr, tc = r + d[1] * sg, c + d[2]
                    if onBoard(tr, tc) then add(tr, tc) end
                end
                for _, d in ipairs(SLIDE[k] or {}) do
                    local tr, tc = r + d[1] * sg, c + d[2]
                    while onBoard(tr, tc) and add(tr, tc) do tr, tc = tr + d[1] * sg, tc + d[2] end
                end
                if k == KNIGHT then
                    local tr = r - 2 * sg
                    for _, dc in ipairs({ -1, 1 }) do if onBoard(tr, c + dc) then add(tr, c + dc) end end
                end
                if stopAt1 and #out > 0 then return out end
            end
        end end
        -- drops
        local hand = s.hand[p]
        local pawnFile = {}
        for c = 1, N do for r = 1, N do if b[r][c] == p * 20 + PAWN then pawnFile[c] = true break end end end
        local okr, okc = kingPos(b, 3 - p)
        for k = ROOK, PAWN do
            if hand[k] > 0 then
                for r = 1, N do
                    if not deadEnd(p, k, r) then
                        for c = 1, N do
                            if not b[r][c] and not (k == PAWN and pawnFile[c]) then
                                local m = { 0, 0, r, c, drop = k }
                                local ok = true
                                if checked then -- a drop only matters for our own king when it blocks a check
                                    b[r][c] = p * 20 + k
                                    ok = not attacked(b, kr, kc, 3 - p)
                                    b[r][c] = nil
                                end
                                if ok and k == PAWN and okr == r - sg and okc == c then
                                    -- no checkmate by dropping a pawn (uchifuzume)
                                    ok = #moves(play(s, m), true) > 0
                                end
                                if ok then out[#out + 1] = m; if stopAt1 then return out end end
                            end
                        end
                    end
                end
            end
        end
        return out
    end
    local function eval(s)
        local e = 0
        local b = s.b
        local kp = {}
        for p = 1, 2 do local r, c = kingPos(b, p) kp[p] = r and { r, c } or { 5, 5 } end
        for r = 1, N do for c = 1, N do
            local v = b[r][c]
            if v then
                local p, k = side(v), kind(v)
                local x = VAL[k]
                local own, foe = kp[p], kp[3 - p]
                if k == GOLD or k == SILVER or k >= 13 then
                    if math.abs(own[1] - r) <= 2 and math.abs(own[2] - c) <= 2 then x = x + 30 end -- guards
                end
                if k ~= KING and math.abs(foe[1] - r) <= 2 and math.abs(foe[2] - c) <= 2 then x = x + 25 end -- attackers
                if k == PAWN then x = x + (p == 1 and (7 - r) or (r - 3)) * 4 end
                e = e + (p == 1 and x or -x)
            end
        end end
        for p = 1, 2 do
            local h = 0
            for k = ROOK, PAWN do h = h + s.hand[p][k] * HANDVAL[k] end
            e = e + (p == 1 and h or -h)
        end
        return e
    end
    local function setup()
        local b = D.grid(N, N, nil)
        local back = { LANCE, KNIGHT, SILVER, GOLD, KING, GOLD, SILVER, KNIGHT, LANCE }
        for c = 1, N do b[1][c] = 40 + back[c]; b[9][c] = 20 + back[c]; b[3][c] = 40 + PAWN; b[7][c] = 20 + PAWN end
        b[2][2], b[2][8] = 40 + ROOK, 40 + BISHOP -- Gote: rook on Sente's left as seen from Gote's side
        b[8][2], b[8][8] = 20 + BISHOP, 20 + ROOK
        return b
    end
    local function emptyHand() return { 0, 0, 0, 0, 0, 0, 0, 0 } end
    local function newState() return { b = setup(), hand = { emptyHand(), emptyHand() }, turn = 1, ply = 0 } end
    local function over(s) if s.ply >= 400 then return 0 end end
    -- ENGINE END

    -- layout: Gote's hand above the board, Sente's below
    local function geom(w, h)
        local hh = 100
        local cell = math.floor(math.min(w / N, (h - 2 * hh - 16) / N))
        local ox = math.floor((w - cell * N) / 2)
        local oy = hh + 8 + math.floor((h - 2 * hh - 16 - cell * N) / 2)
        return cell, ox, oy, hh
    end
    local function handSlot(w, h, p, k) -- rectangle of hand piece k (2..8) of side p
        local cell, ox, _, hh = geom(w, h)
        local t = hh - 12
        local gap = math.floor((cell * N - 7 * t) / 6)
        local x = ox + (k - 2) * (t + gap)
        local y = p == 2 and 6 or h - hh + 6
        return x, y, t, t
    end
    local WOOD, LINE = K.rgb(0xF2, 0xD4, 0x92), K.rgb(0x50, 0x38, 0x18)
    local CREAM, DARK = K.rgb(0xFC, 0xF3, 0xDF), K.rgb(0x3A, 0x3A, 0x44)
    local function drawPiece(bb, cx, cy, sz, p, k, zh, hi)
        local up = p == 1 and 1 or -1
        local half = sz / 2
        local function pts(f)
            local s2 = half * f
            local top = cy - up * s2
            local bot = cy + up * s2 * 0.92
            return { cx, top, cx + s2 * 0.74, top + up * s2 * 0.42, cx + s2 * 0.88, bot, cx - s2 * 0.88, bot, cx - s2 * 0.74, top + up * s2 * 0.42 }
        end
        K.poly(bb, pts(1), hi or LINE)
        K.poly(bb, pts(hi and 0.84 or 0.93), p == 1 and CREAM or DARK)
        local col = k > 8 and (p == 1 and K.C.red or K.rgb(0xFF, 0x9A, 0x9A)) or (p == 1 and K.BLACK or K.WHITE)
        local label = zh and (k == KING and (p == 1 and "玉" or "王") or ZH[k]) or EN[k]
        local px = math.floor(sz * ((zh or #label == 1) and 0.5 or 0.4))
        K.drawText(bb, label, px, math.floor(cx - half), math.floor(cy - half + up * sz * 0.06), math.floor(sz), math.floor(sz), col, true)
    end
    local function legalFor(s, sel)
        local out = {}
        if not sel then return out end
        for _, m in ipairs(moves(s)) do
            if (sel.drop and m.drop == sel.drop) or (not sel.drop and not m.drop and m[1] == sel[1] and m[2] == sel[2]) then out[#out + 1] = m end
        end
        return out
    end

    D.run{
        app = "shogi", title = "Shogi", color = K.rgb(0x9A, 0x5B, 0x1E), on_close = on_close, square = false,
        names = { "Sente ▲", "Gote ▽" }, ai = "ab", ai_time = { 0.5, 2, 5 }, ai_depth = { 1, 30, 30 }, noise = 80,
        options = { { key = "labels", label = "Pieces", choices = { "Kanji", "Letters (K R B G S N L P)" }, values = { "zh", "en" }, default = 1 } },
        order = function(s, m) return (m.cap or 0) + (m.pro and 300 or 0) - (m.drop and 50 or 0) end,
        rules = "Checkmate the enemy king. A player with no legal move loses. Sente (▲, pointing up, bottom) moves first.\n\n"
            .. "• King 玉/王 (K): one step any way.\n• Rook 飛 (R): any distance along a row or column.\n• Bishop 角 (B): any distance diagonally.\n"
            .. "• Gold 金 (G): one step, but not diagonally backwards.\n• Silver 銀 (S): one step diagonally, or straight forward.\n"
            .. "• Knight 桂 (N): jumps two forward and one sideways, only forwards.\n• Lance 香 (L): any distance straight forward.\n• Pawn 歩 (P): one step forward (and captures that way).\n\n"
            .. "Promotion: the three far rows are the promotion zone. A piece that moves into, inside or out of it may promote (you'll be asked); "
            .. "a pawn, lance or knight that could never move again must. Promoted rook 龍 also steps diagonally, promoted bishop 馬 also steps straight; "
            .. "promoted silver, knight, lance and pawn (red labels) move like a gold.\n\n"
            .. "Drops: a captured piece joins your hand (unpromoted). Instead of moving, tap it in your hand and drop it on any empty square. "
            .. "Not allowed: two unpromoted pawns of yours in one column, a pawn drop that checkmates at once, or a drop where the piece could never move.",
        new = newState,
        moves = function(s) return moves(s) end,
        play = play,
        over = over,
        eval = eval,
        status = function(s) if inCheck(s.b, s.turn) then return "Check!" end end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cell, ox, oy = geom(w, h)
            local zh = ctx.opt.labels ~= "en"
            K.fill(bb, x, y, w, h, K.WHITE)
            local bx, by, bw = x + ox, y + oy, cell * N
            K.fill(bb, bx - 6, by - 6, bw + 12, bw + 12, WOOD)
            for i = 0, N do
                K.fill(bb, bx + i * cell - 1, by, 2, bw, LINE)
                K.fill(bb, bx, by + i * cell - 1, bw, 2, LINE)
            end
            for _, rc in ipairs({ { 3, 3 }, { 3, 6 }, { 6, 3 }, { 6, 6 } }) do K.circle(bb, bx + rc[2] * cell, by + rc[1] * cell, 6, LINE) end
            local legal = {}
            for _, m in ipairs(legalFor(s, ui.sel)) do legal[m[3] * 16 + m[4]] = m.cap and true or false end
            local last = ui.last
            for r = 1, N do for c = 1, N do
                local cx, cy = bx + math.floor((c - 0.5) * cell), by + math.floor((r - 0.5) * cell)
                local ax, ay = bx + (c - 1) * cell, by + (r - 1) * cell
                if last and not last.pass and ((not last.drop and last[1] == r and last[2] == c) or (last[3] == r and last[4] == c)) then
                    K.fill(bb, ax + 2, ay + 2, cell - 3, cell - 3, K.rgb(0xE6, 0xC8, 0xF0))
                end
                local v = s.b[r][c]
                if v then
                    local sel = ui.sel and not ui.sel.drop and ui.sel[1] == r and ui.sel[2] == c
                    local p, k = side(v), kind(v)
                    local hi = sel and K.C.orange or (k == KING and inCheck(s.b, p) and K.C.red) or nil
                    drawPiece(bb, cx, cy, cell * 0.86, p, k, zh, hi)
                end
                local l = legal[r * 16 + c]
                if l ~= nil then
                    if l then D.mark(K, bb, cx, cy, math.floor(cell * 0.47), K.C.orange) else D.dot(K, bb, cx, cy, math.floor(cell * 0.13), K.C.green) end
                end
            end end
            -- hands
            for p = 1, 2 do
                for k = ROOK, PAWN do
                    local n = s.hand[p][k]
                    local hx, hy, hw, hh2 = handSlot(w, h, p, k)
                    if n > 0 then
                        local sel = ui.sel and ui.sel.drop == k and s.turn == p
                        if sel then K.rbox(bb, x + hx - 4, y + hy - 4, hw + 8, hh2 + 8, K.C.yellow, false) end
                        drawPiece(bb, x + hx + hw / 2, y + hy + hh2 / 2, hh2 * 0.9, p, k, zh)
                        if n > 1 then
                            K.circle(bb, x + hx + hw - 10, y + hy + hh2 - 12, 17, K.C.blue)
                            K.drawText(bb, tostring(n), 22, x + hx + hw - 27, y + hy + hh2 - 29, 34, 34, K.WHITE, true)
                        end
                    else
                        K.circle(bb, x + hx + hw / 2, y + hy + hh2 / 2, 4, K.rgb(0xC8, 0xC8, 0xC8))
                    end
                end
            end
        end,
        tap = function(s, ui, tx, ty, w, h, ctx)
            local cell, ox, oy, hh = geom(w, h)
            if ty < hh + 4 or ty > h - hh - 4 then
                local p = ty < hh + 4 and 2 or 1
                for k = ROOK, PAWN do
                    local hx, _, hw = handSlot(w, h, p, k)
                    if tx >= hx - 6 and tx < hx + hw + 6 then
                        if p == s.turn and s.hand[p][k] > 0 then ui.sel = { drop = k } return true end
                    end
                end
                return
            end
            local c = math.floor((tx - ox) / cell) + 1
            local r = math.floor((ty - oy) / cell) + 1
            if not onBoard(r, c) then return end
            if ui.sel then
                local opts = {}
                for _, m in ipairs(legalFor(s, ui.sel)) do if m[3] == r and m[4] == c then opts[#opts + 1] = m end end
                if #opts == 1 then return opts[1] end
                if #opts == 2 then
                    local pro, stay = opts[1].pro and opts[1] or opts[2], opts[1].pro and opts[2] or opts[1]
                    K.choose("Promote this piece?", { "Promote", "Don't promote" }, function(i) ctx.commit(i == 1 and pro or stay) end)
                    return true
                end
            end
            local v = s.b[r][c]
            if v and side(v) == s.turn then ui.sel = { r, c } return true end
            ui.sel = nil
            return true
        end,
    }
end
