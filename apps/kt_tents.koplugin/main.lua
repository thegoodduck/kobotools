-- Tents & Trees: Place a tent next to every tree; row/column counts, tents never touch. 15 levels
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.tents = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("tents")
    local level = st:readSetting("level", 1)
    local N, trees, tents, g, rc, cc, G
    local function setup()
        N = math.min(10, 5 + math.floor((level - 1) / 3))
        for _ = 1, 200 do
            trees, tents, g = {}, {}, {}
            for r = 1, N do trees[r], tents[r], g[r] = {}, {}, {} for c = 1, N do g[r][c] = 0 end end
            local want = math.floor(N * N / 5)
            local placed = 0
            for _ = 1, 400 do
                if placed >= want then break end
                local r, c = math.random(N), math.random(N)
                local ok = not tents[r][c] and not trees[r][c]
                for dr = -1, 1 do for dc = -1, 1 do if tents[r + dr] and tents[r + dr][c + dc] then ok = false end end end
                if ok then
                    local dirs = K.shuffle({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } })
                    for _, d in ipairs(dirs) do
                        local tr, tc = r + d[1], c + d[2]
                        if tr >= 1 and tr <= N and tc >= 1 and tc <= N and not trees[tr][tc] and not tents[tr][tc] then
                            tents[r][c] = true; trees[tr][tc] = true; placed = placed + 1
                            break
                        end
                    end
                end
            end
            if placed >= want then break end
        end
        rc, cc = {}, {}
        for i = 1, N do rc[i], cc[i] = 0, 0 end
        for r = 1, N do for c = 1, N do if tents[r][c] then rc[r] = rc[r] + 1; cc[c] = cc[c] + 1 end end end
    end
    local function check()
        local nt, ntr = 0, 0
        local cr, ccol = {}, {}
        for i = 1, N do cr[i], ccol[i] = 0, 0 end
        for r = 1, N do for c = 1, N do
            if trees[r][c] then ntr = ntr + 1 end
            if g[r][c] == 1 then
                nt = nt + 1; cr[r] = cr[r] + 1; ccol[c] = ccol[c] + 1
                for dr = -1, 1 do for dc = -1, 1 do if (dr ~= 0 or dc ~= 0) and g[r + dr] and g[r + dr][c + dc] == 1 then return false end end end
            end
        end end
        if nt ~= ntr then return false end
        for i = 1, N do if cr[i] ~= rc[i] or ccol[i] ~= cc[i] then return false end end
        -- every tent needs its own tree: bipartite matching
        local tl = {}
        for r = 1, N do for c = 1, N do if g[r][c] == 1 then tl[#tl + 1] = { r, c } end end end
        local owner = {}
        local function try(i, seen)
            local t = tl[i]
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                local r, c = t[1] + d[1], t[2] + d[2]
                if trees[r] and trees[r][c] and not seen[r * 100 + c] then
                    seen[r * 100 + c] = true
                    local o = owner[r * 100 + c]
                    if not o or try(o, seen) then owner[r * 100 + c] = i; return true end
                end
            end
            return false
        end
        for i = 1, #tl do if not try(i, {}) then return false end end
        return true
    end
    local function status() G.set(check() and ("Level " .. level .. " solved! → Next") or ("Level " .. level .. "  " .. N .. "×" .. N .. "  tap: tent / grass / clear")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N + 1, N + 1)
        local cr, ccol = {}, {}
        for i = 1, N do cr[i], ccol[i] = 0, 0 end
        for r = 1, N do for c = 1, N do if g[r][c] == 1 then cr[r] = cr[r] + 1; ccol[c] = ccol[c] + 1 end end end
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            ax, ay = x + ax, y + ay
            local v = g[r][c]
            K.box(bb, ax, ay, gr.cell, gr.cell, trees[r][c] and K.C.lgreen or (v == 2 and K.C.lime or K.WHITE), K.GRAY, 2)
            if trees[r][c] then
                K.circle(bb, ax + gr.cell / 2, ay + gr.cell * 0.4, gr.cell * 0.3, K.C.green)
                K.fill(bb, ax + gr.cell / 2 - 4, ay + gr.cell * 0.6, 8, gr.cell * 0.3, K.C.brown)
            elseif v == 1 then
                K.poly(bb, { ax + gr.cell / 2, ay + gr.cell * 0.15, ax + gr.cell * 0.88, ay + gr.cell * 0.85, ax + gr.cell * 0.12, ay + gr.cell * 0.85 }, K.C.orange)
                K.poly(bb, { ax + gr.cell / 2, ay + gr.cell * 0.45, ax + gr.cell * 0.62, ay + gr.cell * 0.85, ax + gr.cell * 0.38, ay + gr.cell * 0.85 }, K.BLACK)
            end
        end end
        for i = 1, N do
            local ax, ay = gr.xy(i, N + 1)
            K.drawText(bb, rc[i], math.floor(gr.cell * 0.5), x + ax, y + ay, gr.cell, gr.cell, cr[i] == rc[i] and K.C.green or (cr[i] > rc[i] and K.C.red or K.BLACK), true)
            ax, ay = gr.xy(N + 1, i)
            K.drawText(bb, cc[i], math.floor(gr.cell * 0.5), x + ax, y + ay, gr.cell, gr.cell, ccol[i] == cc[i] and K.C.green or (ccol[i] > cc[i] and K.C.red or K.BLACK), true)
        end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N + 1, N + 1)
        local r, c = gr.hit(tx, ty)
        if not r or r > N or c > N or trees[r][c] then return end
        g[r][c] = (g[r][c] + 1) % 3
        local ok = check()
        if ok then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(ok)
    end
    setup()
    local U = K.undo(function() return { g } end)
    G = K.game{ keep = { app = "tents",
        get = function() if check() then return nil end return { level = level, N = N, trees = trees, tents = tents, g = g, rc = rc, cc = cc } end,
        set = function(t) if t.level ~= level or type(t.trees) ~= "table" or type(t.g) ~= "table" or #t.g ~= t.N then return false end N, trees, tents, g, rc, cc = t.N, t.trees, t.tents or {}, t.g, t.rc, t.cc; for r = 1, N do trees[r] = trees[r] or {}; tents[r] = tents[r] or {} end end },
        title = "Tents & Trees", color = K.C.green, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if check() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do for c = 1, N do g[r][c] = 0 end end status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Show tents", callback = function() for r = 1, N do for c = 1, N do g[r][c] = tents[r][c] and 1 or 0 end end status(); G.redraw() end },
          { text = "Rules", callback = function() K.viewer("Tents & Trees", "Each tree needs its own tent directly next to it (not diagonal). Tents never touch each other, not even diagonally. The numbers say how many tents are in each row and column. Tap a cell: tent → grass marker → empty.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_tents", is_doc_only = false }
