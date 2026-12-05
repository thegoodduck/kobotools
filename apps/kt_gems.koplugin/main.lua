-- Gem Swap: Match-3: swap gems to make lines of three, 25 levels with targets
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.gems = function(on_close)
    local K = require("ktkit")
    local seed = K.seed()
    local st = K.settings("gems")
    local level = st:readSetting("level", 1)
    local best = st:readSetting("best", 0)
    local N, NC = 8, 6
    local g, sel, score, moves, target, G
    local function rnd() return math.random(NC) end
    local function at(r, c) return (r >= 1 and r <= N and c >= 1 and c <= N) and g[r][c] or nil end
    local function findMatches()
        local m = {}
        for r = 1, N do for c = 1, N do
            local v = g[r][c]
            if v > 0 then
                if at(r, c + 1) == v and at(r, c + 2) == v then m[r * 100 + c] = true; m[r * 100 + c + 1] = true; m[r * 100 + c + 2] = true end
                if at(r + 1, c) == v and at(r + 2, c) == v then m[r * 100 + c] = true; m[(r + 1) * 100 + c] = true; m[(r + 2) * 100 + c] = true end
            end
        end end
        return m
    end
    local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
    local function settle()
        local total, chain = 0, 0
        while true do
            local m = findMatches()
            local n = count(m)
            if n == 0 then break end
            chain = chain + 1
            total = total + n * 10 * chain
            for k in pairs(m) do g[math.floor(k / 100)][k % 100] = 0 end
            for c = 1, N do
                local col = {}
                for r = N, 1, -1 do if g[r][c] > 0 then col[#col + 1] = g[r][c] end end
                for r = N, 1, -1 do g[r][c] = col[N - r + 1] or rnd() end
            end
        end
        return total
    end
    local function hasMove()
        for r = 1, N do for c = 1, N do
            for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do
                local r2, c2 = r + d[1], c + d[2]
                if r2 <= N and c2 <= N then
                    g[r][c], g[r2][c2] = g[r2][c2], g[r][c]
                    local ok = count(findMatches()) > 0
                    g[r][c], g[r2][c2] = g[r2][c2], g[r][c]
                    if ok then return true end
                end
            end
        end end
        return false
    end
    local function setup()
        g = {}
        for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = rnd() end end
        settle()
        while not hasMove() do for r = 1, N do for c = 1, N do g[r][c] = rnd() end end settle() end
        score, moves, sel = 0, 20 + math.floor(level / 3), nil
        target = 600 + level * 250
    end
    local function status()
        if score >= target then G.set(string.format("Level %d complete! %d pts → Next", level, score))
        elseif moves <= 0 then G.set(string.format("Out of moves: %d / %d. Retry!", score, target))
        else G.set(string.format("Lv %d  Score %d / %d  Moves %d", level, score, target, moves)) end
    end
    local shapes = function(bb, cx, cy, r, v)
        local col = K.SEQ[v]
        if v == 1 then K.circle(bb, cx, cy, r, K.BLACK); K.circle(bb, cx, cy, r - 4, col)
        elseif v == 2 then K.poly(bb, { cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy }, K.BLACK); K.poly(bb, { cx, cy - r + 6, cx + r - 6, cy, cx, cy + r - 6, cx - r + 6, cy }, col)
        elseif v == 3 then K.fill(bb, cx - r, cy - r, 2 * r, 2 * r, K.BLACK); K.fill(bb, cx - r + 4, cy - r + 4, 2 * r - 8, 2 * r - 8, col)
        elseif v == 4 then K.poly(bb, { cx, cy - r, cx + r, cy + r, cx - r, cy + r }, K.BLACK); K.poly(bb, { cx, cy - r + 9, cx + r - 6, cy + r - 4, cx - r + 6, cy + r - 4 }, col)
        elseif v == 5 then
            local p = {}
            for i = 0, 5 do local a = i * math.pi / 3; p[#p + 1] = cx + r * math.cos(a); p[#p + 1] = cy + r * math.sin(a) end
            K.poly(bb, p, K.BLACK)
            local q = {} for i = 0, 5 do local a = i * math.pi / 3; q[#q + 1] = cx + (r - 5) * math.cos(a); q[#q + 1] = cy + (r - 5) * math.sin(a) end
            K.poly(bb, q, col)
        else K.circle(bb, cx, cy, r, K.BLACK); K.circle(bb, cx, cy, r - 4, col); K.circle(bb, cx, cy, math.floor(r / 2.5), K.WHITE) end
    end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local cx, cy = gr.xy(r, c)
            K.fill(bb, x + cx, y + cy, gr.cell, gr.cell, (r + c) % 2 == 0 and K.GRAY_E or K.WHITE)
            if sel and sel[1] == r and sel[2] == c then K.fill(bb, x + cx, y + cy, gr.cell, gr.cell, K.C.lyellow); K.border(bb, x + cx, y + cy, gr.cell, gr.cell, 5, K.C.orange) end
            shapes(bb, x + cx + math.floor(gr.cell / 2), y + cy + math.floor(gr.cell / 2), math.floor(gr.cell * 0.38), g[r][c])
        end end
    end
    local function tap(tx, ty)
        if moves <= 0 or score >= target then return end
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        if not sel then sel = { r, c }
        elseif math.abs(sel[1] - r) + math.abs(sel[2] - c) == 1 then
            local r1, c1 = sel[1], sel[2]
            g[r1][c1], g[r][c] = g[r][c], g[r1][c1]
            if count(findMatches()) > 0 then
                score = score + settle()
                moves = moves - 1
                if not hasMove() then for rr = 1, N do for cc = 1, N do g[rr][cc] = rnd() end end settle() end
                if score >= target then level = level + 1; st:saveSetting("level", level); level = level - 1 end
                if score > best then best = score; st:saveSetting("best", best) end
                st:flush()
            else g[r1][c1], g[r][c] = g[r][c], g[r1][c1] end
            sel = nil
        else sel = { r, c } end
        status(); G.redraw()
    end
    seed = K.seed(); setup()
    G = K.game{ keep = { app = "gems",
        get = function() if score >= target or moves <= 0 then return nil end return { g = g, sc = score, mv = moves, lv = level, seed = seed } end,
        set = function(t) if t.lv ~= level or type(t.g) ~= "table" or #t.g ~= N then return false end for r = 1, N do if type(t.g[r]) ~= "table" or #t.g[r] ~= N then return false end end g, score, moves, sel = t.g, tonumber(t.sc) or 0, tonumber(t.mv) or 1, nil if t.seed then seed = t.seed end end },
        title = "Gem Swap", color = K.C.pink, square = true, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() if score >= target then level = level + 1 end seed = K.seed(); setup(); status(); G.redraw(true) end },
          { text = "Retry", callback = function() K.seed(seed); setup(); status(); G.redraw(true) end },
          { text = "Hint", callback = function()
            for r = 1, N do for c = 1, N do for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do
                local r2, c2 = r + d[1], c + d[2]
                if r2 <= N and c2 <= N then
                    g[r][c], g[r2][c2] = g[r2][c2], g[r][c]
                    local ok = count(findMatches()) > 0
                    g[r][c], g[r2][c2] = g[r2][c2], g[r][c]
                    if ok then sel = { r, c }; G.set("Hint: swap the highlighted gem"); G.redraw(); return end
                end
            end end end end },
          { text = "Best " .. best, callback = function() K.info("Best score: " .. best .. "\nLevel: " .. level) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_gems", is_doc_only = false }
