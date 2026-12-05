-- Skyscrapers: Place towers 1–N so each row/column has each height once and edge clues match
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.skyscrapers = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("skyscrapers")
    local N = st:readSetting("n", 4)
    local sol, g, clues, G
    local function latin(n)
        local base = {} for i = 1, n do base[i] = i end
        K.shuffle(base)
        local rows = {} for i = 1, n do rows[i] = i end
        K.shuffle(rows)
        local cols = {} for i = 1, n do cols[i] = i end
        K.shuffle(cols)
        local s = {}
        for r = 1, n do s[r] = {} for c = 1, n do s[r][c] = base[(rows[r] + cols[c]) % n + 1] end end
        return s
    end
    local function seen(line)
        local mx, k = 0, 0
        for _, v in ipairs(line) do if v > mx then mx = v; k = k + 1 end end
        return k
    end
    local function lines(a)
        local t, b, l, r = {}, {}, {}, {}
        for i = 1, N do
            local col, colr, row, rowr = {}, {}, {}, {}
            for j = 1, N do col[j] = a[j][i]; colr[j] = a[N - j + 1][i]; row[j] = a[i][j]; rowr[j] = a[i][N - j + 1] end
            t[i], b[i], l[i], r[i] = col, colr, row, rowr
        end
        return t, b, l, r
    end
    local function setup()
        sol = latin(N)
        local t, b, l, r = lines(sol)
        clues = { t = {}, b = {}, l = {}, r = {} }
        for i = 1, N do clues.t[i] = seen(t[i]); clues.b[i] = seen(b[i]); clues.l[i] = seen(l[i]); clues.r[i] = seen(r[i]) end
        g = {} for rr = 1, N do g[rr] = {} for c = 1, N do g[rr][c] = 0 end end
    end
    local function solved()
        for r = 1, N do
            local sr, sc = {}, {}
            for c = 1, N do
                if g[r][c] == 0 or sr[g[r][c]] or sc[g[c][r]] then return false end
                sr[g[r][c]] = true; sc[g[c][r]] = true
            end
        end
        local t, b, l, r = lines(g)
        for i = 1, N do if seen(t[i]) ~= clues.t[i] or seen(b[i]) ~= clues.b[i] or seen(l[i]) ~= clues.l[i] or seen(r[i]) ~= clues.r[i] then return false end end
        return true
    end
    local function status() G.set(solved() and "Solved!   Tap New" or (N .. "×" .. N .. " — tap a cell to cycle heights")) end
    local heightCol = { K.C.lgreen, K.C.lyellow, K.C.lorange, K.C.lred, K.C.lpurple, K.C.lblue, K.C.lteal }
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N + 2, N + 2)
        local function cxy(r, c) local a, b2 = gr.xy(r + 1, c + 1) return x + a, y + b2 end
        for i = 1, N do
            local ax, ay = cxy(0, i); K.drawText(bb, clues.t[i], math.floor(gr.cell * 0.45), ax, ay, gr.cell, gr.cell, K.C.red, true)
            ax, ay = cxy(N + 1, i); K.drawText(bb, clues.b[i], math.floor(gr.cell * 0.45), ax, ay, gr.cell, gr.cell, K.C.red, true)
            ax, ay = cxy(i, 0); K.drawText(bb, clues.l[i], math.floor(gr.cell * 0.45), ax, ay, gr.cell, gr.cell, K.C.red, true)
            ax, ay = cxy(i, N + 1); K.drawText(bb, clues.r[i], math.floor(gr.cell * 0.45), ax, ay, gr.cell, gr.cell, K.C.red, true)
        end
        for r = 1, N do for c = 1, N do
            local ax, ay = cxy(r, c)
            local v = g[r][c]
            K.box(bb, ax, ay, gr.cell, gr.cell, v > 0 and heightCol[v] or K.WHITE, K.BLACK, 3)
            if v > 0 then
                local bh = math.floor(gr.cell * 0.12 * v)
                K.fill(bb, ax + math.floor(gr.cell * 0.15), ay + gr.cell - 8 - bh, math.floor(gr.cell * 0.18), bh, K.C.navy)
                K.drawText(bb, v, math.floor(gr.cell * 0.5), ax, ay, gr.cell, gr.cell, K.BLACK, true)
            end
        end end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N + 2, N + 2)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        r, c = r - 1, c - 1
        if r < 1 or r > N or c < 1 or c > N then return end
        g[r][c] = (g[r][c] + 1) % (N + 1)
        status(); G.redraw(solved())
    end
    setup()
    local U = K.undo(function() return { g } end)
    G = K.game{ keep = { app = "skyscrapers",
        get = function() if solved() then return nil end return { N = N, sol = sol, g = g, clues = clues } end,
        set = function(t) if t.N ~= N or type(t.g) ~= "table" or type(t.clues) ~= "table" or #t.g ~= N then return false end sol, g, clues = t.sol, t.g, t.clues end },
        title = "Skyscrapers", color = K.C.navy, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "New", callback = function() setup(); status(); G.redraw(true) end },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "4×4", callback = function() N = 4; st:saveSetting("n", N); st:flush(); setup(); status(); G.redraw(true) end },
          { text = "5×5", callback = function() N = 5; st:saveSetting("n", N); st:flush(); setup(); status(); G.redraw(true) end },
          { text = "6×6", callback = function() N = 6; st:saveSetting("n", N); st:flush(); setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Skyscrapers", "Each row and column holds every height 1…N exactly once. A clue on the edge says how many towers you can see from that side: taller towers hide shorter ones behind them.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_skyscrapers", is_doc_only = false }
