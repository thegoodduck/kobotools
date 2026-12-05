-- Dark Chess (Banqi): all 32 Chinese chess pieces start face down. Flip, fight, and let the cannons jump.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.darkchess = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local R, C = 4, 8
    -- piece = colour*10 + rank; colour 1 red, 2 black; rank 7 general .. 1 soldier, cannon = 2
    local GLYPH = { { "兵", "炮", "傌", "俥", "相", "仕", "帥" }, { "卒", "砲", "馬", "車", "象", "士", "將" } }
    local RNAME = { "Soldier", "Cannon", "Horse", "Chariot", "Elephant", "Advisor", "General" }
    local VAL = { 1, 4.5, 2.5, 4, 5, 6, 8 }
    local COUNT = { 5, 2, 2, 2, 2, 2, 1 }
    local function col(v) return math.floor(math.abs(v) / 10) end
    local function rk(v) return math.abs(v) % 10 end
    local function myColour(s, p) return s.col and (p == s.first and s.col or 3 - s.col) end
    local ORTH = { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }
    local function canEat(a, d) -- by rank, for non-cannons
        local ra, rd = rk(a), rk(d)
        if ra == 1 and rd == 7 then return true end
        if ra == 7 and rd == 1 then return false end
        return ra >= rd
    end
    local function pieceMoves(s, r, c, out)
        local b = s.b
        local v = b[r][c]
        for _, d in ipairs(ORTH) do
            local tr, tc = r + d[1], c + d[2]
            if tr >= 1 and tr <= R and tc >= 1 and tc <= C then
                local t = b[tr][tc]
                if not t then out[#out + 1] = { r, c, tr, tc }
                elseif t > 0 and col(t) ~= col(v) and rk(v) ~= 2 and canEat(v, t) then out[#out + 1] = { r, c, tr, tc, cap = t } end
            end
            if rk(v) == 2 then -- cannon: jump exactly one piece to capture
                local rr, cc, screen = r + d[1], c + d[2], false
                while rr >= 1 and rr <= R and cc >= 1 and cc <= C do
                    local t = b[rr][cc]
                    if t then
                        if screen then
                            if t > 0 and col(t) ~= col(v) then out[#out + 1] = { r, c, rr, cc, cap = t } end
                            break
                        end
                        screen = true
                    end
                    rr, cc = rr + d[1], cc + d[2]
                end
            end
        end
        return out
    end
    local function moves(s)
        local out = {}
        local mc = myColour(s, s.turn)
        for r = 1, R do for c = 1, C do
            local v = s.b[r][c]
            if v and v < 0 then out[#out + 1] = { r, c, flip = true }
            elseif v and mc and col(v) == mc then pieceMoves(s, r, c, out) end
        end end
        return out
    end
    local function play(s, m)
        local n = { b = D.copy(s.b), turn = 3 - s.turn, col = s.col, first = s.first, quiet = s.quiet + 1, ply = s.ply + 1, lost = D.copy1(s.lost) }
        if m.flip then
            local v = -n.b[m[1]][m[2]]
            n.b[m[1]][m[2]] = v
            if not n.col then n.col, n.first = col(v), s.turn end
            n.quiet = 0
        else
            if m.cap then n.lost[#n.lost + 1] = m.cap; n.quiet = 0 end
            n.b[m[3]][m[4]] = n.b[m[1]][m[2]]; n.b[m[1]][m[2]] = nil
        end
        return n
    end
    local function over(s)
        if not s.col then return nil end
        local left = { 0, 0 }
        for r = 1, R do for c = 1, C do local v = s.b[r][c] if v then left[col(v)] = left[col(v)] + 1 end end end
        for p = 1, 2 do if left[myColour(s, p)] == 0 then return 3 - p end end
        if s.quiet >= 50 then return 0 end
    end
    -- squares the enemy (colour ec) attacks with face-up pieces, and the rank needed
    local function threatened(b, r, c, v, ec)
        local probe = { b = b }
        for rr = 1, R do for cc = 1, C do
            local t = b[rr][cc]
            if t and t > 0 and col(t) == ec and (math.abs(rr - r) + math.abs(cc - c) == 1 or (rk(t) == 2 and (rr == r or cc == c))) then
                for _, m in ipairs(pieceMoves(probe, rr, cc, {})) do if m[3] == r and m[4] == c then return true end end
            end
        end end
        return false
    end
    -- expected value of a random face-down piece for colour mc
    local function hiddenOdds(s)
        local seen = { {}, {} }
        for p = 1, 2 do for k = 1, 7 do seen[p][k] = 0 end end
        for r = 1, R do for c = 1, C do local v = s.b[r][c] if v and v > 0 then seen[col(v)][rk(v)] = seen[col(v)][rk(v)] + 1 end end end
        for _, v in ipairs(s.lost) do seen[col(v)][rk(v)] = seen[col(v)][rk(v)] + 1 end
        return seen
    end
    local function ai(s, level)
        local ms = moves(s)
        local mc = myColour(s, s.turn)
        if not mc then return ms[math.random(#ms)] end
        local ec = 3 - mc
        local best, bv = nil, -math.huge
        for _, m in ipairs(ms) do
            local v = 0
            if m.flip then
                v = 0.4
                -- flipping next to an enemy that could eat what turns up is risky; next to our strong piece is fine
                for _, d in ipairs(ORTH) do
                    local rr, cc = m[1] + d[1], m[2] + d[2]
                    local t = s.b[rr] and s.b[rr][cc]
                    if t and t > 0 then
                        if col(t) == ec then v = v - VAL[rk(t)] * 0.15 else v = v + 0.1 end
                    end
                end
            else
                local p = s.b[m[1]][m[2]]
                if m.cap then v = v + VAL[rk(m.cap)] * 1.2 end
                local nb = D.copy(s.b)
                nb[m[3]][m[4]] = p; nb[m[1]][m[2]] = nil
                if threatened(nb, m[3], m[4], p, ec) then v = v - VAL[rk(p)] end
                if threatened(s.b, m[1], m[2], p, ec) then v = v + VAL[rk(p)] * 0.9 end
                if level >= 2 then
                    -- does the move leave another of our pieces hanging, or attack something?
                    for _, m2 in ipairs(pieceMoves({ b = nb }, m[3], m[4], {})) do
                        if m2.cap then v = v + VAL[rk(m2.cap)] * 0.25 end
                    end
                end
            end
            if level == 1 then v = v + math.random() * 3 elseif level == 2 then v = v + math.random() * 0.6 else v = v + math.random() * 0.05 end
            if v > bv then bv, best = v, m end
        end
        return best
    end
    D.run{
        app = "darkchess", title = "Dark Chess", color = K.C.brown, on_close = on_close, square = false,
        names = { "Player 1", "Player 2" }, ai = ai, version = 1,
        rules = "Banqi, the Chinese 'half chess'. All 32 pieces start face down on half a Chinese chess board, shuffled. On your turn either FLIP a face-down piece, or MOVE one of your face-up pieces one square up, down or sideways (onto an empty square or to capture).\n\nYour colour is the colour of the first piece you flip. Whoever loses all their pieces (or can't move) loses; 50 moves without a flip or capture is a draw.\n\nRanks: General 7 › Advisor 6 › Elephant 5 › Chariot 4 › Horse 3 › Cannon 2 › Soldier 1. A piece captures equal or lower ranks — but the Soldier captures the General, and the General can't capture Soldiers.\n\nCannons capture differently: they jump over exactly one piece (face up or down) in a straight line, any distance, and can then take ANY enemy piece. They still move one step when not capturing.\n\nRed: 帥仕相俥傌炮兵 · Black: 將士象車馬砲卒",
        new = function()
            local bag = {}
            for p = 1, 2 do for k = 1, 7 do for _ = 1, COUNT[k] do bag[#bag + 1] = -(p * 10 + k) end end end
            D.shuffle(bag)
            local b = D.grid(R, C, nil)
            local i = 0
            for r = 1, R do for c = 1, C do i = i + 1; b[r][c] = bag[i] end end
            return { b = b, turn = 1, quiet = 0, ply = 0, lost = {} }
        end,
        moves = moves, play = play, over = over,
        status = function(s)
            if not s.col then return "flip a piece to get your colour" end
            return (myColour(s, s.turn) == 1 and "red" or "black")
        end,
        result_text = function(s, r, ctx)
            if r == 0 then return "Draw (50 quiet moves)" end
            local c = myColour(s, r) == 1 and "Red" or "Black"
            if ctx.mode() == 3 then return c .. " wins! ★" end
            return ctx.human(r) and ("You win with " .. c .. "! ★") or ("The computer wins (" .. c .. ")")
        end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local gr = K.grid(w, h * 0.7, R, C)
            local cs = gr.cell
            local legal = {}
            if ui.sel then for _, m in ipairs(pieceMoves(s, ui.sel[1], ui.sel[2], {})) do legal[m[3] * 16 + m[4]] = m.cap and true or false end end
            local oy = y + gr.oy * 0
            for r = 1, R do for c = 1, C do
                local ax, ay = gr.xy(r, c); ax, ay = x + ax, oy + ay
                K.fill(bb, ax, ay, cs, cs, K.C.lbrown)
                K.border(bb, ax, ay, cs, cs, 2, K.C.brown)
                local v = s.b[r][c]
                local cx, cy = ax + cs / 2, ay + cs / 2
                if v and v < 0 then
                    D.stone(K, bb, cx, cy, cs * 0.42, K.C.wood)
                    K.circle(bb, cx, cy, cs * 0.3, K.C.brown, 3)
                elseif v then
                    D.stone(K, bb, cx, cy, cs * 0.42, K.C.lyellow)
                    local fg = col(v) == 1 and K.C.red or K.BLACK
                    K.circle(bb, cx, cy, cs * 0.34, fg, 3)
                    K.drawText(bb, GLYPH[col(v)][rk(v)], math.floor(cs * 0.4), ax, ay, cs, cs, fg, true)
                    -- rank badge (7 General … 1 Soldier) for players who don't read the characters
                    local br = math.floor(cs * 0.14)
                    local bx, by = ax + cs - br - 4, ay + cs - br - 4
                    K.circle(bb, bx, by, br, fg)
                    K.drawText(bb, tostring(rk(v)), math.floor(br * 1.4), bx - br, by - br, 2 * br, 2 * br, K.WHITE, true)
                end
                local l = legal[r * 16 + c]
                if l ~= nil then if l then D.mark(K, bb, cx, cy, cs * 0.46, K.C.orange) else D.dot(K, bb, cx, cy, cs * 0.12, K.C.green) end end
                local m = ui.last
                if m and not m.pass and ((m[1] == r and m[2] == c) or (m[3] == r and m[4] == c)) then K.border(bb, ax + 3, ay + 3, cs - 6, cs - 6, 4, K.C.blue) end
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.border(bb, ax + 3, ay + 3, cs - 6, cs - 6, 7, K.C.yellow) end
            end end
            -- captured pieces and a rank legend below the board
            local ty = y + gr.oy + gr.cell * R + 16
            local small = math.floor(math.min(cs * 0.5, (w - 20) / 16))
            local lost = { {}, {} }
            for _, v in ipairs(s.lost) do table.insert(lost[col(v)], v) end
            for p = 1, 2 do
                table.sort(lost[p], function(a, z) return rk(a) > rk(z) end)
                K.drawTextL(bb, p == 1 and "Red lost:" or "Black lost:", math.floor(small * 0.45), x + 10, ty, K.BLACK, true)
                for i, v in ipairs(lost[p]) do
                    local cx = x + 10 + small * 3.2 + (i - 1) * small * 0.82
                    K.circle(bb, cx, ty + small * 0.35, small * 0.38, K.C.lyellow)
                    K.drawText(bb, GLYPH[p][rk(v)], math.floor(small * 0.42), cx - small / 2, ty + small * 0.35 - small / 2, small, small, p == 1 and K.C.red or K.BLACK, true)
                end
                ty = ty + small * 0.9
            end
            K.drawTextL(bb, "General 7 › Advisor 6 › Elephant 5 › Chariot 4 › Horse 3 › Cannon 2 › Soldier 1 (eats General)", math.floor(small * 0.36), x + 10, ty + 6, K.DARK)
        end,
        tap = function(s, ui, tx, ty, w, h)
            local r, c = K.grid(w, h * 0.7, R, C).hit(tx, ty)
            if not r then return end
            local v = s.b[r][c]
            if ui.sel then
                for _, m in ipairs(pieceMoves(s, ui.sel[1], ui.sel[2], {})) do if m[3] == r and m[4] == c then return m end end
            end
            if v and v < 0 then return { r, c, flip = true } end
            local mc = myColour(s, s.turn)
            if v and mc and col(v) == mc then ui.sel = { r, c } return true end
            ui.sel = nil
            return true
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_darkchess", is_doc_only = false }
