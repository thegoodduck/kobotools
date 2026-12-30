-- Alquerque: the medieval Moorish ancestor of draughts, played on a 5×5 web of lines. Jump to capture, chain your jumps.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local N = 5
    local ALL = { { -1, -1 }, { -1, 0 }, { -1, 1 }, { 0, -1 }, { 0, 1 }, { 1, -1 }, { 1, 0 }, { 1, 1 } }
    local function inb(r, c) return r >= 1 and r <= N and c >= 1 and c <= N end
    local function canStep(r, c, d) return d[1] == 0 or d[2] == 0 or (r + c) % 2 == 0 end
    local function jumps(b, r, c, out)
        local p = b[r][c]
        for _, d in ipairs(ALL) do
            if canStep(r, c, d) then
                local mr, mc, tr, tc = r + d[1], c + d[2], r + 2 * d[1], c + 2 * d[2]
                if inb(tr, tc) and b[mr][mc] == 3 - p and not b[tr][tc] then out[#out + 1] = { r, c, tr, tc, cap = true } end
            end
        end
        return out
    end
    local function steps(b, r, c, out)
        local p = b[r][c]
        local fwd = p == 1 and -1 or 1
        for _, d in ipairs(ALL) do
            if d[1] ~= -fwd and canStep(r, c, d) then
                local tr, tc = r + d[1], c + d[2]
                if inb(tr, tc) and not b[tr][tc] then out[#out + 1] = { r, c, tr, tc } end
            end
        end
        return out
    end
    local function moves(s)
        local out = {}
        if s.chain then return jumps(s.b, s.chain[1], s.chain[2], out) end
        for r = 1, N do for c = 1, N do if s.b[r][c] == s.turn then jumps(s.b, r, c, out) end end end
        if #out > 0 then return out end
        for r = 1, N do for c = 1, N do if s.b[r][c] == s.turn then steps(s.b, r, c, out) end end end
        return out
    end
    local function play(s, m)
        local b = D.copy(s.b)
        local p = s.turn
        b[m[3]][m[4]] = p; b[m[1]][m[2]] = nil
        local n = { b = b, turn = 3 - p, quiet = s.quiet + 1, n = { s.n[1], s.n[2] } }
        if m.cap then
            b[(m[1] + m[3]) / 2][(m[2] + m[4]) / 2] = nil
            n.n[3 - p] = n.n[3 - p] - 1
            n.quiet = 0
            if #jumps(b, m[3], m[4], {}) > 0 then n.turn, n.chain = p, { m[3], m[4] } end
        end
        return n
    end
    local function over(s)
        if s.n[1] == 0 then return 2 elseif s.n[2] == 0 then return 1 end
        if s.quiet >= 60 then return s.n[1] > s.n[2] and 1 or (s.n[2] > s.n[1] and 2 or 0) end
    end
    local function eval(s)
        local e = (s.n[1] - s.n[2]) * 10
        for r = 1, N do for c = 1, N do
            local p = s.b[r][c]
            if p == 1 then e = e + (N - r) * 0.3 elseif p == 2 then e = e - (r - 1) * 0.3 end
        end end
        return e
    end
    local function geom(w, h)
        local cs = math.floor(math.min(w, h) / (N + 0.2))
        return cs, math.floor((w - cs * (N - 1)) / 2), math.floor((h - cs * (N - 1)) / 2)
    end
    local COL = { K.C.blue, K.C.red }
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
    fixSave("alquerque", function(s)
        local function cell(v) return v == nil or v == 1 or v == 2 end
        if not okGrid(s.b, N, N, cell) or not okn(s.turn, 1, 2) or not okn(s.quiet, 0, 1e6) then return false end
        if type(s.n) ~= "table" or not okn(s.n[1], 0, 12) or not okn(s.n[2], 0, 12) then return false end
        local ch = s.chain
        return ch == nil or (type(ch) == "table" and okn(ch[1], 1, N) and okn(ch[2], 1, N) and s.b[ch[1]][ch[2]] == s.turn)
    end)
    D.run{
        app = "alquerque", title = "Alquerque", color = K.C.orange, on_close = on_close,
        names = { "Blue", "Red" }, ai = "ab", ai_time = { 0.3, 1.2, 3 }, ai_depth = { 2, 30, 30 }, noise = 15,
        order = function(s, m) return m.cap and 1 or 0 end,
        rules = "Capture all the enemy pieces. Blue starts at the bottom.\n\nMove one step along a line to the next empty point — forwards or sideways, never backwards. Diagonal moves only along the drawn diagonals.\n\nCapture by jumping over an adjacent enemy piece to the empty point straight behind it (any direction, also backwards). Capturing is compulsory, and if the same piece can jump again it must keep jumping.\n\nIf you can't move you lose; after 60 moves without a capture, whoever has more pieces wins.",
        new = function()
            local b = D.grid(N, N, nil)
            for c = 1, N do b[1][c] = 2; b[2][c] = 2; b[4][c] = 1; b[5][c] = 1 end
            b[3][1], b[3][2], b[3][4], b[3][5] = 2, 2, 1, 1
            return { b = b, turn = 1, quiet = 0, n = { 12, 12 } }
        end,
        moves = moves, play = play, over = over, eval = eval,
        status = function(s) return s.chain and "jump again!" or string.format("Blue %d · Red %d", s.n[1], s.n[2]) end,
        paint = function(bb, x, y, w, h, s, ui, ctx)
            local cs, ox, oy = geom(w, h)
            local function P(r, c) return x + ox + (c - 1) * cs, y + oy + (r - 1) * cs end
            K.fill(bb, x, y, w, h, K.C.lbrown)
            for i = 1, N do
                local a, b = P(i, 1) local c2 = P(i, N) K.line(bb, a, b, c2, b, 4, K.C.brown)
                a, b = P(1, i) local _, d2 = P(N, i) K.line(bb, a, b, a, d2, 4, K.C.brown)
            end
            for r = 1, N do for c = 1, N do if (r + c) % 2 == 0 then
                for _, d in ipairs({ { 1, 1 }, { 1, -1 } }) do
                    if inb(r + d[1], c + d[2]) then
                        local x0, y0 = P(r, c) local x1, y1 = P(r + d[1], c + d[2])
                        K.line(bb, x0, y0, x1, y1, 4, K.C.brown)
                    end
                end
            end end end
            local sel = s.chain or ui.sel
            local tg, movable = {}, {}
            if ctx.human(s.turn) and not ctx.thinking() then
                for _, m in ipairs(moves(s)) do
                    movable[m[1] * 16 + m[2]] = true
                    if sel and sel[1] == m[1] and sel[2] == m[2] then tg[m[3] * 16 + m[4]] = m.cap and true or false end
                end
            end
            for r = 1, N do for c = 1, N do
                local cx, cy = P(r, c)
                local p = s.b[r][c]
                if p then D.stone(K, bb, cx, cy, cs * 0.34, COL[p]) end
                if movable[r * 16 + c] and not sel then K.circle(bb, cx, cy, cs * 0.4, K.C.green, 4) end
                local t = tg[r * 16 + c]
                if t ~= nil then D.stone(K, bb, cx, cy, cs * 0.14, t and K.C.orange or K.C.green) end
                if sel and sel[1] == r and sel[2] == c then K.circle(bb, cx, cy, cs * 0.42, K.C.yellow, 6) end
                local m = ui.last
                if m and not m.pass and m[3] == r and m[4] == c then K.circle(bb, cx, cy, cs * 0.1, K.WHITE) end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cs, ox, oy = geom(w, h)
            local c = math.floor((tx - ox) / cs + 0.5) + 1
            local r = math.floor((ty - oy) / cs + 0.5) + 1
            if not inb(r, c) then return end
            local sel = s.chain or ui.sel
            if sel then for _, m in ipairs(moves(s)) do if m[1] == sel[1] and m[2] == sel[2] and m[3] == r and m[4] == c then return m end end end
            if not s.chain and s.b[r][c] == s.turn then ui.sel = { r, c } return true end
            ui.sel = nil
            return true
        end,
    }
end
