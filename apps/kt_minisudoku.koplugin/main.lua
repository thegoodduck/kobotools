-- Mini Sudoku: Quick 4×4 and 6×6 sudoku with unique solutions — great for beginners and kids; levels get harder
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.minisudoku = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("minisudoku")
    local level = st:readSetting("level", 1)
    local N, BR, BC, sol, given, g, sel, G, won
    local function boxOf(r, c) return math.floor((r - 1) / BR) * (N / BC) + math.floor((c - 1) / BC) end
    local function ok(grid, r, c, v)
        for k = 1, N do if grid[r][k] == v or grid[k][c] == v then return false end end
        local b = boxOf(r, c)
        for rr = 1, N do for cc = 1, N do if boxOf(rr, cc) == b and grid[rr][cc] == v then return false end end end
        return true
    end
    local function count(grid, limit)
        for r = 1, N do for c = 1, N do if grid[r][c] == 0 then
            local n = 0
            for v = 1, N do if ok(grid, r, c, v) then grid[r][c] = v; n = n + count(grid, limit - n); grid[r][c] = 0; if n >= limit then return n end end end
            return n
        end end end
        return 1
    end
    local function fill(grid)
        for r = 1, N do for c = 1, N do if grid[r][c] == 0 then
            local vs = {}
            for v = 1, N do vs[v] = v end
            K.shuffle(vs)
            for _, v in ipairs(vs) do if ok(grid, r, c, v) then grid[r][c] = v; if fill(grid) then return true end grid[r][c] = 0 end end
            return false
        end end end
        return true
    end
    local function setup()
        if level <= 3 then N, BR, BC = 4, 2, 2 else N, BR, BC = 6, 2, 3 end
        sol = {}
        for r = 1, N do sol[r] = {} for c = 1, N do sol[r][c] = 0 end end
        fill(sol)
        local puz = {}
        for r = 1, N do puz[r] = {} for c = 1, N do puz[r][c] = sol[r][c] end end
        local cells = {}
        for r = 1, N do for c = 1, N do cells[#cells + 1] = { r, c } end end
        K.shuffle(cells)
        local target = N == 4 and (5 + level * 2) or math.min(26, 12 + (level - 3) * 2)
        local removed = 0
        for _, p in ipairs(cells) do
            if removed >= target then break end
            local keep = puz[p[1]][p[2]]
            puz[p[1]][p[2]] = 0
            if count(puz, 2) ~= 1 then puz[p[1]][p[2]] = keep else removed = removed + 1 end
        end
        given, g = {}, {}
        for r = 1, N do given[r], g[r] = {}, {} for c = 1, N do given[r][c] = puz[r][c] ~= 0; g[r][c] = puz[r][c] end end
        sel, won = nil, false
    end
    local function solved() for r = 1, N do for c = 1, N do if g[r][c] ~= sol[r][c] then return false end end end return true end
    local function status() G.set(won and ("Level " .. level .. " solved! ★ Next ▶") or ("Level " .. level .. " · " .. N .. "×" .. N .. " · tap a square, then a number")) end
    local function geom(w, h) local cell = math.floor(math.min(w - 40, h - 200) / N); return cell, math.floor((w - cell * N) / 2), 10 end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        ox, oy = x + ox, y + oy
        for r = 1, N do for c = 1, N do
            local px, py = ox + (c - 1) * cell, oy + (r - 1) * cell
            local bg = ((math.floor((r - 1) / BR) + math.floor((c - 1) / BC)) % 2 == 0) and K.rgb(0xE4, 0xEC, 0xFF) or K.WHITE
            if sel and (sel[1] == r or sel[2] == c) then bg = K.rgb(0xFF, 0xF6, 0xD8) end
            if sel and sel[1] == r and sel[2] == c then bg = K.C.lyellow end
            K.box(bb, px, py, cell, cell, bg, K.GRAY, 1)
            local v = g[r][c]
            if v ~= 0 then
                local bad = not given[r][c] and not (function() local t = g[r][c]; g[r][c] = 0; local o = ok(g, r, c, t); g[r][c] = t; return o end)()
                K.drawText(bb, tostring(v), math.floor(cell * 0.55), px, py, cell, cell, given[r][c] and K.BLACK or (bad and K.C.red or K.C.blue), given[r][c])
            end
        end end
        for r = 0, N, BR do K.fill(bb, ox, oy + r * cell - 2, cell * N, 4, K.BLACK) end
        for c = 0, N, BC do K.fill(bb, ox + c * cell - 2, oy, 4, cell * N, K.BLACK) end
        -- number pad
        local py = oy + N * cell + 30
        local bw = math.floor((w - 40) / (N + 1))
        for v = 1, N + 1 do
            K.rrect(bb, x + 20 + (v - 1) * bw + 4, py, bw - 8, 110, v <= N and K.SEQ[v] or K.LIGHT, 18)
            K.drawText(bb, v <= N and tostring(v) or "⌫", 50, x + 20 + (v - 1) * bw, py, bw, 110, v <= N and K.WHITE or K.BLACK, true)
        end
    end
    local function tap(tx, ty)
        if won then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r >= 1 and r <= N and c >= 1 and c <= N then if not given[r][c] then sel = { r, c } end G.redraw() return end
        local py = oy + N * cell + 30
        if ty >= py and ty <= py + 110 and sel then
            local bw = math.floor((G.bw - 40) / (N + 1))
            local v = math.floor((tx - 20) / bw) + 1
            if v >= 1 and v <= N + 1 then g[sel[1]][sel[2]] = v <= N and v or 0 end
            if solved() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
            status(); G.redraw(won)
        end
    end
    setup()
    local U = K.undo(function() return { g } end)
    G = K.game{ keep = { app = "minisudoku",
        get = function() if won then return nil end return { level = level, N = N, BR = BR, BC = BC, sol = sol, given = given, g = g } end,
        set = function(t) if t.level ~= level or type(t.g) ~= "table" or type(t.sol) ~= "table" or #t.g ~= t.N then return false end N, BR, BC, sol, given, g, sel, won = t.N, t.BR, t.BC, t.sol, t.given or {}, t.g, nil, false; for r = 1, N do given[r] = given[r] or {} end end },
        title = "Mini Sudoku", color = K.C.blue, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() if won then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "↶ Undo", callback = function() if won then return end if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "Hint", callback = U.wrap(function() if sel and not given[sel[1]][sel[2]] then g[sel[1]][sel[2]] = sol[sel[1]][sel[2]]; if solved() then won = true end status(); G.redraw() end end) },
          { text = "Rules", callback = function() K.viewer("Mini Sudoku", "Fill the grid so every row, every column and every outlined box contains each number exactly once (1–4 on the small grid, 1–6 on the big one).\n\nTap a square, then a number below. Mistakes that clash are shown in red. Levels 1–3 are 4×4; after that 6×6, with fewer clues each level. Every puzzle has exactly one solution.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_minisudoku", is_doc_only = false }
