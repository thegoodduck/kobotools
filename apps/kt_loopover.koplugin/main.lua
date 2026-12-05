-- Loopover: Shift rows and columns (they wrap around) to sort the colour grid. Levels 3x3 to 6x6
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.loopover = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("loopover")
    local level = st:readSetting("level", 1)
    local N, g, moves, G
    local function shiftRow(r, d) local row = g[r]; local t = {} for c = 1, N do t[(c - 1 + d) % N + 1] = row[c] end g[r] = t end
    local function shiftCol(c, d) local t = {} for r = 1, N do t[(r - 1 + d) % N + 1] = g[r][c] end for r = 1, N do g[r][c] = t[r] end end
    local function setup()
        N = math.min(6, 2 + math.ceil(level / 3))
        g = {}
        for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = (r - 1) * N + c end end
        for _ = 1, 4 + level * 3 do
            if math.random(2) == 1 then shiftRow(math.random(N), math.random(2) == 1 and 1 or -1) else shiftCol(math.random(N), math.random(2) == 1 and 1 or -1) end
        end
        moves = 0
    end
    local function solved() for r = 1, N do for c = 1, N do if g[r][c] ~= (r - 1) * N + c then return false end end end return true end
    local function status() G.set(solved() and ("Level " .. level .. " sorted in " .. moves .. " moves! → Next") or ("Level " .. level .. "   moves " .. moves .. "   tap the arrows")) end
    local function cellColor(v) local r = math.floor((v - 1) / N) + 1; return K.SEQ[(r - 1) % #K.SEQ + 1] end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N + 2, N + 2)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r + 1, c + 1)
            local v = g[r][c]
            K.rbox(bb, x + ax + 3, y + ay + 3, gr.cell - 6, gr.cell - 6, cellColor(v), K.BLACK, 2, 10)
            K.drawText(bb, tostring((v - 1) % N + 1), math.floor(gr.cell * 0.45), x + ax, y + ay, gr.cell, gr.cell, K.WHITE, true)
        end end
        for i = 1, N do
            local ax, ay = gr.xy(i + 1, 1); K.drawText(bb, "◀", math.floor(gr.cell * 0.5), x + ax, y + ay, gr.cell, gr.cell, K.DARK, true)
            ax, ay = gr.xy(i + 1, N + 2); K.drawText(bb, "▶", math.floor(gr.cell * 0.5), x + ax, y + ay, gr.cell, gr.cell, K.DARK, true)
            ax, ay = gr.xy(1, i + 1); K.drawText(bb, "▲", math.floor(gr.cell * 0.5), x + ax, y + ay, gr.cell, gr.cell, K.DARK, true)
            ax, ay = gr.xy(N + 2, i + 1); K.drawText(bb, "▼", math.floor(gr.cell * 0.5), x + ax, y + ay, gr.cell, gr.cell, K.DARK, true)
        end
    end
    local function tap(tx, ty)
        if solved() then return end
        local gr = K.grid(G.bw, G.bh, N + 2, N + 2)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        local did = false
        if c == 1 and r > 1 and r < N + 2 then shiftRow(r - 1, -1); did = true
        elseif c == N + 2 and r > 1 and r < N + 2 then shiftRow(r - 1, 1); did = true
        elseif r == 1 and c > 1 and c < N + 2 then shiftCol(c - 1, -1); did = true
        elseif r == N + 2 and c > 1 and c < N + 2 then shiftCol(c - 1, 1); did = true end
        if did then
            moves = moves + 1
            if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
            status(); G.redraw(solved())
        end
    end
    setup()
    local U = K.undo(function() return { g = g, moves = moves } end, 300, function(t) g, moves = t.g, t.moves end)
    setup = (function(f) return function(...) U.reset(); return f(...) end end)(setup) -- new level: fresh history
    G = K.game{ keep = { app = "loopover",
        get = function() if solved() then return nil end return { level = level, N = N, g = g, moves = moves } end,
        set = function(t) if t.level ~= level or type(t.g) ~= "table" or #t.g ~= t.N then return false end N, g, moves = t.N, t.g, t.moves or 0 end },
        title = "Loopover", color = K.C.purple, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end }, { text = "Next ▶", callback = function() if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Reshuffle", callback = function() setup(); status(); G.redraw(true) end },
          { text = "Rules", callback = function() K.viewer("Loopover", "Each row should hold one colour, numbered 1…N from left to right. Tap the arrows to shift a whole row or column by one; tiles wrap around the edges.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_loopover", is_doc_only = false }
