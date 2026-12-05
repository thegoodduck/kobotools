-- Futoshiki: Latin-square logic puzzle with greater-than signs, 4x4 to 7x7
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.futoshiki = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("futoshiki")
    local N = st:readSetting("n", 5)
    local sol, g, given, hs, vs, G -- hs[r][c]: relation between (r,c) and (r,c+1): 1 '<', 2 '>'
    local function latin(n)
        local s = {}
        local function ok(r, c, v) for i = 1, c - 1 do if s[r][i] == v then return false end end for i = 1, r - 1 do if s[i][c] == v then return false end end return true end
        local function rec(k)
            if k > n * n then return true end
            local r, c = math.floor((k - 1) / n) + 1, (k - 1) % n + 1
            if c == 1 then s[r] = {} end
            local vals = {} for v = 1, n do vals[v] = v end
            K.shuffle(vals)
            for _, v in ipairs(vals) do if ok(r, c, v) then s[r][c] = v; if rec(k + 1) then return true end end end
            s[r][c] = nil
            return false
        end
        rec(1)
        return s
    end
    local function setup()
        sol = latin(N)
        hs, vs, g, given = {}, {}, {}, {}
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
    end
    local function done()
        for r = 1, N do for c = 1, N do if g[r][c] ~= sol[r][c] then
            -- accept any valid solution
            local ok = true
            for rr = 1, N do local sr, sc = {}, {} for cc = 1, N do
                local a, b = g[rr][cc], g[cc][rr]
                if a == 0 or sr[a] or sc[b] then return false end
                sr[a], sc[b] = true, true
                if hs[rr][cc] and ((hs[rr][cc] == 1) ~= (g[rr][cc] < g[rr][cc + 1])) then return false end
                if vs[rr][cc] and ((vs[rr][cc] == 1) ~= (g[rr][cc] < g[rr + 1][cc])) then return false end
            end end
            return ok
        end end end
        return true
    end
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
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_futoshiki", is_doc_only = false }
