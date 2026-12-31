-- Lines of Action: move exactly as far as there are pieces on the line; first to join all their pieces into one group wins.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local N = 8
    local DIRS = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
    local function lineCount(b, r, c, dr, dc)
        local n = 1
        local rr, cc = r + dr, c + dc
        while rr >= 1 and rr <= N and cc >= 1 and cc <= N do if b[rr][cc] then n = n + 1 end rr, cc = rr + dr, cc + dc end
        rr, cc = r - dr, c - dc
        while rr >= 1 and rr <= N and cc >= 1 and cc <= N do if b[rr][cc] then n = n + 1 end rr, cc = rr - dr, cc - dc end
        return n
    end
    local function pieceMoves(b, r, c, p, out)
        for _, d in ipairs(DIRS) do
            local n = lineCount(b, r, c, d[1], d[2])
            local tr, tc = r + d[1] * n, c + d[2] * n
            if tr >= 1 and tr <= N and tc >= 1 and tc <= N and b[tr][tc] ~= p then
                local ok = true
                for k = 1, n - 1 do
                    local q = b[r + d[1] * k][c + d[2] * k]
                    if q and q ~= p then ok = false break end
                end
                if ok then out[#out + 1] = { r, c, tr, tc, cap = b[tr][tc] ~= nil } end
            end
        end
        return out
    end
    local function moves(s)
        local out = {}
        for r = 1, N do for c = 1, N do if s.b[r][c] == s.turn then pieceMoves(s.b, r, c, s.turn, out) end end end
        return out
    end
    local function groups(b, p)
        local seen, g, total = {}, 0, 0
        for r = 1, N do for c = 1, N do if b[r][c] == p then
            total = total + 1
            if not seen[r * 16 + c] then
                g = g + 1
                local st = { r * 16 + c }
                seen[r * 16 + c] = true
                while #st > 0 do
                    local v = table.remove(st)
                    local vr, vc = math.floor(v / 16), v % 16
                    for _, d in ipairs(DIRS) do
                        local rr, cc = vr + d[1], vc + d[2]
                        if rr >= 1 and rr <= N and cc >= 1 and cc <= N and b[rr][cc] == p and not seen[rr * 16 + cc] then
                            seen[rr * 16 + cc] = true; st[#st + 1] = rr * 16 + cc
                        end
                    end
                end
            end
        end end end
        return g, total
    end
    local function spread(b, p)
        local sr, sc, n = 0, 0, 0
        for r = 1, N do for c = 1, N do if b[r][c] == p then sr, sc, n = sr + r, sc + c, n + 1 end end end
        if n == 0 then return 0, 0 end
        sr, sc = sr / n, sc / n
        local d, cen = 0, math.abs(sr - 4.5) + math.abs(sc - 4.5)
        for r = 1, N do for c = 1, N do if b[r][c] == p then d = d + math.max(math.abs(r - sr), math.abs(c - sc)) end end end
        return d / n, cen
    end
    local function over(s)
        local mover = 3 - s.turn
        if groups(s.b, mover) == 1 then return mover end
        if groups(s.b, s.turn) == 1 then return s.turn end
        if s.ply >= 300 then return 0 end
        -- a player who can't move passes; if the other side then can't move either, it's a draw
        if s.passed and #moves(s) == 0 then return 0 end
    end
    local function eval(s)
        local g1, n1 = groups(s.b, 1)
        local g2, n2 = groups(s.b, 2)
        local d1, c1 = spread(s.b, 1)
        local d2, c2 = spread(s.b, 2)
        return (g2 - g1) * 6 + (d2 - d1) * 10 + (c2 - c1) * 1.5 + (n1 - n2) * 0.5
    end
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okState(s)
        if not okn(s.turn, 1, 2) or not okn(s.ply, 0, 1e6) or type(s.b) ~= "table" then return false end
        for r = 1, N do
            if type(s.b[r]) ~= "table" then return false end
            for c, v in pairs(s.b[r]) do if not okn(c, 1, N) or (v ~= 1 and v ~= 2) then return false end end
        end
        return true
    end
    -- a damaged save is repaired before the duel engine reads it: settings out of range go back
    -- to their defaults, the score keeps its readable numbers, a damaged saved game is dropped for a new one
    do
        local st = K.settings("loa")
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
        app = "loa", title = "Lines of Action", color = K.C.navy, on_close = on_close,
        names = { "Black", "White" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 1, 3, 30 }, noise = 12,
        rules = "Goal: join ALL your pieces into one connected group (touching sideways or diagonally). Black moves first.\n\nA piece moves in a straight line (sideways, up/down or diagonally) EXACTLY as many squares as there are pieces — of both colours — on that whole line. It may jump over its own pieces but not over enemy pieces. Landing on an enemy piece captures it.\n\nCapturing helps the opponent too: fewer pieces are easier to connect! If a move connects both sides at once, the mover wins. A player who has no legal move passes.\n\nTap a piece to see where it can go (green dots, red rings = captures), then tap the target.",
        new = function()
            local b = D.grid(N, N, nil)
            for c = 2, N - 1 do b[1][c] = 1; b[N][c] = 1 end
            for r = 2, N - 1 do b[r][1] = 2; b[r][N] = 2 end
            return { b = b, turn = 1, ply = 0 }
        end,
        moves = moves,
        play = function(s, m)
            local b = D.copy(s.b)
            b[m[3]][m[4]] = b[m[1]][m[2]]; b[m[1]][m[2]] = nil
            return { b = b, turn = 3 - s.turn, ply = s.ply + 1 }
        end,
        -- standard rule: a player with no legal move passes (instead of losing)
        pass = function(s) return { b = D.copy(s.b), turn = 3 - s.turn, ply = s.ply + 1, passed = true } end,
        over = over, eval = eval,
        order = function(s, m) return m.cap and 1 or 0 end,
        status = function(s)
            local a, z = groups(s.b, 1), groups(s.b, 2)
            return string.format("groups ● %d ○ %d", a, z)
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local gr = K.grid(w, h, N, N)
            local cs = gr.cell
            local legal = {}
            if ui.sel then for _, m in ipairs(pieceMoves(s.b, ui.sel[1], ui.sel[2], s.turn, {})) do legal[m[3] * 16 + m[4]] = m.cap end end
            for r = 1, N do for c = 1, N do
                local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
                K.fill(bb, ax, ay, cs, cs, (r + c) % 2 == 0 and K.C.lgreen or K.C.green)
                local cx, cy = ax + cs / 2, ay + cs / 2
                local p = s.b[r][c]
                if p then D.stone(K, bb, cx, cy, cs * 0.4, p == 1 and K.BLACK or K.WHITE) end
                local l = legal[r * 16 + c]
                if l ~= nil then if l then D.mark(K, bb, cx, cy, cs * 0.44, K.C.red) else D.dot(K, bb, cx, cy, cs * 0.15, K.C.yellow) end end
                local m = ui.last
                if m and not m.pass and ((m[1] == r and m[2] == c) or (m[3] == r and m[4] == c)) then K.border(bb, ax + 2, ay + 2, cs - 4, cs - 4, 4, K.C.blue) end
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.border(bb, ax + 2, ay + 2, cs - 4, cs - 4, 7, K.C.yellow) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local r, c = K.grid(w, h, N, N).hit(tx, ty)
            if not r then return end
            if s.b[r][c] == s.turn then ui.sel = { r, c } return true end
            if ui.sel then
                for _, m in ipairs(pieceMoves(s.b, ui.sel[1], ui.sel[2], s.turn, {})) do
                    if m[3] == r and m[4] == c then return m end
                end
                ui.sel = nil
                return true
            end
        end,
    }
end
