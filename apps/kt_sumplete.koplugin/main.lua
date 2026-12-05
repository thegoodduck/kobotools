-- Sumplete: Cross out numbers so every row and column adds up to its target. Grids grow with each level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sumplete = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("sumplete")
    local level = st:readSetting("level", 1)
    local N, num, keep, mark, rowT, colT, G, won
    local function setup()
        N = math.min(7, 3 + math.floor((level - 1) / 3))
        local maxV = level < 4 and 9 or (level < 10 and 12 or 19)
        num, keep, mark, rowT, colT = {}, {}, {}, {}, {}
        won = false
        for r = 1, N do num[r], keep[r], mark[r] = {}, {}, {} for c = 1, N do
            num[r][c] = math.random(1, maxV); keep[r][c] = math.random() < 0.6; mark[r][c] = 0
        end end
        for r = 1, N do local any = false for c = 1, N do any = any or keep[r][c] end if not any then keep[r][math.random(1, N)] = true end end
        for c = 1, N do local any = false for r = 1, N do any = any or keep[r][c] end if not any then keep[math.random(1, N)][c] = true end end
        for r = 1, N do local s = 0 for c = 1, N do if keep[r][c] then s = s + num[r][c] end end rowT[r] = s end
        for c = 1, N do local s = 0 for r = 1, N do if keep[r][c] then s = s + num[r][c] end end colT[c] = s end
    end
    local function sums()
        local rs, cs = {}, {}
        for i = 1, N do rs[i], cs[i] = 0, 0 end
        for r = 1, N do for c = 1, N do if mark[r][c] ~= 1 then rs[r] = rs[r] + num[r][c]; cs[c] = cs[c] + num[r][c] end end end
        return rs, cs
    end
    local function check()
        local rs, cs = sums()
        for i = 1, N do if rs[i] ~= rowT[i] or cs[i] ~= colT[i] then return false end end
        return true
    end
    local function status()
        G.set(won and ("Level " .. level .. " solved! ★  Next ▶ for a bigger grid") or ("Level " .. level .. " · " .. N .. "×" .. N .. " · tap: cross out → keep (ring) → clear"))
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N + 1, N + 1)
        local rs, cs = sums()
        local fs = math.floor(gr.cell * 0.42)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c); ax, ay = x + ax, y + ay
            local m = mark[r][c]
            K.rbox(bb, ax + 4, ay + 4, gr.cell - 8, gr.cell - 8, m == 1 and K.C.lred or (m == 2 and K.C.lgreen or K.WHITE), K.BLACK, 2, 14)
            if m == 2 then K.ring(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.36, K.C.green, 5) end
            K.drawText(bb, num[r][c], fs, ax, ay, gr.cell, gr.cell, m == 1 and K.GRAY or K.BLACK, true)
            if m == 1 then K.line(bb, ax + gr.cell * 0.25, ay + gr.cell * 0.75, ax + gr.cell * 0.75, ay + gr.cell * 0.25, 5, K.C.red) end
        end end
        for i = 1, N do
            local ax, ay = gr.xy(i, N + 1)
            local col = rs[i] == rowT[i] and K.C.green or (rs[i] < rowT[i] and K.C.red or K.C.blue)
            K.rbox(bb, x + ax + 8, y + ay + 8, gr.cell - 16, gr.cell - 16, K.C.lyellow, col, 4, 14)
            K.drawText(bb, rowT[i], fs, x + ax, y + ay, gr.cell, gr.cell, K.BLACK, true)
            ax, ay = gr.xy(N + 1, i)
            col = cs[i] == colT[i] and K.C.green or (cs[i] < colT[i] and K.C.red or K.C.blue)
            K.rbox(bb, x + ax + 8, y + ay + 8, gr.cell - 16, gr.cell - 16, K.C.lyellow, col, 4, 14)
            K.drawText(bb, colT[i], fs, x + ax, y + ay, gr.cell, gr.cell, K.BLACK, true)
        end
    end
    local function tap(tx, ty)
        if won then return end
        local gr = K.grid(G.bw, G.bh, N + 1, N + 1)
        local r, c = gr.hit(tx, ty)
        if not r or r > N or c > N then return end
        mark[r][c] = (mark[r][c] + 1) % 3
        if check() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    setup()
    local U = K.undo(function() return { mark } end)
    G = K.game{ keep = { app = "sumplete",
        get = function() if won then return nil end return { level = level, N = N, num = num, keep = keep, mark = mark, rowT = rowT, colT = colT } end,
        set = function(t) if t.level ~= level or type(t.num) ~= "table" or type(t.mark) ~= "table" or #t.num ~= t.N then return false end N, num, keep, mark, rowT, colT, won = t.N, t.num, t.keep, t.mark, t.rowT, t.colT, false end },
        title = "Sumplete", color = K.C.teal, paint = paint, tap = U.wrap(tap), square = true, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if won then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do for c = 1, N do mark[r][c] = 0 end end won = false; status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if won then G.set("Solved! Tap Next for a new puzzle"); return G.redraw() end if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Sumplete", "Cross out numbers so that the numbers left in each row add up to the target on the right, and each column adds up to the target below.\n\nTap a number once to cross it out (red), again to ring it as definitely kept (green), and a third time to clear it.\n\nTarget borders: green = matched, red = too little left, blue = too much left.\n\nEvery 3 levels the grid grows, up to 7×7.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sumplete", is_doc_only = false }
