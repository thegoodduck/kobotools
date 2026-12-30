-- Dodgem: race your cars across and off the board while blocking your rival's. Tiny board, surprisingly deep.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    -- blue (1) drives right and may go up/down; red (2) drives up and may go left/right
    local DIRS = { [1] = { { 0, 1 }, { -1, 0 }, { 1, 0 } }, [2] = { { -1, 0 }, { 0, -1 }, { 0, 1 } } }
    local function rawMoves(s, p)
        local b, N, out = s.b, s.n, {}
        for r = 1, N do for c = 1, N do if b[r][c] == p then
            for _, d in ipairs(DIRS[p]) do
                local tr, tc = r + d[1], c + d[2]
                if p == 1 and tc == N + 1 then out[#out + 1] = { r, c, 0, 0 }
                elseif p == 2 and tr == 0 then out[#out + 1] = { r, c, 0, 0 }
                elseif tr >= 1 and tr <= N and tc >= 1 and tc <= N and not b[tr][tc] then out[#out + 1] = { r, c, tr, tc } end
            end
        end end end
        return out
    end
    local function moves(s) return rawMoves(s, s.turn) end
    local function play(s, m)
        local b = D.copy(s.b)
        b[m[1]][m[2]] = nil
        local n = { b = b, n = s.n, turn = 3 - s.turn, left = { s.left[1], s.left[2] }, ply = s.ply + 1 }
        if m[3] == 0 then n.left[s.turn] = n.left[s.turn] - 1 else b[m[3]][m[4]] = s.turn end
        return n
    end
    local function over(s)
        if s.left[1] == 0 then return 1 elseif s.left[2] == 0 then return 2 end
        if #rawMoves(s, s.turn) == 0 then return s.turn end -- blocking your opponent completely loses
        if s.ply >= 150 then return 0 end
    end
    local function eval(s)
        local N, e = s.n, 0
        for r = 1, N do for c = 1, N do
            local p = s.b[r][c]
            if p == 1 then
                e = e - (N + 1 - c) * 10
                if r > 1 and s.b[r - 1][c] == 2 then e = e + 0 end
            elseif p == 2 then
                e = e + r * 10
                if c < N and s.b[r][c + 1] == 2 then e = e + 3 end -- a red car blocking a blue car's path? (no) small tempo term
            end
        end end
        -- cars directly blocking an opponent car's forward move
        for r = 1, N do for c = 1, N do
            if s.b[r][c] == 1 and r < N and s.b[r + 1][c] == 2 then e = e + 4 end
            if s.b[r][c] == 2 and c > 1 and s.b[r][c - 1] == 1 then e = e - 4 end
        end end
        return e
    end
    local COL = { K.C.blue, K.C.red }
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okState(s)
        if not okn(s.turn, 1, 2) or not okn(s.n, 3, 5) or not okn(s.ply, 0, 1e6) or type(s.b) ~= "table" or type(s.left) ~= "table" then return false end
        if not okn(s.left[1], 0, s.n - 1) or not okn(s.left[2], 0, s.n - 1) then return false end
        for r = 1, s.n do
            if type(s.b[r]) ~= "table" then return false end
            for c, v in pairs(s.b[r]) do if not okn(c, 1, s.n) or (v ~= 1 and v ~= 2) then return false end end
        end
        return true
    end
    -- a damaged save is repaired before the duel engine reads it: settings out of range go back
    -- to their defaults, the score keeps its readable numbers, a damaged saved game is dropped for a new one
    do
        local st = K.settings("dodgem")
        local dirty = false
        for _, k in ipairs({ "mode", "level" }) do
            local v = st:readSetting(k)
            if v ~= nil and not okn(v, 1, 3) then st:delSetting(k); dirty = true end
        end
        for _, k in ipairs({ "score_cpu", "score_2p" }) do
            local v = st:readSetting(k)
            if v ~= nil then
                local f = type(v) == "table" and v or {}
                for i = 1, 3 do if type(f[i]) ~= "number" then f[i] = 0; dirty = true end end
                if f ~= v then dirty = true end
                st:saveSetting(k, f)
            end
        end
        local sv = st:readSetting("game")
        if sv ~= nil then
            local ok, good = pcall(function() return type(sv) == "table" and type(sv.S) == "table" and okState(sv.S) end)
            if not ok or not good then st:delSetting("game"); dirty = true end
        end
        if dirty then st:flush() end
    end
    D.run{
        app = "dodgem", title = "Dodgem", color = K.C.blue, on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 2, 30, 30 }, noise = 12,
        options = { { key = "n", label = "Board", choices = { "3×3 (classic)", "4×4", "5×5" }, values = { 3, 4, 5 }, default = 1 } },
        order = function(s, m) return m[3] == 0 and 2 or 0 end,
        rules = "Be the first to drive all your cars off the far side of the board.\n\nBlue cars drive right (and off the right edge), and may also move up or down. Red cars drive up (and off the top edge), and may also move left or right. One square per turn, onto empty squares only. Nobody ever reverses.\n\nThe twist: you must always leave your opponent a legal move. If you block them in completely, YOU lose.\n\nTap a car, then the square it goes to (or the arrow beyond the edge to drive off).",
        new = function(opt)
            local N = opt.n
            local b = D.grid(N, N, nil)
            for r = 1, N - 1 do b[r][1] = 1 end
            for c = 2, N do b[N][c] = 2 end
            return { b = b, n = N, turn = 1, left = { N - 1, N - 1 }, ply = 0 }
        end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return string.format("cars to go: Blue %d · Red %d", s.left[1], s.left[2]) end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local N = s.n
            local gr = K.grid(w, h, N + 1, N + 1)
            local cs = gr.cell
            local function XY(r, c) local ax, ay = gr.xy(r + 1, c) return x + ax, y + ay end
            local tg = {}
            if ui.sel then for _, m in ipairs(moves(s)) do if m[1] == ui.sel[1] and m[2] == ui.sel[2] then tg[m[3] * 16 + m[4]] = true end end end
            for r = 1, N do for c = 1, N do
                local ax, ay = XY(r, c)
                K.fill(bb, ax, ay, cs, cs, (r + c) % 2 == 0 and K.C.lyellow or K.WHITE)
                K.border(bb, ax, ay, cs, cs, 2, K.GRAY)
                local p = s.b[r][c]
                if p then
                    K.rrect(bb, ax + cs * 0.15, ay + cs * 0.15, cs * 0.7, cs * 0.7, COL[p], math.floor(cs * 0.12))
                    K.drawText(bb, p == 1 and "▶" or "▲", math.floor(cs * 0.4), ax, ay, cs, cs, K.WHITE, true)
                end
                if tg[r * 16 + c] then D.stone(K, bb, ax + cs / 2, ay + cs / 2, cs * 0.14, K.C.green) end
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.border(bb, ax + 4, ay + 4, cs - 8, cs - 8, 7, K.C.yellow) end
                local m = ui.last
                if m and not m.pass and m[3] == r and m[4] == c then K.border(bb, ax + 2, ay + 2, cs - 4, cs - 4, 3, K.C.purple) end
            end end
            -- exits: blue off the right side, red off the top
            for r = 1, N do
                local ax, ay = XY(r, N + 1)
                K.drawText(bb, "▶▶", math.floor(cs * 0.3), ax, ay, cs, cs, K.C.lblue, true)
                if tg[0] and ui.sel and ui.sel[1] == r then K.drawText(bb, "▶▶", math.floor(cs * 0.4), ax, ay, cs, cs, K.C.blue, true) end
            end
            for c = 1, N do
                local ax, ay = XY(0, c)
                K.drawText(bb, "▲▲", math.floor(cs * 0.3), ax, ay, cs, cs, K.C.lred, true)
                if tg[0] and ui.sel and ui.sel[2] == c and s.turn == 2 then K.drawText(bb, "▲▲", math.floor(cs * 0.4), ax, ay, cs, cs, K.C.red, true) end
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local N = s.n
            local r, c = K.grid(w, h, N + 1, N + 1).hit(tx, ty)
            if not r then return end
            r = r - 1
            if r >= 1 and c <= N and s.b[r][c] == s.turn then ui.sel = { r, c } return true end
            if ui.sel then
                local exit = (s.turn == 1 and c == N + 1 and r == ui.sel[1]) or (s.turn == 2 and r == 0 and c == ui.sel[2])
                for _, m in ipairs(moves(s)) do
                    if m[1] == ui.sel[1] and m[2] == ui.sel[2] and ((exit and m[3] == 0) or (m[3] == r and m[4] == c)) then return m end
                end
            end
            ui.sel = nil
            return true
        end,
        result_text = function(s, r, ctx)
            if r == 0 then return "Draw (too many moves)" end
            local blocked = s.left[1] > 0 and s.left[2] > 0
            local who = ctx.mode() == 3 and ({ "Blue", "Red" })[r] .. " wins" or (ctx.human(r) and "You win" or "The computer wins")
            return who .. (blocked and " — the other side blocked them in!" or "! ★")
        end,
    }
end
