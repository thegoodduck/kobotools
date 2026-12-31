-- Kakurasu: Shade cells so each row and column's index sum matches the clue; levels 4x4 to 8x8
-- ENGINE START
-- row and column totals of a shading (sol[r][c] true = shaded)
local function kakSums(N, sol)
    local rs, cs = {}, {}
    for i = 1, N do rs[i], cs[i] = 0, 0 end
    for r = 1, N do for c = 1, N do if sol[r][c] then rs[r] = rs[r] + c; cs[c] = cs[c] + r end end end
    return rs, cs
end
-- how many shadings give these totals (stops at limit): each row picks a set of columns adding to its total
local function kakCount(N, rs, cs, limit)
    local subsets = {} -- subsets[s] = bitmasks over columns 1..N whose indices add to s
    for m = 0, 2 ^ N - 1 do
        local s, x = 0, m
        for c = 1, N do if x % 2 == 1 then s = s + c end x = math.floor(x / 2) end
        subsets[s] = subsets[s] or {}
        table.insert(subsets[s], m)
    end
    local left = {} -- what each column still needs
    for c = 1, N do left[c] = cs[c] end
    local maxLeft = {} -- most a column can still get from rows r..N
    local count = 0
    local function rec(r)
        if r > N then
            for c = 1, N do if left[c] ~= 0 then return end end
            count = count + 1
            return
        end
        local rest = 0 -- rows below r can add at most this to a column
        for k = r + 1, N do rest = rest + k end
        for _, m in ipairs(subsets[rs[r]] or {}) do
            local ok, x = true, m
            for c = 1, N do
                local on = x % 2 == 1; x = math.floor(x / 2)
                local need = left[c] - (on and r or 0)
                if need < 0 or need > rest then ok = false break end
            end
            if ok then
                x = m
                for c = 1, N do if x % 2 == 1 then left[c] = left[c] - r end x = math.floor(x / 2) end
                rec(r + 1)
                x = m
                for c = 1, N do if x % 2 == 1 then left[c] = left[c] + r end x = math.floor(x / 2) end
                if count >= limit then return end
            end
        end
    end
    rec(1)
    return count
end
-- does the player's grid g (1 = shaded) give the same totals as the answer?
local function kakMatches(N, sol, g)
    local r1, c1 = kakSums(N, sol)
    local on = {}
    for r = 1, N do on[r] = {} for c = 1, N do on[r][c] = g[r][c] == 1 end end
    local r2, c2 = kakSums(N, on)
    for i = 1, N do if r1[i] ~= r2[i] or c1[i] ~= c2[i] then return false end end
    return true
end
-- a random shading whose totals have only that one answer (tries up to `tries` times, else the last one)
local function kakGenerate(N, tries)
    local sol
    for _ = 1, tries or 400 do
        sol = {}
        for r = 1, N do sol[r] = {} for c = 1, N do sol[r][c] = math.random() < 0.45 end end
        local rs, cs = kakSums(N, sol)
        if kakCount(N, rs, cs, 2) == 1 then return sol, true end
    end
    return sol, false
end
-- ENGINE END
return function(on_close)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
    K.seed()
    local st = K.settings("kakurasu")
    local function okn(v, lo, hi) return type(v) == "number" and v % 1 == 0 and v >= lo and v <= hi end
    local level = st:readSetting("level", 1)
    if not okn(level, 1, 1e6) then level = 1 end -- a damaged level starts again at 1
    local N, sol, g, G
    local function setup()
        N = math.min(8, 3 + math.ceil(level / 3))
        -- totals with exactly one answer, so the puzzle can be reasoned out without guessing
        sol = kakGenerate(N)
        g = {}
        for r = 1, N do g[r] = {} for c = 1, N do g[r][c] = 0 end end
    end
    local function sums(a, filled)
        local rs, cs = {}, {}
        for i = 1, N do rs[i], cs[i] = 0, 0 end
        for r = 1, N do for c = 1, N do
            local on = filled and a[r][c] == 1 or (not filled and a[r][c])
            if on then rs[r] = rs[r] + c; cs[c] = cs[c] + r end
        end end
        return rs, cs
    end
    local function solved() return kakMatches(N, sol, g) end
    local function status() G.set(solved() and ("Level " .. level .. " solved! → Next") or ("Level " .. level .. " (" .. N .. "×" .. N .. ")  tap: shade / mark / clear")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h, N + 2, N + 2)
        local rt, ct = sums(sol, false)
        local rc, cc = sums(g, true)
        for i = 1, N do
            local ax, ay = gr.xy(1, i + 1); K.drawText(bb, i, math.floor(gr.cell * 0.4), x + ax, y + ay, gr.cell, gr.cell, K.GRAY, true)
            ax, ay = gr.xy(i + 1, 1); K.drawText(bb, i, math.floor(gr.cell * 0.4), x + ax, y + ay, gr.cell, gr.cell, K.GRAY, true)
            ax, ay = gr.xy(N + 2, i + 1); K.drawText(bb, ct[i], math.floor(gr.cell * 0.45), x + ax, y + ay, gr.cell, gr.cell, cc[i] == ct[i] and K.C.green or K.C.red, true)
            ax, ay = gr.xy(i + 1, N + 2); K.drawText(bb, rt[i], math.floor(gr.cell * 0.45), x + ax, y + ay, gr.cell, gr.cell, rc[i] == rt[i] and K.C.green or K.C.red, true)
        end
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r + 1, c + 1)
            local v = g[r][c]
            K.box(bb, x + ax, y + ay, gr.cell, gr.cell, v == 1 and K.C.blue or K.WHITE, K.BLACK, 2)
            if v == 2 then K.drawText(bb, "•", math.floor(gr.cell * 0.5), x + ax, y + ay, gr.cell, gr.cell, K.GRAY, true) end
        end end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh, N + 2, N + 2)
        local r, c = gr.hit(tx, ty)
        if not r then return end
        r, c = r - 1, c - 1
        if r < 1 or r > N or c < 1 or c > N then return end
        g[r][c] = (g[r][c] + 1) % 3
        if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
        status(); G.redraw(solved())
    end
    setup()
    local U = K.undo(function() return { g } end)
    G = K.game{ keep = { app = "kakurasu",
        get = function() if solved() then return nil end return { level = level, N = N, sol = sol, g = g } end,
        set = function(t)
            -- a damaged saved puzzle is checked whole before use (ktkit then makes a new one)
            if t.level ~= level or type(t.g) ~= "table" or type(t.sol) ~= "table" or t.N ~= math.min(8, 3 + math.ceil(level / 3)) then return false end
            for r = 1, t.N do
                if type(t.g[r]) ~= "table" or type(t.sol[r]) ~= "table" then return false end
                for c = 1, t.N do if not okn(t.g[r][c], 0, 2) or type(t.sol[r][c]) ~= "boolean" then return false end end
            end
            N, sol, g = t.N, t.sol, t.g
        end },
        title = "Kakurasu", color = K.C.blue, square = true, paint = paint, tap = U.wrap(tap), on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() U.reset(); if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Clear", callback = U.wrap(function() for r = 1, N do for c = 1, N do g[r][c] = 0 end end status(); G.redraw() end) },
          { text = "↶ Undo", callback = function() if U.pop() then status(); G.redraw() else G.set("Nothing to undo"); G.redraw() end end },
          { text = "Level…", callback = function() K.input("Level 1–20", "", function(t) level = K.clamp(typed(t, "Level", true) or level, 1, 20); st:saveSetting("level", level); st:flush(); setup(); status(); G.redraw(true) end, tostring(level), true) end },
          { text = "Rules", callback = function() K.viewer("Kakurasu", "Shade cells (blue). A shaded cell in column c adds c to its row's total; a shaded cell in row r adds r to its column's total (indices shown in grey). Make every row total (right) and column total (bottom) match its clue. Clues turn green when satisfied. Tap again to mark a cell as empty (dot).") end } } } }
    status(); G.show()
end
