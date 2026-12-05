-- Numbrix: Fill in the numbers to make a path 1…N² through neighbouring cells. Levels 4x4 to 9x9
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.numbrix = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("numbrix")
    local level = st:readSetting("level", 1)
    local N, sol, given, g, G
    local function path()
        -- random Hamiltonian path by backtracking with Warnsdorff ordering
        local p, seen = {}, {}
        local function deg(r, c) local n = 0 for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do local rr, cc = r + d[1], c + d[2]; if rr >= 1 and rr <= N and cc >= 1 and cc <= N and not seen[rr * 20 + cc] then n = n + 1 end end return n end
        local budget = 20000
        local function rec(r, c, k)
            budget = budget - 1
            if budget < 0 then return false end
            seen[r * 20 + c] = k; p[k] = { r, c }
            if k == N * N then return true end
            local nb = {}
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                local rr, cc = r + d[1], c + d[2]
                if rr >= 1 and rr <= N and cc >= 1 and cc <= N and not seen[rr * 20 + cc] then nb[#nb + 1] = { rr, cc, deg(rr, cc) + math.random() * 0.5 } end
            end
            table.sort(nb, function(a, b) return a[3] < b[3] end)
            for _, q in ipairs(nb) do if rec(q[1], q[2], k + 1) then return true end end
            seen[r * 20 + c] = nil
            return false
        end
        for _ = 1, 50 do
            p, seen, budget = {}, {}, 20000
            if rec(math.random(N), math.random(N), 1) then return p end
        end
    end
    local function setup()
        N = math.min(9, 3 + level)
        local p = path()
        sol, given, g = {}, {}, {}
        for r = 1, N do sol[r], given[r], g[r] = {}, {}, {} end
        for k, q in ipairs(p) do sol[q[1]][q[2]] = k end
        local keep = math.max(0.25, 0.55 - level * 0.03)
        for r = 1, N do for c = 1, N do
            local v = sol[r][c]
            if v == 1 or v == N * N or math.random() < keep then given[r][c] = true; g[r][c] = v end
        end end
    end
    local function solved()
        local pos = {}
        for r = 1, N do for c = 1, N do local v = g[r][c]; if not v or pos[v] then return false end pos[v] = { r, c } end end
        for k = 1, N * N - 1 do local a, b = pos[k], pos[k + 1]; if not a or not b or math.abs(a[1] - b[1]) + math.abs(a[2] - b[2]) ~= 1 then return false end end
        return true
    end
    local function status() G.set(solved() and ("Level " .. level .. " solved! → Next") or ("Level " .. level .. " (" .. N .. "×" .. N .. ")  tap an empty cell to enter a number")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            local v = g[r][c]
            local shade = v and K.LSEQ[math.floor((v - 1) / math.max(1, N)) % #K.LSEQ + 1] or K.WHITE
            K.box(bb, x + ax, y + ay, gr.cell, gr.cell, shade, K.BLACK, 2)
            if v then K.drawText(bb, v, math.floor(gr.cell * (v >= 10 and 0.42 or 0.5)), x + ax, y + ay, gr.cell, gr.cell, given[r][c] and K.BLACK or K.C.blue, given[r][c]) end
        end end
    end
    local U = K.undo(function() return { g } end)
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r or given[r][c] then return end
        K.input("Number for this cell (empty = clear)", "1–" .. N * N, U.wrap(function(t)
            local v = tonumber(t)
            g[r][c] = (v and v >= 1 and v <= N * N) and math.floor(v) or nil
            if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
            status(); G.redraw(solved())
        end), g[r][c] and tostring(g[r][c]) or "", true)
    end
    setup()
    G = K.game{ keep = { app = "numbrix",
        get = function() if solved() then return nil end return { level = level, N = N, sol = sol, given = given, g = g } end,
        set = function(t) if t.level ~= level or type(t.g) ~= "table" or type(t.sol) ~= "table" or #t.g ~= t.N then return false end N, sol, given, g = t.N, t.sol, t.given or {}, t.g; for r = 1, N do given[r] = given[r] or {} end end },
        title = "Numbrix", color = K.C.teal, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if solved() then level = level + 1 end K.work("Building puzzle…", setup, function() status(); G.redraw(true) end) end },
          { text = "Hint", callback = function()
            for r = 1, N do for c = 1, N do if not g[r][c] then g[r][c] = sol[r][c]; given[r][c] = true; status(); G.redraw(); return end end end end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do for c = 1, N do if not given[r][c] then g[r][c] = nil end end end status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Numbrix", "Fill the grid with 1…N² so that consecutive numbers are in cells that touch horizontally or vertically (not diagonally). Some numbers are given.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_numbrix", is_doc_only = false }
