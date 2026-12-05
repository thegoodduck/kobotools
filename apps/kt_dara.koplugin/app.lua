-- Dara: the West African game of threes. Drop twelve pieces each, then step to make lines of three and take
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local here = (debug.getinfo(1, "S").source or ""):match("^@(.*)/[^/]*$") or "."
    local R = dofile(here .. "/rules.lua")
    local NR, NC = R.NR, R.NC
    local cache = setmetatable({}, { __mode = "k" })
    local function moves(s)
        local ms = cache[s]
        if not ms then ms = R.moves(s); cache[s] = ms end
        return ms
    end
    local function geom(w, h)
        local cell = math.floor(math.min((w - 40) / NC, (h - 120) / NR))
        return cell, math.floor((w - cell * NC) / 2), math.floor((h - cell * NR) / 2) + 20
    end
    local COL = { K.rgb(0x30, 0x2A, 0x26), K.rgb(0xF2, 0xE6, 0xC8) }
    D.run{
        app = "dara", title = "Dara", color = K.rgb(0x8A, 0x5A, 0x2A), on_close = on_close,
        names = { "Dark", "Light" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 1, 30, 30 }, noise = 25,
        order = function(s, m) return m.take and 10 or 0 end,
        rules = "Dara is played across Nigeria and the Sahel, traditionally with stones in holes dug in the sand. The board has 5 rows of 6. Each side has 12 pieces; Dark starts.\n\nDropping: take turns putting one piece at a time on any empty square. You may not make three (or more) in a row while dropping.\n\nMoving: when all pieces are down, take turns stepping one piece one square up, down, left or right onto an empty square.\n\nTaking: if your move makes a line of EXACTLY three of your pieces, across or down (not diagonal), take any one enemy piece off the board. Lines of four or more don't count and can't be made. Breaking a three and stepping back makes a new three.\n\nA player left with two pieces (who can't make a three any more) loses, and so does a player who can't move.\n\nTap an empty square to drop; then tap a piece and where it goes. If the move makes a three, tap the enemy piece to take.",
        new = function() return R.new() end,
        moves = moves, play = R.play, over = R.over, eval = R.eval,
        status = function(s)
            if s.hand[1] + s.hand[2] > 0 then return string.format("Dropping · in hand: Dark %d · Light %d", s.hand[1], s.hand[2]) end
            return string.format("Dark %d · Light %d pieces", s.n[1], s.n[2])
        end,
        result_text = function(s, r, ctx)
            local who = r == 0 and "Draw" or (ctx.mode() == 3 and (r == 1 and "Dark wins" or "Light wins") or (ctx.human(r) and "You win! ★" or "The computer wins"))
            return string.format("%s · Dark %d – Light %d", who, s.n[1], s.n[2])
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local cell, ox, oy = geom(w, h)
            K.fill(bb, x, y, w, h, K.rgb(0xE0, 0xC8, 0x98))
            -- what the picked piece can do
            local dest, takeable = {}, {}
            for _, m in ipairs(moves(s)) do
                if ui.sel and not m.drop and m[1] == ui.sel[1] and m[2] == ui.sel[2] then dest[m[3] * 16 + m[4]] = m.take and 2 or 1 end
                if ui.pend and m.take and m[1] == ui.pend[1] and m[2] == ui.pend[2] and m[3] == ui.pend[3] and m[4] == ui.pend[4] then takeable[m.take[1] * 16 + m.take[2]] = true end
            end
            local b = s.b
            if ui.pend then
                b = {}
                for r = 1, NR do b[r] = {} for c = 1, NC do b[r][c] = s.b[r][c] end end
                b[ui.pend[1]][ui.pend[2]], b[ui.pend[3]][ui.pend[4]] = 0, s.turn
                K.drawText(bb, "Three in a row! Tap a piece to take", 30, x, y + 10, w, 50, K.C.red, true)
            end
            local last = ui.last
            for r = 1, NR do for c = 1, NC do
                local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
                local mid = math.floor(cell / 2)
                -- holes in the sand
                K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.4), K.rgb(0xB8, 0x98, 0x68))
                K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.4) - 6, K.rgb(0xC8, 0xAA, 0x78))
                if last and not last.pass and ((last.drop and last[1] == r and last[2] == c) or (not last.drop and last[3] == r and last[4] == c)) then
                    K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.46), K.C.purple, 5)
                end
                local v = b[r][c]
                if v ~= 0 then
                    K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.33), K.BLACK)
                    K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.33) - 4, COL[v])
                    if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.42), K.C.yellow, 6) end
                    if takeable[r * 16 + c] then K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.42), K.C.red, 6) end
                end
                local d = dest[r * 16 + c]
                if d then K.circle(bb, cx + mid, cy + mid, math.floor(cell * (d == 2 and 0.15 or 0.11)), d == 2 and K.C.orange or K.C.green) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
            if r < 1 or r > NR or c < 1 or c > NC then ui.sel, ui.pend = nil, nil return true end
            local ms = moves(s)
            if ui.pend then
                for _, m in ipairs(ms) do
                    if m.take and m[1] == ui.pend[1] and m[2] == ui.pend[2] and m[3] == ui.pend[3] and m[4] == ui.pend[4] and m.take[1] == r and m.take[2] == c then
                        ui.sel, ui.pend = nil, nil
                        return m
                    end
                end
                return true
            end
            if s.hand[s.turn] > 0 then
                for _, m in ipairs(ms) do if m[1] == r and m[2] == c then return m end end
                return true
            end
            if s.b[r][c] == s.turn then
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then ui.sel = nil else ui.sel = { r, c } end
                return true
            end
            if ui.sel then
                for _, m in ipairs(ms) do
                    if m[1] == ui.sel[1] and m[2] == ui.sel[2] and m[3] == r and m[4] == c then
                        if m.take then ui.pend = { m[1], m[2], m[3], m[4] }; ui.sel = nil; return true end
                        ui.sel = nil
                        return m
                    end
                end
            end
            ui.sel = nil
            return true
        end,
    }
end
