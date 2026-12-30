-- Connect6: like five-in-a-row, but you place TWO stones a turn and need six. Fair, sharp and fast.
return function(on_close)
    local K = require("ktkit")
    local D = require("ktduel")
    local L = 6
    local DIRS = { { 0, 1 }, { 1, 0 }, { 1, 1 }, { 1, -1 } }
    local function lineLen(b, N, r, c, p, d)
        local n = 1
        local rr, cc = r + d[1], c + d[2]
        while rr >= 1 and rr <= N and cc >= 1 and cc <= N and b[rr][cc] == p do n = n + 1; rr, cc = rr + d[1], cc + d[2] end
        rr, cc = r - d[1], c - d[2]
        while rr >= 1 and rr <= N and cc >= 1 and cc <= N and b[rr][cc] == p do n = n + 1; rr, cc = rr - d[1], cc - d[2] end
        return n
    end
    local function near(b, N, r, c, k)
        for rr = math.max(1, r - k), math.min(N, r + k) do for cc = math.max(1, c - k), math.min(N, c + k) do if b[rr][cc] then return true end end end
        return false
    end
    local function moves(s)
        local out = {}
        for r = 1, s.n do for c = 1, s.n do if not s.b[r][c] then out[#out + 1] = { r, c } end end end
        return out
    end
    local function play(s, m)
        local b = D.copy(s.b)
        b[m[1]][m[2]] = s.turn
        local n = { b = b, n = s.n, turn = s.turn, left = s.left - 1, last = { m[1], m[2] }, placed = s.placed + 1, prev = s.left == 1 and s.mine or nil }
        n.mine = s.left == 2 and { m[1], m[2] } or nil
        if n.left == 0 then n.turn, n.left = 3 - s.turn, 2 end
        return n
    end
    local function over(s)
        if s.last then
            local p = s.b[s.last[1]][s.last[2]]
            for _, d in ipairs(DIRS) do if lineLen(s.b, s.n, s.last[1], s.last[2], p, d) >= L then return p end end
        end
        if s.placed >= s.n * s.n then return 0 end
    end
    local ATT = { [0] = 1, 4, 18, 70, 900, 200000 }
    local DEF = { [0] = 1, 3, 14, 60, 30000, 30000 }
    local function score(b, N, r, c, p)
        local o = 3 - p
        local sc = 0
        for _, d in ipairs(DIRS) do
            for off = 0, L - 1 do
                local sr, sc0 = r - d[1] * off, c - d[2] * off
                local er, ec = sr + d[1] * (L - 1), sc0 + d[2] * (L - 1)
                if sr >= 1 and sr <= N and er >= 1 and er <= N and sc0 >= 1 and sc0 <= N and ec >= 1 and ec <= N then
                    local mine, theirs = 0, 0
                    for k = 0, L - 1 do
                        local v = b[sr + d[1] * k][sc0 + d[2] * k]
                        if v == p then mine = mine + 1 elseif v == o then theirs = theirs + 1 end
                    end
                    if theirs == 0 then sc = sc + ATT[mine] end
                    if mine == 0 then sc = sc + DEF[theirs] end
                end
            end
        end
        return sc
    end
    -- threats of p: windows of six with >= 4 of p's stones and none of the opponent's.
    -- returns how many stones the opponent needs to block them all (greedy cover).
    local function blockers(b, N, p)
        local wins = {}
        for r = 1, N do for c = 1, N do for _, d in ipairs(DIRS) do
            local er, ec = r + d[1] * (L - 1), c + d[2] * (L - 1)
            if er >= 1 and er <= N and ec >= 1 and ec <= N then
                local mine, bad, empt = 0, false, {}
                for k = 0, L - 1 do
                    local rr, cc = r + d[1] * k, c + d[2] * k
                    local v = b[rr][cc]
                    if v == p then mine = mine + 1 elseif v then bad = true break else empt[#empt + 1] = rr * 32 + cc end
                end
                if not bad and mine >= 4 then wins[#wins + 1] = empt end
            end
        end end end
        local need = 0
        while #wins > 0 and need < 4 do
            local cnt, best, bn = {}, nil, 0
            for _, w in ipairs(wins) do for _, e in ipairs(w) do cnt[e] = (cnt[e] or 0) + 1; if cnt[e] > bn then bn, best = cnt[e], e end end end
            local rest = {}
            for _, w in ipairs(wins) do
                local hit = false
                for _, e in ipairs(w) do if e == best then hit = true end end
                if not hit then rest[#rest + 1] = w end
            end
            wins, need = rest, need + 1
        end
        return need
    end
    local function candidates(b, N, p, k)
        local list = {}
        for r = 1, N do for c = 1, N do if not b[r][c] and near(b, N, r, c, 2) then
            list[#list + 1] = { r, c, v = score(b, N, r, c, p) }
        end end end
        table.sort(list, function(a, z) return a.v > z.v end)
        while #list > k do list[#list] = nil end
        return list
    end
    local function ai(s, level)
        local b, N, p, o = s.b, s.n, s.turn, 3 - s.turn
        if s.placed == 0 then local m = math.ceil(N / 2) return { m, m } end
        -- immediate win: a window of six we can complete with the stones we have left
        if level >= 2 or math.random() < 0.6 then
            for r = 1, N do for c = 1, N do for _, d in ipairs(DIRS) do
                local er, ec = r + d[1] * (L - 1), c + d[2] * (L - 1)
                if er >= 1 and er <= N and ec >= 1 and ec <= N then
                    local mine, theirs, empty = 0, 0, nil
                    for k = 0, L - 1 do
                        local v = b[r + d[1] * k][c + d[2] * k]
                        if v == p then mine = mine + 1 elseif v then theirs = theirs + 1 else empty = { r + d[1] * k, c + d[2] * k } end
                    end
                    if theirs == 0 and mine >= L - s.left and empty then return empty end
                end
            end end end
        end
        if level == 1 then
            local list = candidates(b, N, p, 6)
            local m = list[math.random(math.min(#list, 3))]
            return m and { m[1], m[2] } or moves(s)[1]
        end
        local K1 = level == 3 and 10 or 6
        local best, bv = nil, -math.huge
        for _, a in ipairs(candidates(b, N, p, K1)) do
            b[a[1]][a[2]] = p
            local v
            if s.left == 2 then
                v = -math.huge
                for _, z in ipairs(candidates(b, N, p, K1)) do
                    b[z[1]][z[2]] = p
                    local x = a.v + z.v * 0.8 + math.min(blockers(b, N, p), 3) * 40000 - blockers(b, N, o) * 200000
                    b[z[1]][z[2]] = nil
                    if x > v then v = x end
                end
            else
                v = a.v + math.min(blockers(b, N, p), 3) * 40000 - blockers(b, N, o) * 200000
            end
            b[a[1]][a[2]] = nil
            v = v + math.random() * (level == 2 and 50 or 1)
            if v > bv then bv, best = v, { a[1], a[2] } end
        end
        return best or moves(s)[1]
    end
    local COL = { K.BLACK, K.WHITE }
    local function okState(s)
        local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
        local function okPt(p) return p == nil or (type(p) == "table" and okn(p[1], 1, s.n) and okn(p[2], 1, s.n)) end
        if type(s) ~= "table" or type(s.b) ~= "table" or (s.n ~= 13 and s.n ~= 15 and s.n ~= 19) then return false end
        if not okn(s.turn, 1, 2) or not okn(s.left, 1, 2) or not okn(s.placed, 0, s.n * s.n) then return false end
        if not okPt(s.last) or not okPt(s.mine) or not okPt(s.prev) then return false end
        for r = 1, s.n do
            if type(s.b[r]) ~= "table" then return false end
            for c = 1, s.n do local v = s.b[r][c] if v ~= nil and v ~= 1 and v ~= 2 then return false end end
        end
        return true
    end
    local function geom(w, h, N)
        local cs = math.floor(math.min(w, h) / N)
        return cs, math.floor((w - cs * (N - 1)) / 2), math.floor((h - cs * (N - 1)) / 2)
    end
    -- a damaged save must not lock the app: drop a saved game that isn't a real position, reset a bad
    -- mode or strength and keep the readable score counts (ktduel trusts all of these)
    do
        local st = K.settings("connect6")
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
        app = "connect6", title = "Connect6", color = K.C.brown, on_close = on_close,
        names = { "Black", "White" }, ai = ai,
        options = { { key = "n", label = "Board", choices = { "13×13", "15×15", "19×19 (classic)" }, values = { 13, 15, 19 }, default = 2 } },
        rules = "Get SIX (or more) stones in a row — across, down or diagonally.\n\nBlack places one stone to start; after that each player places TWO stones per turn. Because every turn adds two stones, nobody keeps the first-move advantage for long.\n\nTip: four in a row with both ends open can't be stopped by a single stone, but your opponent also has two stones to block with…\n\nTap an empty point to place a stone (the status line says how many you have left this turn).",
        new = function(opt) return { b = D.grid(opt.n, opt.n, nil), n = opt.n, turn = 1, left = 1, placed = 0 } end,
        moves = moves, play = play, over = over,
        status = function(s) return s.left == 2 and "2 stones to place" or "1 more stone" end,
        paint = function(bb, x, y, w, h, s, ui)
            local N = s.n
            local cs, ox, oy = geom(w, h, N)
            local function P(r, c) return x + ox + (c - 1) * cs, y + oy + (r - 1) * cs end
            K.fill(bb, x, y, w, h, K.C.wood)
            for i = 1, N do
                local a, b = P(i, 1) local c2 = P(i, N) K.line(bb, a, b, c2, b, 2, K.BLACK)
                a, b = P(1, i) local _, d2 = P(N, i) K.line(bb, a, b, a, d2, 2, K.BLACK)
            end
            local m = math.ceil(N / 2)
            for _, q in ipairs({ { m, m }, { 4, 4 }, { 4, N - 3 }, { N - 3, 4 }, { N - 3, N - 3 } }) do local a, b = P(q[1], q[2]) K.circle(bb, a, b, 5, K.BLACK) end
            for r = 1, N do for c = 1, N do
                local p = s.b[r][c]
                if p then
                    local a, b = P(r, c)
                    D.stone(K, bb, a, b, cs * 0.46, COL[p])
                    local recent = (s.last and s.last[1] == r and s.last[2] == c) or (s.mine and s.mine[1] == r and s.mine[2] == c) or (s.prev and s.prev[1] == r and s.prev[2] == c)
                    if recent then K.circle(bb, a, b, cs * 0.14, K.C.red) end
                end
            end end
        end,
        tap = function(s, ui, tx, ty, w, h)
            local cs, ox, oy = geom(w, h, s.n)
            local c = math.floor((tx - ox) / cs + 0.5) + 1
            local r = math.floor((ty - oy) / cs + 0.5) + 1
            if r >= 1 and r <= s.n and c >= 1 and c <= s.n and not s.b[r][c] then return { r, c } end
        end,
    }
end
