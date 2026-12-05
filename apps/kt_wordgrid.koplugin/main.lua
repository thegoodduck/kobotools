-- Word Grid: Find words by linking neighbouring letters in a grid; hit the target to level up
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wordgrid = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("wordgrid")
    local level = st:readSetting("level", 1)
    local best = st:readSetting("best", 0)
    local W = K.words()
    local prefix
    local N, grid, all, found, path, score, target, G, over
    local FREQ = "eeeeeeeeeeeaaaaaaaaarrrrrriiiiiiiooooooottttttnnnnnnssssssllllllcccccuuuuddddpppmmmhhhggbbffyywkvxzj"
    local PTS = { [3] = 1, [4] = 1, [5] = 2, [6] = 3, [7] = 5, [8] = 11 }
    local function buildPrefix()
        if prefix then return end
        prefix = {}
        for _, w in ipairs(W.list) do for i = 1, #w - 1 do prefix[w:sub(1, i)] = true end end
    end
    local function solve()
        local res = {}
        local seen = {}
        local function dfs(r, c, s)
            s = s .. grid[r][c]
            if #s >= 3 and W.set[s] then res[s] = true end
            if #s >= 8 or not prefix[s] then return end
            seen[r * 10 + c] = true
            for dr = -1, 1 do for dc = -1, 1 do
                local rr, cc = r + dr, c + dc
                if rr >= 1 and rr <= N and cc >= 1 and cc <= N and not seen[rr * 10 + cc] then dfs(rr, cc, s) end
            end end
            seen[r * 10 + c] = nil
        end
        for r = 1, N do for c = 1, N do dfs(r, c, "") end end
        local list = {}
        for w in pairs(res) do list[#list + 1] = w end
        table.sort(list, function(a, b) if #a ~= #b then return #a > #b end return a < b end)
        return list
    end
    local function setup()
        buildPrefix()
        N = level < 4 and 4 or 5
        for _ = 1, 40 do
            grid = {}
            for r = 1, N do grid[r] = {} for c = 1, N do local k = math.random(#FREQ); grid[r][c] = FREQ:sub(k, k) end end
            all = solve()
            if #all >= (N == 4 and 30 or 60) then break end
        end
        found, path, score, over = {}, {}, 0, false
        target = math.min(#all, math.floor(#all * math.min(0.45, 0.12 + level * 0.03)) + 3)
    end
    local function word() local s = "" for _, p in ipairs(path) do s = s .. grid[p[1]][p[2]] end return s end
    local function nFound() local n = 0 for _ in pairs(found) do n = n + 1 end return n end
    local function status()
        local n = nFound()
        if over then G.set(string.format("Round over: %d of %d words, %d points", n, #all, score))
        elseif n >= target then G.set(string.format("Level %d cleared! %d words · %d pts ★ keep going or Next ▶", level, n, score))
        else G.set(string.format("Level %d · found %d / target %d · %d pts", level, n, target, score)) end
    end
    local function geom(w, h) local gh = math.floor(h * 0.62); local cell = math.floor(math.min(w - 40, gh) / N); return cell, math.floor((w - cell * N) / 2), 10 end
    local function paint(bb, x, y, w, h)
        local cell, ox, oy = geom(w, h)
        local onPath = {}
        for i, p in ipairs(path) do onPath[p[1] * 10 + p[2]] = i end
        for i = 2, #path do
            local a, b = path[i - 1], path[i]
            K.line(bb, x + ox + (a[2] - 0.5) * cell, y + oy + (a[1] - 0.5) * cell, x + ox + (b[2] - 0.5) * cell, y + oy + (b[1] - 0.5) * cell, 14, K.C.orange)
        end
        for r = 1, N do for c = 1, N do
            local cx, cy = x + ox + (c - 1) * cell, y + oy + (r - 1) * cell
            local k = onPath[r * 10 + c]
            K.rrect(bb, cx + 8, cy + 8, cell - 16, cell - 16, k and (k == #path and K.C.red or K.C.orange) or K.rgb(0xFF, 0xF2, 0xD0), 18)
            K.drawText(bb, grid[r][c]:upper(), math.floor(cell * 0.5), cx, cy, cell, cell, k and K.WHITE or K.BLACK, true)
        end end
        local wy = y + oy + N * cell + 10
        local cur = word()
        K.rrect(bb, x + 40, wy, w - 80, 60, cur ~= "" and (W.set[cur] and #cur >= 3 and K.C.lgreen or K.C.lyellow) or K.rgb(0xF0, 0xF0, 0xF0), 14)
        K.drawText(bb, cur:upper(), 36, x + 40, wy, w - 80, 60, K.BLACK, true)
        -- found words
        local list = {}
        for f in pairs(found) do list[#list + 1] = f end
        table.sort(list, function(a, b) if #a ~= #b then return #a > #b end return a < b end)
        local fx, fy = x + 20, wy + 76
        for _, f in ipairs(list) do
            local fw = K.textWidth(f, 22) + 20
            if fx + fw > x + w - 20 then fx = x + 20; fy = fy + 40 end
            if fy > y + h - 36 then break end
            K.rrect(bb, fx, fy, fw, 34, K.SEQ[(#f - 3) % #K.SEQ + 1], 17)
            K.drawText(bb, f, 22, fx, fy, fw, 34, K.WHITE, true)
            fx = fx + fw + 8
        end
    end
    local function tap(tx, ty)
        if over then return end
        local cell, ox, oy = geom(G.bw, G.bh)
        local c, r = math.floor((tx - ox) / cell) + 1, math.floor((ty - oy) / cell) + 1
        if r < 1 or r > N or c < 1 or c > N then return end
        local last = path[#path]
        if last and last[1] == r and last[2] == c then table.remove(path); G.redraw() return end
        for _, p in ipairs(path) do if p[1] == r and p[2] == c then return end end
        if last and (math.abs(last[1] - r) > 1 or math.abs(last[2] - c) > 1) then path = {} end
        path[#path + 1] = { r, c }
        G.redraw()
    end
    local function submit()
        local wd = word()
        path = {}
        if #wd < 3 then G.redraw() return end
        if found[wd] then G.set(wd:upper() .. " already found") G.redraw() return end
        if not W.set[wd] then G.set(wd:upper() .. " is not a word") G.redraw() return end
        found[wd] = true
        score = score + (PTS[#wd] or 11)
        if score > best then best = score; st:saveSetting("best", best); st:flush() end
        if nFound() == target then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw()
    end
    setup()
    G = K.game{ keep = { app = "wordgrid",
        get = function() if over then return nil end local g = {} for r = 1, N do g[r] = table.concat(grid[r]) end return { g = g, all = all, f = found, sc = score, tg = target, lv = level } end,
        set = function(t) if t.lv ~= level or type(t.g) ~= "table" or #t.g ~= N or type(t.all) ~= "table" or type(t.f) ~= "table" then return false end local ng = {} for r = 1, N do if type(t.g[r]) ~= "string" or #t.g[r] ~= N then return false end ng[r] = {} for c = 1, N do ng[r][c] = t.g[r]:sub(c, c) end end grid, all, found, score, target, path, over = ng, t.all, t.f, tonumber(t.sc) or 0, tonumber(t.tg) or #t.all, {}, false end },
        title = "Word Grid", color = K.C.orange, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Enter ⏎", callback = submit }, { text = "Clear", callback = function() path = {}; G.redraw() end },
          { text = "Reveal", callback = function() over = true; local t = {} for _, w in ipairs(all) do t[#t + 1] = (found[w] and "✓ " or "   ") .. w end K.viewer(#all .. " words in this grid", table.concat(t, "\n"), { mono = true, font_size = 24 }); status(); G.redraw() end },
          { text = "Next ▶", callback = function() if nFound() >= target and not over then level = level + 1 end setup(); status(); G.redraw(true) end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wordgrid", is_doc_only = false }
