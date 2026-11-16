-- Capture Five: five-in-a-row where you can also snip off pairs of enemy stones. Five in a row or five captures wins.
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.capturefive = function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local DIRS = { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 } }
    local ALL8 = { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 }, { 0, -1 }, { -1, 0 }, { -1, -1 }, { -1, 1 } }
    local function at(b, N, r, c) if r < 1 or r > N or c < 1 or c > N then return 0 end return b[r][c] end
    local function lineLen(b, N, r, c, p, d)
        local n = 1
        local rr, cc = r + d[1], c + d[2]
        while at(b, N, rr, cc) == p do n = n + 1; rr, cc = rr + d[1], cc + d[2] end
        rr, cc = r - d[1], c - d[2]
        while at(b, N, rr, cc) == p do n = n + 1; rr, cc = rr - d[1], cc - d[2] end
        return n
    end
    local function capsAt(b, N, r, c, p)
        local o, out = 3 - p, {}
        for _, d in ipairs(ALL8) do
            if at(b, N, r + d[1], c + d[2]) == o and at(b, N, r + 2 * d[1], c + 2 * d[2]) == o and at(b, N, r + 3 * d[1], c + 3 * d[2]) == p then
                out[#out + 1] = d
            end
        end
        return out
    end
    local function moves(s)
        local out = {}
        for r = 1, s.n do for c = 1, s.n do if not s.b[r][c] then out[#out + 1] = { r, c } end end end
        return out
    end
    local function play(s, m)
        local b, N, p = D.copy(s.b), s.n, s.turn
        local r, c = m[1], m[2]
        b[r][c] = p
        local caps = { s.caps[1], s.caps[2] }
        local gone = {}
        for _, d in ipairs(capsAt(b, N, r, c, p)) do
            b[r + d[1]][c + d[2]] = nil; b[r + 2 * d[1]][c + 2 * d[2]] = nil
            gone[#gone + 1] = { r + d[1], c + d[2] }; gone[#gone + 1] = { r + 2 * d[1], c + 2 * d[2] }
            caps[p] = caps[p] + 1
        end
        return { b = b, n = N, turn = 3 - p, caps = caps, last = { r, c }, gone = gone, ply = s.ply + 1 }
    end
    local function over(s)
        for p = 1, 2 do if s.caps[p] >= 5 then return p end end
        if s.last then
            local p = s.b[s.last[1]][s.last[2]]
            for _, d in ipairs(DIRS) do if lineLen(s.b, s.n, s.last[1], s.last[2], p, d) >= 5 then return p end end
        end
        if s.ply >= s.n * s.n then return 0 end
    end
    local ATT = { [0] = 1, 6, 35, 220, 50000 }
    local DEF = { [0] = 1, 4, 25, 900, 20000 }
    local function score(s, r, c, p)
        local b, N, o = s.b, s.n, 3 - s.turn
        local sc = 0
        for _, d in ipairs(DIRS) do
            for off = 0, 4 do
                local sr, sc0 = r - d[1] * off, c - d[2] * off
                local er, ec = sr + d[1] * 4, sc0 + d[2] * 4
                if sr >= 1 and sr <= N and er >= 1 and er <= N and sc0 >= 1 and sc0 <= N and ec >= 1 and ec <= N then
                    local mine, theirs = 0, 0
                    for k = 0, 4 do
                        local v = b[sr + d[1] * k][sc0 + d[2] * k]
                        if v == p then mine = mine + 1 elseif v == o then theirs = theirs + 1 end
                    end
                    if theirs == 0 then sc = sc + ATT[mine] end
                    if mine == 0 then sc = sc + DEF[theirs] end
                end
            end
        end
        -- captures we make, captures we prevent, pairs we expose
        local nc = #capsAt(b, N, r, c, p)
        sc = sc + nc * (s.caps[p] + nc >= 5 and 1e6 or 700 + s.caps[p] * 150)
        local threat = #capsAt(b, N, r, c, o)
        sc = sc + threat * (s.caps[o] + threat >= 5 and 4e5 or 500 + s.caps[o] * 150)
        for _, d in ipairs(ALL8) do
            if at(b, N, r + d[1], c + d[2]) == p then
                local behind, beyond = at(b, N, r - d[1], c - d[2]), at(b, N, r + 2 * d[1], c + 2 * d[2])
                if (behind == o and beyond == nil) or (behind == nil and beyond == o) then sc = sc - 350 end
            end
        end
        return sc
    end
    local function ai(s, level)
        local b, N, p = s.b, s.n, s.turn
        if s.ply == 0 then local m = math.ceil(N / 2) return { m, m } end
        local best, bv = nil, -math.huge
        for r = 1, N do for c = 1, N do if not b[r][c] then
            local close = false
            for rr = math.max(1, r - 2), math.min(N, r + 2) do for cc = math.max(1, c - 2), math.min(N, c + 2) do if b[rr][cc] then close = true end end end
            if close then
                local v = score(s, r, c, p)
                b[r][c] = p
                for _, d in ipairs(DIRS) do if lineLen(b, N, r, c, p, d) >= 5 then v = v + 1e7 end end
                b[r][c] = nil
                if level == 1 then v = v * (0.5 + math.random()) + math.random() * 40 elseif level == 2 then v = v * (0.9 + math.random() * 0.2) else v = v + math.random() end
                if v > bv then bv, best = v, { r, c } end
            end
        end end end
        return best or moves(s)[1]
    end
    local COL = { K.BLACK, K.WHITE }
    local function geom(w, h, N)
        local cs = math.floor(math.min(w, h * 0.88) / N)
        return cs, math.floor((w - cs * (N - 1)) / 2), math.floor(cs * 0.6)
    end
    D.run{
        app = "capturefive", title = "Capture Five", color = K.C.teal, on_close = on_close, square = false,
        names = { "Black", "White" }, ai = ai,
        options = { { key = "n", label = "Board", choices = { "13×13", "15×15", "19×19" }, values = { 13, 15, 19 }, default = 1 } },
        rules = "Win with FIVE in a row (across, down or diagonally) — or by capturing five pairs.\n\nCapture: if you place a stone so that exactly two enemy stones sit in a line between it and another of your stones (● ○ ○ ●), those two are removed. You can capture in several directions at once.\n\nPlaying into a gap between two enemy stones is safe — captures only happen when the capturing player places the outer stone.\n\nTap an empty point to place a stone.",
        new = function(opt) return { b = D.grid(opt.n, opt.n, nil), n = opt.n, turn = 1, caps = { 0, 0 }, ply = 0 } end,
        moves = moves, play = play, over = over,
        status = function(s) return string.format("captures ● %d/5  ○ %d/5", s.caps[1], s.caps[2]) end,
        paint = function(bb, x, y, w, h, s, ui)
            local N = s.n
            local cs, ox, oy = geom(w, h, N)
            local function P(r, c) return x + ox + (c - 1) * cs, y + oy + (r - 1) * cs end
            K.fill(bb, x, y, w, h, K.C.lteal)
            K.fill(bb, x + ox - cs / 2, y + oy - cs / 2, cs * N, cs * N, K.C.wood)
            for i = 1, N do
                local a, b = P(i, 1) local c2 = P(i, N) K.line(bb, a, b, c2, b, 2, K.BLACK)
                a, b = P(1, i) local _, d2 = P(N, i) K.line(bb, a, b, a, d2, 2, K.BLACK)
            end
            for r = 1, N do for c = 1, N do
                local p = s.b[r][c]
                if p then
                    local a, b = P(r, c)
                    D.stone(K, bb, a, b, cs * 0.46, COL[p])
                    if s.last and s.last[1] == r and s.last[2] == c then K.circle(bb, a, b, cs * 0.14, K.C.red) end
                end
            end end
            for _, g in ipairs(s.gone or {}) do local a, b = P(g[1], g[2]) K.drawText(bb, "✕", math.floor(cs * 0.6), a - cs / 2, b - cs / 2, cs, cs, K.C.red, true) end
            -- captured pairs tally
            local ty = y + oy + N * cs
            for p = 1, 2 do
                local tx = x + (p == 1 and 20 or w / 2 + 20)
                K.drawTextL(bb, p == 1 and "Black's captures:" or "White's captures:", math.floor(cs * 0.4), tx, ty, K.BLACK, true)
                for k = 1, 5 do
                    local cx = tx + (k - 1) * cs * 0.75 + cs * 0.3
                    if k <= s.caps[p] then D.stone(K, bb, cx, ty + cs * 1.0, cs * 0.28, COL[3 - p]) else K.circle(bb, cx, ty + cs * 1.0, cs * 0.28, K.GRAY, 2) end
                end
            end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cs, ox, oy = geom(w, h, s.n)
            local c = math.floor((tx - ox) / cs + 0.5) + 1
            local r = math.floor((ty - oy) / cs + 0.5) + 1
            if r >= 1 and r <= s.n and c >= 1 and c <= s.n and not s.b[r][c] then return { r, c } end
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_capturefive", is_doc_only = false }
