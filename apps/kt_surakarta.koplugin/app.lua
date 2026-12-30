-- Surakarta: Javanese capture game. Pieces step one square, but to capture they race along the circuits and swing round the corner loops.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local N = 6
    local function circuit(a, b)
        local t = {}
        for c = 1, N do t[#t + 1] = { a, c } end          -- row a eastwards
        for r = 1, N do t[#t + 1] = { r, b } end          -- column b southwards
        for c = N, 1, -1 do t[#t + 1] = { b, c } end      -- row b westwards
        for r = N, 1, -1 do t[#t + 1] = { r, a } end      -- column a northwards
        return t
    end
    local CIRC = { circuit(2, 5), circuit(3, 4) } -- inner (small loops), outer (big loops)
    local ALL = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
    local function pieceMoves(b, r, c, out)
        local p = b[r][c]
        local o = 3 - p
        for _, d in ipairs(ALL) do
            local tr, tc = r + d[1], c + d[2]
            if tr >= 1 and tr <= N and tc >= 1 and tc <= N and not b[tr][tc] then out[#out + 1] = { r, c, tr, tc } end
        end
        local seen = {}
        for _, seq in ipairs(CIRC) do
            for i = 1, 24 do
                if seq[i][1] == r and seq[i][2] == c then
                    for _, dir in ipairs({ 1, -1 }) do
                        local j, loops = i, 0
                        for _ = 1, 24 do
                            local nj = (j - 1 + dir) % 24 + 1
                            if (dir == 1 and j % 6 == 0) or (dir == -1 and j % 6 == 1) then loops = loops + 1 end
                            j = nj
                            local q = seq[j]
                            local v = b[q[1]][q[2]]
                            if v and not (q[1] == r and q[2] == c) then
                                if v == o and loops > 0 and not seen[q[1] * 16 + q[2]] then
                                    seen[q[1] * 16 + q[2]] = true
                                    out[#out + 1] = { r, c, q[1], q[2], cap = true }
                                end
                                break
                            end
                            if j == i then break end
                        end
                    end
                end
            end
        end
        return out
    end
    local function moves(s)
        local out = {}
        for r = 1, N do for c = 1, N do if s.b[r][c] == s.turn then pieceMoves(s.b, r, c, out) end end end
        return out
    end
    local function play(s, m)
        local b = D.copy(s.b)
        b[m[3]][m[4]] = s.turn; b[m[1]][m[2]] = nil
        local n = { b = b, turn = 3 - s.turn, quiet = m.cap and 0 or s.quiet + 1, n = { s.n[1], s.n[2] } }
        if m.cap then n.n[3 - s.turn] = n.n[3 - s.turn] - 1 end
        return n
    end
    local function over(s)
        if s.n[1] == 0 then return 2 elseif s.n[2] == 0 then return 1 end
        if s.quiet >= 60 then return s.n[1] > s.n[2] and 1 or (s.n[2] > s.n[1] and 2 or 0) end
    end
    local function eval(s)
        local e = (s.n[1] - s.n[2]) * 10
        -- pieces sitting on circuit corners are more exposed; small bonus for being off the loops' ends
        return e
    end
    local function geom(w, h)
        local cs = math.floor(math.min(w, h) / (N - 1 + 4.6))
        local ox = math.floor((w - cs * (N - 1)) / 2)
        local oy = math.floor((h - cs * (N - 1)) / 2)
        return cs, ox, oy
    end
    local COL = { K.C.blue, K.C.red }
    local function okState(s)
        if type(s) ~= "table" or type(s.b) ~= "table" or (s.turn ~= 1 and s.turn ~= 2) or type(s.quiet) ~= "number" or type(s.n) ~= "table" then return false end
        local n = { 0, 0 }
        for r = 1, N do
            if type(s.b[r]) ~= "table" then return false end
            for c = 1, N do
                local v = s.b[r][c]
                if v == 1 or v == 2 then n[v] = n[v] + 1 elseif v ~= nil then return false end
            end
        end
        return s.n[1] == n[1] and s.n[2] == n[2] -- the piece counts must match the board
    end
    -- a damaged save must not lock the app: drop a saved game that isn't a real position, reset a bad
    -- mode or strength and keep the readable score counts (ktduel trusts all of these)
    do
        local st = K.settings("surakarta")
        for _, k in ipairs{ "mode", "level" } do local v = st:readSetting(k) if v ~= nil and v ~= 1 and v ~= 2 and v ~= 3 then st:delSetting(k) end end
        for _, k in ipairs{ "score_cpu", "score_2p" } do
            local sc = st:readSetting(k)
            if sc ~= nil then
                if type(sc) ~= "table" then sc = {} end
                for i = 1, 3 do if type(sc[i]) ~= "number" or sc[i] < 0 then sc[i] = 0 end end
                st:saveSetting(k, sc)
            end
        end
        local sv = st:readSetting("game")
        if sv ~= nil then
            local ok, good = pcall(okState, type(sv) == "table" and sv.S)
            if not (ok and good) then st:delSetting("game") end
        end
        pcall(st.flush, st)
    end
    D.run{
        app = "surakarta", title = "Surakarta", color = K.C.purple, on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 2, 30, 30 }, noise = 15,
        order = function(s, m) return m.cap and 1 or 0 end,
        rules = "Capture all enemy pieces (or have more when 60 moves pass without a capture).\n\nMoving: one step in any of the 8 directions to an empty point. No capture that way.\n\nCapturing: travel along one of the two coloured circuits — the green one with small corner loops, or the orange one with big loops — any distance, through empty points, and you MUST swing round at least one corner loop before hitting the enemy piece you capture. You can't jump over anything (your own starting point counts as empty).\n\nTap a piece: green dots are steps, orange rings are captures. Then tap the target.",
        new = function()
            local b = D.grid(N, N, nil)
            for c = 1, N do b[1][c] = 2; b[2][c] = 2; b[5][c] = 1; b[6][c] = 1 end
            return { b = b, turn = 1, quiet = 0, n = { 12, 12 } }
        end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return string.format("Blue %d · Red %d", s.n[1], s.n[2]) end,
        paint = function(bb, x, y, w, h, s, ui)
            local cs, ox, oy = geom(w, h)
            local function P(r, c) return x + ox + (c - 1) * cs, y + oy + (r - 1) * cs end
            K.fill(bb, x, y, w, h, K.C.lyellow)
            local function arc(cr, cc, rad, color)
                local cx, cy = P(cr, cc)
                local sx, sy = cc == 1 and 1 or -1, cr == 1 and 1 or -1
                local px, py
                for k = 0, 72 do
                    local a = k / 72 * 2 * math.pi
                    local dx, dy = math.cos(a), math.sin(a)
                    local inside = dx * sx > 0.001 and dy * sy > 0.001
                    local qx, qy = cx + dx * rad * cs, cy + dy * rad * cs
                    if px and not inside then K.line(bb, px, py, qx, qy, 5, color) end
                    if inside then px = nil else px, py = qx, qy end
                end
            end
            for _, corner in ipairs({ { 1, 1 }, { 1, N }, { N, 1 }, { N, N } }) do
                arc(corner[1], corner[2], 1, K.C.green)
                arc(corner[1], corner[2], 2, K.C.orange)
            end
            for i = 1, N do
                local col = (i == 2 or i == 5) and K.C.green or ((i == 3 or i == 4) and K.C.orange or K.GRAY)
                local t = (i == 1 or i == N) and 2 or 5
                local a, b = P(i, 1) local c2 = P(i, N) K.line(bb, a, b, c2, b, t, col)
                a, b = P(1, i) local _, d2 = P(N, i) K.line(bb, a, b, a, d2, t, col)
            end
            local legal = {}
            if ui.sel then for _, m in ipairs(pieceMoves(s.b, ui.sel[1], ui.sel[2], {})) do legal[m[3] * 16 + m[4]] = m.cap and true or false end end
            for r = 1, N do for c = 1, N do
                local cx, cy = P(r, c)
                local p = s.b[r][c]
                if p then D.stone(K, bb, cx, cy, cs * 0.34, COL[p]) end
                local l = legal[r * 16 + c]
                if l ~= nil then if l then D.mark(K, bb, cx, cy, cs * 0.42, K.C.orange) else D.stone(K, bb, cx, cy, cs * 0.14, K.C.green) end end
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.circle(bb, cx, cy, cs * 0.44, K.C.yellow, 6) end
                local m = ui.last
                if m and not m.pass and m[3] == r and m[4] == c then K.circle(bb, cx, cy, cs * 0.1, K.WHITE) end
                if m and not m.pass and m[1] == r and m[2] == c then K.circle(bb, cx, cy, cs * 0.12, K.DARK) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cs, ox, oy = geom(w, h)
            local c = math.floor((tx - ox) / cs + 0.5) + 1
            local r = math.floor((ty - oy) / cs + 0.5) + 1
            if r < 1 or r > N or c < 1 or c > N then return end
            if s.b[r][c] == s.turn then ui.sel = { r, c } return true end
            if ui.sel then
                for _, m in ipairs(pieceMoves(s.b, ui.sel[1], ui.sel[2], {})) do if m[3] == r and m[4] == c then return m end end
            end
            ui.sel = nil
            return true
        end,
    }
end
