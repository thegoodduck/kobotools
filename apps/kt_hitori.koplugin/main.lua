-- Hitori: Shade numbers so no row or column repeats one; shaded cells never touch, white stays connected
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.hitori = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("hitori")
    local level = st:readSetting("level", 1)
    local N, g, shade, G
    local function setup()
        N = math.min(9, 4 + math.floor((level + 1) / 2))
        -- latin square
        local base = {} for i = 1, N do base[i] = i end
        K.shuffle(base)
        local sol = {}
        for r = 1, N do sol[r] = {} for c = 1, N do sol[r][c] = base[(r + c) % N + 1] end end
        -- choose shaded cells: non-adjacent, keep whites connected
        local black = {}
        for r = 1, N do black[r] = {} end
        local function connected()
            local start
            for r = 1, N do for c = 1, N do if not black[r][c] then start = { r, c } break end end if start then break end end
            local seen, stack, cnt = { [start[1] * 100 + start[2]] = true }, { start }, 1
            while #stack > 0 do
                local p = table.remove(stack)
                for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                    local rr, cc = p[1] + d[1], p[2] + d[2]
                    if rr >= 1 and rr <= N and cc >= 1 and cc <= N and not black[rr][cc] and not seen[rr * 100 + cc] then seen[rr * 100 + cc] = true; cnt = cnt + 1; stack[#stack + 1] = { rr, cc } end
                end
            end
            local whites = 0 for r = 1, N do for c = 1, N do if not black[r][c] then whites = whites + 1 end end end
            return cnt == whites
        end
        local target = math.floor(N * N * 0.22)
        local placed = 0
        for _ = 1, 400 do
            if placed >= target then break end
            local r, c = math.random(N), math.random(N)
            local ok = not black[r][c]
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do if black[r + d[1]] and black[r + d[1]][c + d[2]] then ok = false end end
            if ok then black[r][c] = true; if connected() then placed = placed + 1 else black[r][c] = nil end end
        end
        -- shaded cells copy a number from their row or column so they become duplicates
        g = {}
        for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = sol[r][c] end end
        for r = 1, N do for c = 1, N do if black[r][c] then
            local opts = {}
            for k = 1, N do if k ~= c and not black[r][k] then opts[#opts + 1] = sol[r][k] end if k ~= r and not black[k][c] then opts[#opts + 1] = sol[k][c] end end
            g[r][c] = opts[math.random(#opts)] or sol[r][c]
        end end end
        shade = {}
        for r = 1, N do shade[r] = {} end
    end
    local function solved()
        for r = 1, N do
            local sr, sc = {}, {}
            for c = 1, N do
                if shade[r][c] ~= 1 then if sr[g[r][c]] then return false end sr[g[r][c]] = true end
                if shade[c][r] ~= 1 then if sc[g[c][r]] then return false end sc[g[c][r]] = true end
                if shade[r][c] == 1 then for _, d in ipairs({ { 0, 1 }, { 1, 0 } }) do if shade[r + d[1]] and shade[r + d[1]][c + d[2]] == 1 then return false end end end
            end
        end
        local start
        for r = 1, N do for c = 1, N do if shade[r][c] ~= 1 then start = start or { r, c } end end end
        local seen, stack, cnt = { [start[1] * 100 + start[2]] = true }, { start }, 1
        while #stack > 0 do
            local p = table.remove(stack)
            for _, d in ipairs({ { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }) do
                local rr, cc = p[1] + d[1], p[2] + d[2]
                if rr >= 1 and rr <= N and cc >= 1 and cc <= N and shade[rr][cc] ~= 1 and not seen[rr * 100 + cc] then seen[rr * 100 + cc] = true; cnt = cnt + 1; stack[#stack + 1] = { rr, cc } end
            end
        end
        local whites = 0 for r = 1, N do for c = 1, N do if shade[r][c] ~= 1 then whites = whites + 1 end end end
        return cnt == whites
    end
    local function status() G.set(solved() and ("Level " .. level .. " solved! → Next") or ("Level " .. level .. "  " .. N .. "×" .. N .. "  tap: shade / circle / clear")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N, N)
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            ax, ay = x + ax, y + ay
            local s = shade[r][c]
            K.box(bb, ax, ay, gr.cell, gr.cell, s == 1 and K.C.navy or K.WHITE, K.GRAY, 2)
            if s == 2 then K.ring(bb, ax + gr.cell / 2, ay + gr.cell / 2, gr.cell * 0.38, K.C.green, 5) end
            K.drawText(bb, g[r][c], math.floor(gr.cell * 0.5), ax, ay, gr.cell, gr.cell, s == 1 and K.LIGHT or K.BLACK, true)
        end end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N, N)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        shade[r][c] = ((shade[r][c] or 0) + 1) % 3
        if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(solved())
    end
    setup()
    local U = K.undo(function() return { shade } end)
    G = K.game{ keep = { app = "hitori",
        get = function() if solved() then return nil end return { level = level, N = N, g = g, shade = shade } end,
        set = function(t) if t.level ~= level or type(t.g) ~= "table" or type(t.shade) ~= "table" or #t.g ~= t.N then return false end N, g, shade = t.N, t.g, t.shade end },
        title = "Hitori", color = K.C.navy, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do shade[r] = {} end status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Rules", callback = function() K.viewer("Hitori", "Shade cells so that no number appears twice in any row or column among the unshaded cells. Shaded cells may not touch side by side, and all unshaded cells must stay connected. Tap: shade → circle (keep) → clear.") end } } } }
    status(); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_hitori", is_doc_only = false }
