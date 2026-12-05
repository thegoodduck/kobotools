-- Dominosa: Find where each domino lies in a grid of numbers: every pair appears exactly once. Bigger sets each level
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.dominosa = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("dominosa")
    local level = st:readSetting("level", 1)
    local M, R, C, num, pair, sel, G, won
    local function setup()
        M = math.min(6, 2 + level) -- dominoes 0..M
        R, C = M + 1, M + 2
        for _ = 1, 500 do
            -- random domino tiling of an R x C grid
            local cover = {}
            for r = 1, R do cover[r] = {} end
            local doms = {}
            local okT = true
            for r = 1, R do for c = 1, C do if not cover[r][c] then
                local opts = {}
                if c < C and not cover[r][c + 1] then opts[#opts + 1] = { r, c + 1 } end
                if r < R and not cover[r + 1][c] then opts[#opts + 1] = { r + 1, c } end
                if #opts == 0 then okT = false break end
                local o = opts[math.random(#opts)]
                cover[r][c] = #doms + 1; cover[o[1]][o[2]] = #doms + 1
                doms[#doms + 1] = { r, c, o[1], o[2] }
            end end if not okT then break end end
            if okT then
                local set = {}
                for a = 0, M do for b = a, M do set[#set + 1] = { a, b } end end
                K.shuffle(set)
                num = {}
                for r = 1, R do num[r] = {} end
                for i, d in ipairs(doms) do
                    local v = set[i]
                    if math.random() < 0.5 then v = { v[2], v[1] } end
                    num[d[1]][d[2]] = v[1]; num[d[3]][d[4]] = v[2]
                end
                break
            end
        end
        pair = {}
        for r = 1, R do pair[r] = {} end
        sel, won = nil, false
    end
    local function check()
        local seen = {}
        for r = 1, R do for c = 1, C do
            local p = pair[r][c]
            if not p then return false end
        end end
        for r = 1, R do for c = 1, C do
            local p = pair[r][c]
            local a, b = num[r][c], num[p[1]][p[2]]
            local key = math.min(a, b) * 10 + math.max(a, b)
            if (p[1] > r) or (p[1] == r and p[2] > c) then if seen[key] then return false end seen[key] = true end
        end end
        return true
    end
    local function used()
        local u = {}
        for r = 1, R do for c = 1, C do local p = pair[r][c]; if p and ((p[1] > r) or (p[1] == r and p[2] > c)) then local a, b = num[r][c], num[p[1]][p[2]]; local k = math.min(a, b) * 10 + math.max(a, b); u[k] = (u[k] or 0) + 1 end end end
        return u
    end
    local function status()
        local n = 0
        for _, v in pairs(used()) do n = n + 1 end
        G.set(won and ("Level " .. level .. " solved! ★ Next ▶") or string.format("Level %d · set 0–%d · placed %d of %d", level, M, n, (M + 1) * (M + 2) / 2))
    end
    local function paint(bb, x, y, w, h)
        local cell = math.floor(math.min((w - 20) / C, (h - 200) / R))
        local ox, oy = x + (w - cell * C) / 2, y + 10
        local u = used()
        for r = 1, R do for c = 1, C do
            local px, py = ox + (c - 1) * cell, oy + (r - 1) * cell
            local p = pair[r][c]
            local col = K.WHITE
            if p then
                local a, b = num[r][c], num[p[1]][p[2]]
                local k = math.min(a, b) * 10 + math.max(a, b)
                col = (u[k] or 0) > 1 and K.C.lred or K.LSEQ[(math.min(a, b) % #K.LSEQ) + 1]
            end
            K.box(bb, px, py, cell, cell, col, K.LIGHT, 1)
            if sel and sel[1] == r and sel[2] == c then K.border(bb, px + 3, py + 3, cell - 6, cell - 6, 5, K.C.orange) end
            K.drawText(bb, tostring(num[r][c]), math.floor(cell * 0.5), px, py, cell, cell, K.BLACK, true)
        end end
        -- domino outlines
        for r = 1, R do for c = 1, C do
            local p = pair[r][c]
            if p and ((p[1] > r) or (p[1] == r and p[2] > c)) then
                local x1, y1 = ox + (math.min(c, p[2]) - 1) * cell, oy + (math.min(r, p[1]) - 1) * cell
                local ww, hh = (math.abs(p[2] - c) + 1) * cell, (math.abs(p[1] - r) + 1) * cell
                K.border(bb, x1 + 4, y1 + 4, ww - 8, hh - 8, 5, K.DARK, 14)
            end
        end end
        -- set checklist
        -- set checklist: the biggest domino tiles that fit the space left under the grid
        local ty = oy + R * cell + 24
        local avail = y + h - ty - 6
        local n = (M + 1) * (M + 2) / 2
        local per, tw, th = n, 0, 0
        for p = 1, n do
            local w1 = math.min(150, math.floor((w - 40) / p) - 10)
            local h1 = math.floor(w1 * 0.55)
            if math.ceil(n / p) * (h1 + 10) <= avail then per, tw, th = p, w1, h1 break end
        end
        if tw == 0 then per = math.max(1, math.floor((w - 40) / 70)); tw, th = 60, 34 end
        local k = 0
        local sx = x + math.floor((w - per * (tw + 10) + 10) / 2)
        for a = 0, M do for b = a, M do
            local done = (u[a * 10 + b] or 0) > 0
            local px, py = sx + (k % per) * (tw + 10), ty + math.floor(k / per) * (th + 10)
            K.rbox(bb, px, py, tw, th, done and K.C.lgreen or K.WHITE, done and K.C.green or K.DARK, 2, 8)
            K.fill(bb, px + math.floor(tw / 2) - 1, py + 6, 2, th - 12, done and K.C.green or K.DARK)
            local fs = math.max(16, math.floor(th * 0.55))
            K.drawText(bb, a, fs, px, py, math.floor(tw / 2), th, done and K.C.green or K.BLACK, true)
            K.drawText(bb, b, fs, px + math.floor(tw / 2), py, math.floor(tw / 2), th, done and K.C.green or K.BLACK, true)
            k = k + 1
        end end
    end
    local function tap(tx, ty)
        if won then return end
        local cell = math.floor(math.min((G.bw - 20) / C, (G.bh - 200) / R))
        local ox, oy = (G.bw - cell * C) / 2, 10
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > R or c < 1 or c > C then return end
        local p = pair[r][c]
        if p then pair[p[1]][p[2]] = nil; pair[r][c] = nil; sel = nil
        elseif sel and math.abs(sel[1] - r) + math.abs(sel[2] - c) == 1 and not pair[sel[1]][sel[2]] then
            pair[r][c] = { sel[1], sel[2] }; pair[sel[1]][sel[2]] = { r, c }; sel = nil
        else sel = { r, c } end
        if check() then won = true; level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(won)
    end
    setup()
    local U = K.undo(function() return { pair } end)
    G = K.game{ keep = { app = "dominosa",
        get = function() if won then return nil end return { level = level, M = M, R = R, C = C, num = num, pair = pair } end,
        set = function(t) if t.level ~= level or type(t.num) ~= "table" or type(t.pair) ~= "table" or #t.num ~= t.R then return false end M, R, C, num, pair, sel, won = t.M, t.R, t.C, t.num, t.pair, nil, false; for r = 1, R do pair[r] = pair[r] or {} end end },
        title = "Dominosa", color = K.C.brown, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if won then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, R do pair[r] = {} end sel = nil; won = false; status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if won then G.set("Solved! Tap Next for a new puzzle"); return G.redraw() end if U.pop() then sel = nil; status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Dominosa", "A full set of dominoes (0|0 up to the highest number) was laid out to fill the grid, then the outlines were erased. Find where every domino lies.\n\nTap a number, then a neighbouring number, to place a domino. Tap a placed domino to remove it. Each domino in the set appears exactly once; duplicates turn red. The checklist below shows which pairs you've found.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_dominosa", is_doc_only = false }
