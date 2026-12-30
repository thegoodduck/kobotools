-- Hasami Shogi: the Japanese sandwich game. Rook moves, capture by trapping pieces between two of yours
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local N = 9
    local DIRS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
    local function onBoard(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    local CORNERS = { { 1, 1, { 1, 2 }, { 2, 1 } }, { 1, N, { 1, N - 1 }, { 2, N } }, { N, 1, { N, 2 }, { N - 1, 1 } }, { N, N, { N, N - 1 }, { N - 1, N } } }
    -- the enemy pieces a piece of p landing on (r,c) would capture
    local function captures(b, p, r, c)
        local o = 3 - p
        local out = {}
        for _, d in ipairs(DIRS) do
            local line = {}
            local rr, cc = r + d[1], c + d[2]
            while onBoard(rr, cc) and b[rr][cc] == o do line[#line + 1] = { rr, cc }; rr, cc = rr + d[1], cc + d[2] end
            if #line > 0 and onBoard(rr, cc) and b[rr][cc] == p then for _, q in ipairs(line) do out[#out + 1] = q end end
        end
        -- a piece in a corner is taken by holding both squares next to it
        for _, k in ipairs(CORNERS) do
            if b[k[1]][k[2]] == o then
                local a, bq = k[3], k[4]
                local hasA = (a[1] == r and a[2] == c) or b[a[1]][a[2]] == p
                local hasB = (bq[1] == r and bq[2] == c) or b[bq[1]][bq[2]] == p
                local touches = (a[1] == r and a[2] == c) or (bq[1] == r and bq[2] == c)
                if touches and hasA and hasB then out[#out + 1] = { k[1], k[2] } end
            end
        end
        return out
    end
    local cache = setmetatable({}, { __mode = "k" })
    local function movesFor(b, p)
        local out = {}
        for r = 1, N do for c = 1, N do
            if b[r][c] == p then
                for _, d in ipairs(DIRS) do
                    local rr, cc = r + d[1], c + d[2]
                    while onBoard(rr, cc) and b[rr][cc] == 0 do
                        b[r][c] = 0
                        local cap = captures(b, p, rr, cc)
                        b[r][c] = p
                        out[#out + 1] = { r, c, rr, cc, cap = #cap > 0 and cap or nil }
                        rr, cc = rr + d[1], cc + d[2]
                    end
                end
            end
        end end
        return out
    end
    local function moves(s)
        local ms = cache[s]
        if not ms then ms = movesFor(s.b, s.turn); cache[s] = ms end
        return ms
    end
    local function play(s, m)
        local b = D.copy(s.b)
        local p = s.turn
        b[m[1]][m[2]] = 0
        b[m[3]][m[4]] = p
        local n = { s.n[1], s.n[2] }
        for _, q in ipairs(m.cap or {}) do b[q[1]][q[2]] = 0; n[3 - p] = n[3 - p] - 1 end
        return { b = b, turn = 3 - p, ply = s.ply + 1, n = n, goal = s.goal }
    end
    local function over(s)
        if s.goal == "lead3" then
            if s.n[1] - s.n[2] >= 3 then return 1 end
            if s.n[2] - s.n[1] >= 3 then return 2 end
        end
        if s.n[1] <= 1 then return 2 end
        if s.n[2] <= 1 then return 1 end
        if #moves(s) == 0 then return 3 - s.turn end
        if s.ply >= 300 then return s.n[1] > s.n[2] and 1 or (s.n[2] > s.n[1] and 2 or 0) end
    end
    -- material first; then pieces under threat of capture next move, and room to move
    local function eval(s)
        local v = (s.n[1] - s.n[2]) * 100
        if s.goal == "lead3" then v = v * 1.5 end
        local mine, theirs = #movesFor(s.b, s.turn), #movesFor(s.b, 3 - s.turn)
        local mob = (mine - theirs) * 0.5
        return v + (s.turn == 1 and mob or -mob)
    end
    local function geom(w, h)
        local cell = math.floor(math.min(w - 20, h - 20) / N)
        return cell, math.floor((w - cell * N) / 2), math.floor((h - cell * N) / 2)
    end
    local COL = { K.rgb(0x22, 0x22, 0x28), K.C.red }
    -- a damaged saved file must not stop the app from opening: ktduel resumes whatever it reads, so a bad
    -- saved game is dropped here for a new one, bad settings go back to defaults, the score keeps its readable counts
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local function okGrid(b, R, C, okv)
        if type(b) ~= "table" then return false end
        for r = 1, R do
            if type(b[r]) ~= "table" then return false end
            for c = 1, C do if not okv(b[r][c]) then return false end end
        end
        return true
    end
    local function fixSave(app, okGame)
        local st, bad = K.settings(app), false
        local function chk(k, ok) local v = st:readSetting(k) if v ~= nil and not ok(v) then st:delSetting(k); bad = true end end
        chk("mode", function(v) return okn(v, 1, 3) end)
        chk("level", function(v) return okn(v, 1, 3) end)
        for _, k in ipairs({ "score_cpu", "score_2p" }) do
            local v = st:readSetting(k)
            if v ~= nil then
                local t = type(v) == "table" and v or {}
                local f = { 0, 0, 0 }
                for i = 1, 3 do if okn(t[i], 0, 1e9) then f[i] = t[i] end end
                if type(v) ~= "table" or f[1] ~= v[1] or f[2] ~= v[2] or f[3] ~= v[3] then st:saveSetting(k, f); bad = true end
            end
        end
        chk("game", function(v) if type(v) ~= "table" or type(v.S) ~= "table" then return false end local ok, r = pcall(okGame, v.S) return ok and r end)
        if bad then st:flush() end
    end
    fixSave("hasami", function(s)
        local function cell(v) return v == 0 or v == 1 or v == 2 end
        if not okGrid(s.b, N, N, cell) or not okn(s.turn, 1, 2) or not okn(s.ply, 0, 1e6) then return false end
        if type(s.n) ~= "table" or not okn(s.n[1], 0, N) or not okn(s.n[2], 0, N) then return false end
        return s.goal == nil or s.goal == "all" or s.goal == "lead3"
    end)
    D.run{
        app = "hasami", title = "Hasami Shogi", color = K.rgb(0x8A, 0x5A, 0x2A), on_close = on_close,
        names = { "Black", "Red" }, ai = "ab", ai_time = { 0.4, 1.2, 3 }, ai_depth = { 1, 30, 30 }, noise = 60,
        options = { { key = "goal", label = "To win", choices = { "Leave the enemy one piece", "Lead by three pieces" }, values = { "all", "lead3" }, default = 1 } },
        order = function(s, m) return m.cap and #m.cap * 10 or 0 end,
        rules = "Each side has nine pieces on its back row. Black moves first.\n\nA piece moves any number of empty squares in a straight line, up, down, left or right (like a rook in chess). No jumping.\n\nCapture by sandwiching: when your move traps one or more enemy pieces in a straight line between the piece you moved and another of yours, they are taken. A whole row of enemy pieces can be trapped at once. Moving in between two enemy pieces yourself is safe.\n\nA piece in a corner is taken by occupying the two squares beside it.\n\nWin by reducing the enemy to a single piece (or, with Setup…, by leading by three pieces). A side that can't move loses. After 300 moves the side with more pieces wins.\n\nTap one of your pieces, then where it goes.",
        new = function(opt)
            local b = D.grid(N, N, 0)
            for c = 1, N do b[N][c] = 1; b[1][c] = 2 end
            return { b = b, turn = 1, ply = 0, n = { N, N }, goal = opt.goal or "all" }
        end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return string.format("Black %d · Red %d", s.n[1], s.n[2]) end,
        result_text = function(s, r, ctx)
            local who = r == 0 and "Draw" or (ctx.mode() == 3 and (r == 1 and "Black wins" or "Red wins") or (ctx.human(r) and "You win! ★" or "The computer wins"))
            return string.format("%s · Black %d – Red %d", who, s.n[1], s.n[2])
        end,
        paint = function(bb, x, y, w, h, s, ui)
            local cell, ox, oy = geom(w, h)
            K.fill(bb, x, y, w, h, K.rgb(0xF2, 0xE2, 0xB8))
            local dest, capAt = {}, {}
            if ui.sel then
                for _, m in ipairs(moves(s)) do
                    if m[1] == ui.sel[1] and m[2] == ui.sel[2] then dest[m[3] * 16 + m[4]] = m.cap and 2 or 1 end
                end
            end
            local last = ui.last
            if last and not last.pass then for _, q in ipairs(last.cap or {}) do capAt[q[1] * 16 + q[2]] = true end end
            -- grid lines
            local lc = K.rgb(0x8A, 0x6A, 0x3A)
            for k = 0, N do
                K.fill(bb, x + ox + k * cell - 1, y + oy, 3, N * cell, lc)
                K.fill(bb, x + ox, y + oy + k * cell - 1, N * cell, 3, lc)
            end
            K.border(bb, x + ox - 4, y + oy - 4, N * cell + 8, N * cell + 8, 4, K.C.brown)
            for r = 1, N do for c = 1, N do
                local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
                local mid = math.floor(cell / 2)
                local v = s.b[r][c]
                if last and not last.pass and ((last[3] == r and last[4] == c) or (last[1] == r and last[2] == c)) then
                    K.rbox(bb, cx + 4, cy + 4, cell - 8, cell - 8, false, K.C.purple, 3, 6)
                end
                if capAt[r * 16 + c] then K.drawText(bb, "×", math.floor(cell * 0.6), cx, cy, cell, cell, K.C.red, true) end
                if v == 1 or v == 2 then
                    -- a shogi-style pentagon pointing at the enemy
                    local hw, top, bot = cell * 0.36, cell * 0.12, cell * 0.88
                    local pts
                    if v == 1 then pts = { cx + mid, cy + top, cx + mid + hw, cy + cell * 0.3, cx + mid + hw * 0.85, cy + bot, cx + mid - hw * 0.85, cy + bot, cx + mid - hw, cy + cell * 0.3 }
                    else pts = { cx + mid, cy + bot, cx + mid + hw, cy + cell * 0.7, cx + mid + hw * 0.85, cy + top, cx + mid - hw * 0.85, cy + top, cx + mid - hw, cy + cell * 0.7 } end
                    K.poly(bb, pts, COL[v])
                    K.drawText(bb, v == 1 and "歩" or "と", math.floor(cell * 0.36), cx, cy + (v == 1 and cell * 0.08 or -cell * 0.04), cell, cell, K.WHITE, true)
                    if ui.sel and ui.sel[1] == r and ui.sel[2] == c then K.circle(bb, cx + mid, cy + mid, math.floor(cell * 0.46), K.C.yellow, 5) end
                end
                local d = dest[r * 16 + c]
                if d then K.circle(bb, cx + mid, cy + mid, math.floor(cell * (d == 2 and 0.18 or 0.12)), d == 2 and K.C.orange or K.C.green) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cell, ox, oy = geom(w, h)
            local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
            if not onBoard(r, c) then return end
            if s.b[r][c] == s.turn then
                if ui.sel and ui.sel[1] == r and ui.sel[2] == c then ui.sel = nil else ui.sel = { r, c } end
                return true
            end
            if ui.sel then
                for _, m in ipairs(moves(s)) do
                    if m[1] == ui.sel[1] and m[2] == ui.sel[2] and m[3] == r and m[4] == c then ui.sel = nil return m end
                end
            end
            ui.sel = nil
            return true
        end,
    }
end
