-- Futoshiki: Latin-square logic puzzle with greater-than signs, 4x4 to 7x7
-- ENGINE START
local function futShuffle(t) for i = #t, 2, -1 do local j = math.random(i); t[i], t[j] = t[j], t[i] end return t end
-- a random Latin square
local function futLatin(n)
    local s = {}
    local function ok(r, c, v) for i = 1, c - 1 do if s[r][i] == v then return false end end for i = 1, r - 1 do if s[i][c] == v then return false end end return true end
    local function rec(k)
        if k > n * n then return true end
        local r, c = math.floor((k - 1) / n) + 1, (k - 1) % n + 1
        if c == 1 then s[r] = {} end
        local vals = {} for v = 1, n do vals[v] = v end
        futShuffle(vals)
        for _, v in ipairs(vals) do if ok(r, c, v) then s[r][c] = v; if rec(k + 1) then return true end end end
        s[r][c] = nil
        return false
    end
    rec(1)
    return s
end
-- count fillings of g (0 = empty) that keep the Latin rule and the signs, up to limit; also returns
-- one filling that differs from `avoid` (when given), so the caller can see where answers part
local function futCount(N, g, hs, vs, limit, avoid)
    local a = {}
    for r = 1, N do a[r] = {} for c = 1, N do a[r][c] = g[r][c] or 0 end end
    local count, other = 0, nil
    local function fits(r, c, v)
        for i = 1, N do
            if i ~= c and a[r][i] == v then return false end
            if i ~= r and a[i][c] == v then return false end
        end
        local function rel(sign, x, y) -- sign 1: x < y, 2: x > y; unknown neighbours pass
            if not sign or x == 0 or y == 0 then return true end
            return (sign == 1) == (x < y)
        end
        if c > 1 and not rel(hs[r][c - 1], a[r][c - 1], v) then return false end
        if c < N and not rel(hs[r][c], v, a[r][c + 1]) then return false end
        if r > 1 and not rel(vs[r - 1][c], a[r - 1][c], v) then return false end
        if r < N and not rel(vs[r][c], v, a[r + 1][c]) then return false end
        return true
    end
    for r = 1, N do for c = 1, N do if a[r][c] > 0 and not fits(r, c, a[r][c]) then return 0 end end end
    local function rec()
        -- the empty cell with the fewest choices
        local br, bc, bl
        for r = 1, N do for c = 1, N do if a[r][c] == 0 then
            local l = {}
            for v = 1, N do if fits(r, c, v) then l[#l + 1] = v end end
            if #l == 0 then return end
            if not bl or #l < #bl then br, bc, bl = r, c, l end
        end end end
        if not br then
            count = count + 1
            if avoid and not other then
                for r = 1, N do for c = 1, N do if a[r][c] ~= avoid[r][c] then
                    other = {}
                    for rr = 1, N do other[rr] = {} for cc = 1, N do other[rr][cc] = a[rr][cc] end end
                    return
                end end end
            end
            return
        end
        for _, v in ipairs(bl) do
            a[br][bc] = v
            rec()
            if count >= limit then break end
        end
        a[br][bc] = 0
    end
    rec()
    return count, other
end
-- a puzzle with one answer: random signs and givens, then givens from the answer where a second answer differs
local function futMake(N)
    local sol = futLatin(N)
    local hs, vs, g, given = {}, {}, {}, {}
    for r = 1, N do
        hs[r], vs[r], g[r], given[r] = {}, {}, {}, {}
        for c = 1, N do
            g[r][c] = 0
            if c < N and math.random() < 0.35 then hs[r][c] = sol[r][c] < sol[r][c + 1] and 1 or 2 end
            if r < N and math.random() < 0.35 then vs[r][c] = sol[r][c] < sol[r + 1][c] and 1 or 2 end
        end
    end
    local ngiven = math.floor(N * N * 0.18)
    for _ = 1, ngiven do local r, c = math.random(N), math.random(N); g[r][c] = sol[r][c]; given[r][c] = true end
    for _ = 1, N * N do
        local n, other = futCount(N, g, hs, vs, 2, sol)
        if n <= 1 or not other then break end
        local diff = {}
        for r = 1, N do for c = 1, N do if other[r][c] ~= sol[r][c] then diff[#diff + 1] = { r, c } end end end
        local p = diff[math.random(#diff)]
        g[p[1]][p[2]] = sol[p[1]][p[2]]; given[p[1]][p[2]] = true
    end
    return sol, g, given, hs, vs
end
-- is g a full grid with each number once per row and column, and every sign right?
local function futDone(N, g, hs, vs)
    for r = 1, N do
        local sr, sc = {}, {}
        for c = 1, N do
            local a, b = g[r][c], g[c][r]
            if type(a) ~= "number" or a < 1 or a > N or sr[a] or type(b) ~= "number" or b < 1 or b > N or sc[b] then return false end
            sr[a], sc[b] = true, true
            if hs[r][c] and ((hs[r][c] == 1) ~= (g[r][c] < g[r][c + 1])) then return false end
            if vs[r][c] and ((vs[r][c] == 1) ~= (g[r][c] < g[r + 1][c])) then return false end
        end
    end
    return true
end
-- ENGINE END
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("futoshiki")
    local N = st:readSetting("n", 5)
    if type(N) ~= "number" or N % 1 ~= 0 or N < 4 or N > 7 then N = 5 end -- a damaged setting must not stop the app from opening
    local sol, g, given, hs, vs, G -- hs[r][c]: relation between (r,c) and (r,c+1): 1 '<', 2 '>'
    local function setup()
        -- signs and givens with exactly one answer, so it can be reasoned out without guessing
        sol, g, given, hs, vs = futMake(N)
    end
    local function done() return futDone(N, g, hs, vs) end
    local function status() G.set(done() and "Solved! Tap New" or (N .. "×" .. N .. " — tap a cell to cycle 1…" .. N)) end
    local function geo(w, h)
        local S = math.min(w, h)
        local cell = math.floor(S / (N + (N - 1) * 0.45))
        local gap = math.floor(cell * 0.45)
        return cell, gap, math.floor((w - (N * cell + (N - 1) * gap)) / 2), math.floor((h - (N * cell + (N - 1) * gap)) / 2)
    end
    local function paint(bb, x, y, w, h)
        local cell, gap, ox, oy = geo(w, h)
        for r = 1, N do for c = 1, N do
            local cx, cy = x + ox + (c - 1) * (cell + gap), y + oy + (r - 1) * (cell + gap)
            K.rbox(bb, cx, cy, cell, cell, given[r][c] and K.C.lblue or (g[r][c] > 0 and K.C.lyellow or K.WHITE), K.BLACK, 3, 10)
            if g[r][c] > 0 then K.drawText(bb, g[r][c], math.floor(cell * 0.6), cx, cy, cell, cell, given[r][c] and K.C.navy or K.BLACK, true) end
            if hs[r][c] then K.drawText(bb, hs[r][c] == 1 and "<" or ">", math.floor(gap * 0.9), cx + cell, cy, gap, cell, K.C.red, true) end
            if vs[r][c] then K.drawText(bb, vs[r][c] == 1 and "∧" or "∨", math.floor(gap * 0.9), cx, cy + cell, cell, gap, K.C.red, true) end
        end end
    end
    local function tap(tx, ty)
        local cell, gap, ox, oy = geo(G.bw, G.bh)
        local c = math.floor((tx - ox) / (cell + gap)) + 1
        local r = math.floor((ty - oy) / (cell + gap)) + 1
        if r < 1 or r > N or c < 1 or c > N or given[r][c] then return end
        g[r][c] = (g[r][c] + 1) % (N + 1)
        status(); G.redraw(done())
    end
    setup()
    local function size(n) return { text = n .. "×" .. n, callback = function() N = n; st:saveSetting("n", n); st:flush(); setup(); status(); G.redraw(true) end } end
    local U = K.undo(function() return { g } end)
    G = K.game{ keep = { app = "futoshiki",
        get = function() if done() then return nil end return { N = N, sol = sol, g = g, given = given, hs = hs, vs = vs } end,
        set = function(t) if t.N ~= N or type(t.g) ~= "table" or type(t.sol) ~= "table" or #t.g ~= N then return false end sol, g, given, hs, vs = t.sol, t.g, t.given or {}, t.hs or {}, t.vs or {}; for r = 1, N do given[r] = given[r] or {}; hs[r] = hs[r] or {}; vs[r] = vs[r] or {} end end },
        title = "Futoshiki", color = K.C.red, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "New", callback = function() setup(); status(); G.redraw(true) end }, size(4), size(5), size(6), size(7),
          { text = "↶", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "?", callback = function() K.viewer("Futoshiki", "Fill the grid so every row and column contains 1…N once. The < > ∧ ∨ signs between cells must hold (∧ means the upper cell is smaller). Blue cells are given.") end } } } }
    status(); G.show()
end
