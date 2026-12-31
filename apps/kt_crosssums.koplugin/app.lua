-- Cross Sums: Fill the grid so every row and column equation adds up. Levels with bigger numbers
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
    local st = K.settings("crosssums")
    local level = st:readSetting("level", 1)
    local N = 3
    local sol, given, g, rowS, colS, sel, maxV, G
    local function setup()
        N = level < 5 and 3 or 4
        maxV = math.min(20, 5 + level)
        sol, given, g = {}, {}, {}
        rowS, colS = {}, {}
        for r = 1, N do sol[r], given[r], g[r] = {}, {}, {} for c = 1, N do sol[r][c] = math.random(1, maxV) end end
        for r = 1, N do local s = 0 for c = 1, N do s = s + sol[r][c] end rowS[r] = s end
        for c = 1, N do local s = 0 for r = 1, N do s = s + sol[r][c] end colS[c] = s end
        local blanks = math.min(N * N - 2, 3 + level)
        local cells = {}
        for r = 1, N do for c = 1, N do cells[#cells + 1] = { r, c } end end
        K.shuffle(cells)
        for i, p in ipairs(cells) do if i > blanks then given[p[1]][p[2]] = true; g[p[1]][p[2]] = sol[p[1]][p[2]] end end
        sel = nil
    end
    local function sums() local rs, cs = {}, {} for r = 1, N do rs[r] = 0 end for c = 1, N do cs[c] = 0 end for r = 1, N do for c = 1, N do local v = g[r][c] or 0; rs[r] = rs[r] + v; cs[c] = cs[c] + v end end return rs, cs end
    local function solved()
        for r = 1, N do for c = 1, N do if not g[r][c] then return false end end end
        local rs, cs = sums()
        for i = 1, N do if rs[i] ~= rowS[i] or cs[i] ~= colS[i] then return false end end
        return true
    end
    local function status() G.set(solved() and ("Level " .. level .. " balanced! → Next") or ("Level " .. level .. "   numbers 1–" .. maxV .. "   tap a blank cell")) end
    local function paint(bb, x, y, w, h)
        local gr = K.grid(w, h - 160, N + 1, N + 1)
        local rs, cs = sums()
        for r = 1, N do for c = 1, N do
            local ax, ay = gr.xy(r, c)
            ax, ay = x + ax, y + ay
            K.rbox(bb, ax + 4, ay + 4, gr.cell - 8, gr.cell - 8, given[r][c] and K.C.lblue or ((sel and sel[1] == r and sel[2] == c) and K.C.lyellow or K.WHITE), K.BLACK, 3, 16)
            if g[r][c] then K.drawText(bb, g[r][c], math.floor(gr.cell * 0.4), ax, ay, gr.cell, gr.cell, given[r][c] and K.C.navy or K.C.blue, true) end
        end end
        for i = 1, N do
            local ax, ay = gr.xy(i, N + 1)
            K.drawText(bb, "= " .. rowS[i], math.floor(gr.cell * 0.32), x + ax, y + ay, gr.cell, gr.cell, rs[i] == rowS[i] and K.C.green or (rs[i] > rowS[i] and K.C.red or K.BLACK), true)
            ax, ay = gr.xy(N + 1, i)
            K.drawText(bb, "= " .. colS[i], math.floor(gr.cell * 0.32), x + ax, y + ay, gr.cell, gr.cell, cs[i] == colS[i] and K.C.green or (cs[i] > colS[i] and K.C.red or K.BLACK), true)
        end
    end
    local function tap(tx, ty)
        local gr = K.grid(G.bw, G.bh - 160, N + 1, N + 1)
        local r, c = gr.hit(tx, ty)
        if not r or r > N or c > N or given[r][c] then return end
        sel = { r, c }
        G.redraw()
        K.input("Number 1–" .. maxV, "", function(t)
            local v, bad = typed(t, "Number", true); if bad then return end
            g[r][c] = (v and v >= 1 and v <= maxV) and math.floor(v) or nil
            if solved() then level = level + 1; st:saveSetting("level", level); st:flush(); level = level - 1 end
            status(); G.redraw(solved())
        end, g[r][c] and tostring(g[r][c]) or "", true)
    end
    setup()
    G = K.game{ keep = { app = "crosssums",
        get = function() if solved() then return nil end return { sol = sol, gv = given, g = g, rs = rowS, cs = colS, mx = maxV, lv = level } end,
        set = function(t) if t.lv ~= level or type(t.sol) ~= "table" or #t.sol ~= N or type(t.g) ~= "table" or type(t.gv) ~= "table" or type(t.rs) ~= "table" or type(t.cs) ~= "table" then return false end for r = 1, N do t.g[r] = t.g[r] or {} t.gv[r] = t.gv[r] or {} if type(t.sol[r]) ~= "table" then return false end end sol, given, g, rowS, colS, maxV, sel = t.sol, t.gv, t.g, t.rs, t.cs, tonumber(t.mx) or maxV, nil end },
        title = "Cross Sums", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Next ▶", callback = function() if solved() then level = level + 1 end setup(); status(); G.redraw(true) end },
          { text = "Restart", callback = function() for r = 1, N do for c = 1, N do if not given[r][c] then g[r][c] = nil end end end status(); G.redraw() end },
          { text = "Rules", callback = function() K.viewer("Cross Sums", "Fill each blank cell with a whole number so that every row adds up to the total on its right and every column adds up to the total underneath. Totals turn green when they match. Blue cells are given. Any numbers that balance count!") end } } } }
    status(); G.show()
end
