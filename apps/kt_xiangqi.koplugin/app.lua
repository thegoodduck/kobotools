-- Xiangqi: Chinese chess with generals in palaces, cannons that jump to capture and a river. AI or 2 players
return function(on_close)
    local K = require("ktkit")
    -- ENGINE START
    local D = require("ktduel")
    local R, C = 10, 9
    -- pieces: side * 10 + kind. Side 1 = Red (bottom, moves first), 2 = Black (top).
    local KING, ADVISOR, ELEPHANT, HORSE, ROOK, CANNON, PAWN = 1, 2, 3, 4, 5, 6, 7
    local ZH = { { "帥", "仕", "相", "傌", "俥", "炮", "兵" }, { "將", "士", "象", "馬", "車", "砲", "卒" } }
    local EN = { "K", "A", "E", "H", "R", "C", "P" }
    local VAL = { 10000, 200, 200, 400, 900, 450, 100 }
    local function side(v) return v and math.floor(v / 10) end
    local function kind(v) return v % 10 end
    local function inPalace(s, r, c) return c >= 4 and c <= 6 and (s == 1 and r >= 8 or s == 2 and r <= 3) end
    local function ownHalf(s, r) return s == 1 and r >= 6 or s == 2 and r <= 5 end
    local function onBoard(r, c) return r >= 1 and r <= R and c >= 1 and c <= C end
    local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
    local DIAG = { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } }

    -- pseudo-legal moves of the piece at r, c (own general may be left in check)
    local function pieceMoves(b, r, c, out)
        local v = b[r][c]
        local s, k = side(v), kind(v)
        local function add(tr, tc)
            if not onBoard(tr, tc) then return end
            local t = b[tr][tc]
            if t and side(t) == s then return end
            out[#out + 1] = { r, c, tr, tc, cap = t and VAL[kind(t)] or nil }
        end
        if k == KING then
            for _, d in ipairs(ORTH) do if inPalace(s, r + d[1], c + d[2]) then add(r + d[1], c + d[2]) end end
        elseif k == ADVISOR then
            for _, d in ipairs(DIAG) do if inPalace(s, r + d[1], c + d[2]) then add(r + d[1], c + d[2]) end end
        elseif k == ELEPHANT then
            for _, d in ipairs(DIAG) do
                local tr, tc = r + 2 * d[1], c + 2 * d[2]
                if onBoard(tr, tc) and ownHalf(s, tr) and not b[r + d[1]][c + d[2]] then add(tr, tc) end
            end
        elseif k == HORSE then
            for _, d in ipairs(ORTH) do
                local lr, lc = r + d[1], c + d[2]
                if onBoard(lr, lc) and not b[lr][lc] then
                    if d[1] ~= 0 then add(r + 2 * d[1], c - 1); add(r + 2 * d[1], c + 1)
                    else add(r - 1, c + 2 * d[2]); add(r + 1, c + 2 * d[2]) end
                end
            end
        elseif k == ROOK or k == CANNON then
            for _, d in ipairs(ORTH) do
                local tr, tc = r + d[1], c + d[2]
                local screen = false
                while onBoard(tr, tc) do
                    local t = b[tr][tc]
                    if not screen then
                        if not t then add(tr, tc)
                        else
                            if k == ROOK then add(tr, tc) break end
                            screen = true
                        end
                    elseif t then
                        if side(t) ~= s then add(tr, tc) end
                        break
                    end
                    tr, tc = tr + d[1], tc + d[2]
                end
            end
        elseif k == PAWN then
            local f = s == 1 and -1 or 1
            add(r + f, c)
            if not ownHalf(s, r) then add(r, c - 1); add(r, c + 1) end
        end
        return out
    end

    -- is square r, c attacked by side `by`? (also true when the two generals face each other)
    local function attacked(b, r, c, by)
        for _, d in ipairs(ORTH) do
            local tr, tc = r + d[1], c + d[2]
            local seen = 0
            while onBoard(tr, tc) do
                local t = b[tr][tc]
                if t then
                    seen = seen + 1
                    if side(t) == by then
                        local k = kind(t)
                        if seen == 1 and (k == ROOK or (k == KING and d[2] == 0)) then return true end
                        if seen == 2 and k == CANNON then return true end
                    end
                    if seen == 2 then break end
                end
                tr, tc = tr + d[1], tc + d[2]
            end
        end
        -- horses: a horse at H reaches T unless the square next to H, towards T's long side, is taken
        for _, h in ipairs({ { -2, -1 }, { -2, 1 }, { 2, -1 }, { 2, 1 }, { -1, -2 }, { 1, -2 }, { -1, 2 }, { 1, 2 } }) do
            local hr, hc = r + h[1], c + h[2]
            if onBoard(hr, hc) then
                local t = b[hr][hc]
                if t and side(t) == by and kind(t) == HORSE then
                    local lr, lc = hr, hc
                    if math.abs(h[1]) == 2 then lr = hr - h[1] / 2 else lc = hc - h[2] / 2 end
                    if not b[lr][lc] then return true end
                end
            end
        end
        -- soldiers: from in front, or from the side once they have crossed the river
        local f = by == 1 and 1 or -1 -- a red soldier attacks the square above it
        if onBoard(r + f, c) then local t = b[r + f][c] if t and side(t) == by and kind(t) == PAWN then return true end end
        for _, dc in ipairs({ -1, 1 }) do
            if onBoard(r, c + dc) then
                local t = b[r][c + dc]
                if t and side(t) == by and kind(t) == PAWN and not ownHalf(by, r) then return true end
            end
        end
        return false
    end
    local function kingPos(b, s)
        local r0, r1 = s == 1 and 8 or 1, s == 1 and 10 or 3
        for r = r0, r1 do for c = 4, 6 do local v = b[r][c] if v == s * 10 + KING then return r, c end end end
    end
    local function inCheck(b, s)
        local r, c = kingPos(b, s)
        return not r or attacked(b, r, c, 3 - s)
    end
    -- legal moves: try each one on the board and undo it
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
    local function moves(s)
        local out = {}
        for r = 1, R do for c = 1, C do
            local v = s.b[r][c]
            if v and side(v) == s.turn then for _, m in ipairs(legalFrom(s.b, r, c)) do out[#out + 1] = m end end
        end end
        return out
    end
    local function eval(s)
        local e = 0
        for r = 1, R do for c = 1, C do
            local v = s.b[r][c]
            if v then
                local p, k = side(v), kind(v)
                local x = VAL[k]
                if k == PAWN and not ownHalf(p, r) then
                    x = x + 80 + (4 - math.abs(c - 5)) * 8
                    local adv = p == 1 and (6 - r) or (r - 5)
                    if adv < 5 then x = x + adv * 6 end -- the last row is less useful
                elseif k == HORSE or k == CANNON then
                    x = x + (4 - math.abs(c - 5)) * 6
                    if not ownHalf(p, r) then x = x + 15 end
                elseif k == ROOK then
                    if not ownHalf(p, r) then x = x + 20 end
                end
                e = e + (p == 1 and x or -x)
            end
        end end
        return e
    end
    local function setup()
        local b = D.grid(R, C, nil)
        local back = { ROOK, HORSE, ELEPHANT, ADVISOR, KING, ADVISOR, ELEPHANT, HORSE, ROOK }
        for c = 1, 9 do b[1][c] = 20 + back[c]; b[10][c] = 10 + back[c] end
        b[3][2], b[3][8], b[8][2], b[8][8] = 26, 26, 16, 16
        for c = 1, 9, 2 do b[4][c] = 27; b[7][c] = 17 end
        return b
    end
    local function newState() return { b = setup(), turn = 1, ply = 0 } end
    local function play(s, m)
        local b = D.copy(s.b)
        b[m[3]][m[4]] = b[m[1]][m[2]]; b[m[1]][m[2]] = nil
        return { b = b, turn = 3 - s.turn, ply = s.ply + 1 }
    end
    local function over(s) if s.ply >= 300 then return 0 end end
    -- ENGINE END
    local function geom(w, h)
        local cell = math.floor(math.min((w - 10) / C, (h - 10) / R))
        local ox, oy = math.floor((w - cell * C) / 2), math.floor((h - cell * R) / 2)
        return cell, ox, oy
    end
    local WOOD, LINE = K.rgb(0xF0, 0xD8, 0xA8), K.rgb(0x60, 0x40, 0x20)
    local CREAM = K.rgb(0xFB, 0xF1, 0xDC)
    local SIDECOL = { K.C.red, K.BLACK }
    D.run{
        app = "xiangqi", title = "Xiangqi", color = K.C.red, on_close = on_close, square = false,
        names = { "Red", "Black" }, ai = "ab", ai_time = { 0.4, 1.5, 4 }, ai_depth = { 2, 30, 30 }, noise = 60,
        options = { { key = "labels", label = "Pieces", choices = { "Chinese characters", "Letters (K A E H R C P)" }, values = { "zh", "en" }, default = 1 } },
        order = function(s, m) return m.cap or 0 end,
        rules = "Capture the enemy general: put it in check so it has no escape (checkmate). A player with no legal move loses too. Red moves first.\n\nPieces move along the lines, from point to point:\n• General 帥/將 (K): one step along a line, inside its palace (the square with the X).\n• Advisor 仕/士 (A): one step diagonally, inside the palace.\n• Elephant 相/象 (E): exactly two points diagonally; can't jump over a piece in between, and can't cross the river.\n• Horse 傌/馬 (H): one step straight, then one diagonally outwards — blocked if a piece stands next to it in that direction.\n• Chariot 俥/車 (R): any distance along a line, like a chess rook.\n• Cannon 炮/砲 (C): moves like the chariot, but captures by jumping over exactly one piece.\n• Soldier 兵/卒 (P): one step forward; after crossing the river also one step sideways. Never backwards.\n\nThe two generals may never face each other on the same line with nothing between them. You may not leave your own general in check.\n\nTap a piece, then tap where it goes. Setup… switches the pieces to letters.",
        new = newState,
        moves = moves,
        play = play,
        over = over,
        eval = eval,
        status = function(s) if inCheck(s.b, s.turn) then return "Check!" end end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cell, ox, oy = geom(w, h)
            local function pt(r, c) return x + ox + math.floor((c - 0.5) * cell), y + oy + math.floor((r - 0.5) * cell) end
            K.fill(bb, x, y, w, h, WOOD)
            local x1, y1 = pt(1, 1)
            local x9, y10 = pt(10, 9)
            -- lines: ranks everywhere, files broken by the river (except the edges), palace diagonals
            for r = 1, R do local _, yy = pt(r, 1) K.fill(bb, x1, yy - 1, x9 - x1 + 1, 3, LINE) end
            for c = 1, C do
                local xx = pt(1, c)
                local _, y5 = pt(5, c)
                local _, y6 = pt(6, c)
                if c == 1 or c == C then K.fill(bb, xx - 1, y1, 3, y10 - y1 + 1, LINE)
                else
                    K.fill(bb, xx - 1, y1, 3, y5 - y1 + 1, LINE)
                    K.fill(bb, xx - 1, y6, 3, y10 - y6 + 1, LINE)
                end
            end
            for _, pr in ipairs({ { 1, 3 }, { 8, 10 } }) do
                local ax, ay = pt(pr[1], 4)
                local bx, by = pt(pr[2], 6)
                K.line(bb, ax, ay, bx, by, 2, LINE)
                K.line(bb, bx, ay, ax, by, 2, LINE)
            end
            local _, ry = pt(5, 1)
            local zh = ctx.opt.labels ~= "en"
            K.drawText(bb, zh and "楚 河" or "river", math.floor(cell * 0.42), x1, ry, math.floor((x9 - x1) / 2), cell, LINE, true)
            K.drawText(bb, zh and "漢 界" or "river", math.floor(cell * 0.42), x1 + math.floor((x9 - x1) / 2), ry, math.floor((x9 - x1) / 2), cell, LINE, true)
            local legal = {}
            if ui.sel then for _, m in ipairs(legalFrom(s.b, ui.sel[1], ui.sel[2])) do legal[m[3] * 16 + m[4]] = m.cap and true or false end end
            local rad = math.floor(cell * 0.44)
            for r = 1, R do for c = 1, C do
                local cx, cy = pt(r, c)
                local v = s.b[r][c]
                local m = ui.last
                local lastSq = m and not m.pass and ((m[1] == r and m[2] == c) or (m[3] == r and m[4] == c))
                if lastSq and not v then K.circle(bb, cx, cy, math.floor(rad * 0.5), K.C.purple, 4) end
                if v then
                    local p, k = side(v), kind(v)
                    local col = SIDECOL[p]
                    if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.circle(bb, cx, cy, rad + 8, K.C.yellow) end
                    K.circle(bb, cx + 3, cy + 4, rad, K.rgb(0x90, 0x70, 0x40))
                    K.circle(bb, cx, cy, rad, CREAM)
                    K.circle(bb, cx, cy, rad, lastSq and K.C.purple or col, lastSq and 6 or 4)
                    K.circle(bb, cx, cy, rad - 9, col, 2)
                    if zh then
                        K.drawText(bb, ZH[p][k], math.floor(cell * 0.5), cx - rad, cy - rad, 2 * rad, 2 * rad, col, true)
                    else
                        K.drawText(bb, EN[k], math.floor(cell * 0.46), cx - rad, cy - rad, 2 * rad, 2 * rad, col, true)
                    end
                    if k == KING and inCheck(s.b, p) then K.circle(bb, cx, cy, rad + 6, K.C.orange, 5) end
                end
                local l = legal[r * 16 + c]
                if l ~= nil then
                    if l then D.mark(K, bb, cx, cy, rad + 4, K.C.orange) else D.dot(K, bb, cx, cy, math.floor(cell * 0.14), K.C.green) end
                end
            end end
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
