-- Killer Sudoku: Sudoku with no starting digits: dashed cages show sums. Generated, three sizes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.killersudoku = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("killersudoku")
    local N = st:readSetting("n", 6)
    local BOX = { [4] = { 2, 2 }, [6] = { 2, 3 }, [9] = { 3, 3 } }
    local sol, g, cage, sums, sel, G
    local function genSolution()
        local s = {}
        for r = 1, N do s[r] = {} end
        local br, bc = BOX[N][1], BOX[N][2]
        local function ok(r, c, v)
            for k = 1, N do if s[r][k] == v or s[k][c] == v then return false end end
            local r0, c0 = math.floor((r - 1) / br) * br, math.floor((c - 1) / bc) * bc
            for rr = r0 + 1, r0 + br do for cc = c0 + 1, c0 + bc do if s[rr][cc] == v then return false end end end
            return true
        end
        local function rec(k)
            if k > N * N then return true end
            local r, c = math.floor((k - 1) / N) + 1, (k - 1) % N + 1
            local vals = {} for v = 1, N do vals[v] = v end
            K.shuffle(vals)
            for _, v in ipairs(vals) do if ok(r, c, v) then s[r][c] = v; if rec(k + 1) then return true end; s[r][c] = nil end end
            return false
        end
        rec(1)
        return s
    end
    local function setup()
        sol = genSolution()
        cage, sums = {}, {}
        for r = 1, N do cage[r] = {} end
        local id = 0
        local cells = {}
        for r = 1, N do for c = 1, N do cells[#cells + 1] = { r, c } end end
        K.shuffle(cells)
        for _, p in ipairs(cells) do
            if not cage[p[1]][p[2]] then
                id = id + 1
                local size = math.random(1, 4)
                local members = { p }
                cage[p[1]][p[2]] = id
                local used = { [sol[p[1]][p[2]]] = true }
                for _ = 2, size do
                    local cand = {}
                    for _, m in ipairs(members) do for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                        local rr, cc = m[1] + d[1], m[2] + d[2]
                        if rr >= 1 and rr <= N and cc >= 1 and cc <= N and not cage[rr][cc] and not used[sol[rr][cc]] then cand[#cand + 1] = { rr, cc } end
                    end end
                    if #cand == 0 then break end
                    local q = cand[math.random(#cand)]
                    cage[q[1]][q[2]] = id; members[#members + 1] = q; used[sol[q[1]][q[2]]] = true
                end
                local s = 0 for _, m in ipairs(members) do s = s + sol[m[1]][m[2]] end
                sums[id] = { s = s, r = members[1][1], c = members[1][2] }
                for _, m in ipairs(members) do if m[1] < sums[id].r or (m[1] == sums[id].r and m[2] < sums[id].c) then sums[id].r, sums[id].c = m[1], m[2] end end
            end
        end
        g = {}
        for r = 1, N do g[r] = {} end
        sel = nil
    end
    local function valid()
        local br, bc = BOX[N][1], BOX[N][2]
        for r = 1, N do for c = 1, N do if not g[r][c] then return false end end end
        for i = 1, N do
            local a, b = {}, {}
            for k = 1, N do if a[g[i][k]] or b[g[k][i]] then return false end a[g[i][k]] = true; b[g[k][i]] = true end
        end
        for r0 = 0, N - 1, br do for c0 = 0, N - 1, bc do
            local seen = {}
            for r = r0 + 1, r0 + br do for c = c0 + 1, c0 + bc do if seen[g[r][c]] then return false end seen[g[r][c]] = true end end
        end end
        local cs = {}
        for r = 1, N do for c = 1, N do local id = cage[r][c]; cs[id] = (cs[id] or 0) + g[r][c] end end
        for id, s in pairs(sums) do if cs[id] ~= s.s then return false end end
        return true
    end
    local function status() G.set(valid() and "Solved! Tap New for another" or (N .. "×" .. N .. " killer — tap a cell, then a number")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h - 110, N, N)
        local br, bc = BOX[N][1], BOX[N][2]
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            ax, ay = x + ax, y + ay
            local col = K.LSEQ[(cage[r][c] - 1) % #K.LSEQ + 1]
            K.fill(bb, ax, ay, gr.cell, gr.cell, (sel and sel[1] == r and sel[2] == c) and K.C.yellow or col)
            K.border(bb, ax, ay, gr.cell, gr.cell, 1, K.GRAY)
            local s = sums[cage[r][c]]
            if s.r == r and s.c == c then K.drawTextL(bb, tostring(s.s), math.floor(gr.cell * 0.22), ax + 4, ay + 2, K.BLACK, true) end
            if g[r][c] then K.drawText(bb, g[r][c], math.floor(gr.cell * 0.5), ax, ay + 6, gr.cell, gr.cell, K.C.navy, true) end
            if c < N and cage[r][c] ~= cage[r][c + 1] then K.fill(bb, ax + gr.cell - 2, ay, 4, gr.cell, K.DARK) end
            if r < N and cage[r][c] ~= cage[r + 1][c] then K.fill(bb, ax, ay + gr.cell - 2, gr.cell, 4, K.DARK) end
        end end
        for k = 0, N, bc do local ax = gr.ox + k * gr.cell; K.fill(bb, x + ax - 3, y + gr.oy, 6, gr.cell * N, K.BLACK) end
        for k = 0, N, br do local ay = gr.oy + k * gr.cell; K.fill(bb, x + gr.ox, y + ay - 3, gr.cell * N, 6, K.BLACK) end
        local kw = math.floor(w / (N + 1))
        for v = 1, N + 1 do
            local kx = x + (v - 1) * kw
            K.rbox(bb, kx + 4, y + h - 100, kw - 8, 90, K.WHITE, K.C.blue, 3, 14)
            K.drawText(bb, v <= N and tostring(v) or "⌫", 40, kx + 4, y + h - 100, kw - 8, 90, K.C.blue, true)
        end
    end
    local function tap(tx, ty)
        if ty > G.bh - 105 then
            if not sel then return end
            local v = math.floor(tx / (G.bw / (N + 1))) + 1
            g[sel[1]][sel[2]] = v <= N and v or nil
            status(); G.redraw(valid())
            return
        end
        local gr = K.grid(G.bw, G.bh - 110, N, N)
        local r, c = gr.hit(tx, ty)
        if r then sel = { r, c }; G.redraw() end
    end
    setup()
    local function size(n) return { text = n .. "×" .. n, callback = function() N = n; st:saveSetting("n", n); st:flush(); K.work("Generating…", setup, function() status(); G.redraw(true) end) end } end
    local U = K.undo(function() return { g } end)
    G = K.game{ keep = { app = "killersudoku",
        get = function() if valid() then return nil end return { N = N, sol = sol, g = g, cage = cage, sums = sums } end,
        set = function(t) if t.N ~= N or type(t.g) ~= "table" or type(t.cage) ~= "table" or type(t.sums) ~= "table" then return false end sol, g, cage, sums, sel = t.sol, t.g, t.cage, t.sums, nil; for r = 1, N do g[r] = g[r] or {} end end },
        title = "Killer Sudoku", color = K.C.red, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "New", callback = function() K.work("Generating…", setup, function() status(); G.redraw(true) end) end }, size(4), size(6), size(9),
          { text = "↶", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "Hint", callback = U.wrap(function() if sel then g[sel[1]][sel[2]] = sol[sel[1]][sel[2]]; status(); G.redraw() end end) },
          { text = "Rules", callback = function() K.viewer("Killer Sudoku", "Fill the grid so each row, column and bold box has every digit once. Coloured cages show a sum in their corner: the digits in a cage add up to it, and never repeat within the cage. There are no starting digits — the cages are all your clues. Hint fills the selected cell.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_killersudoku", is_doc_only = false }
