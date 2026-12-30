-- Factor Tree: Break any number into primes as a colourful factor tree, with its divisors listed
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
    local st = K.settings("factortree")
    local n = st:readSetting("n", 360)
    local G
    local function smallestFactor(v) if v % 2 == 0 then return 2 end local d = 3 while d * d <= v do if v % d == 0 then return d end d = d + 2 end return v end
    local function build(v)
        local f = smallestFactor(v)
        if f == v then return { v = v, prime = true } end
        return { v = v, l = { v = f, prime = true }, r = build(v / f) }
    end
    local PC = {}
    local function primeCol(p) if not PC[p] then local k = 0 for _ in pairs(PC) do k = k + 1 end PC[p] = K.SEQ[k % #K.SEQ + 1] end return PC[p] end
    local function paint(bb, x, y, w, h)
        PC = {}
        local tree = build(n)
        local depth = 0
        local t = tree
        while t.r do depth = depth + 1; t = t.r end
        local lh = math.min(110, math.floor((h - 220) / math.max(1, depth + 1)))
        local function draw(node, cx, cy, spread)
            local r = 42
            if node.l then
                local lx, rx = cx - spread, cx + spread * 0.6
                K.line(bb, cx, cy, lx, cy + lh, 4, K.GRAY); K.line(bb, cx, cy, rx, cy + lh, 4, K.GRAY)
                draw(node.l, lx, cy + lh, spread * 0.6)
                draw(node.r, rx, cy + lh, spread * 0.85)
            end
            local col = node.prime and primeCol(node.v) or K.rgb(0xE8, 0xE8, 0xF0)
            K.circle(bb, cx, cy, r, col)
            K.drawText(bb, K.fmt(node.v, 0), node.v >= 10000 and 20 or 28, cx - r, cy - r, 2 * r, 2 * r, node.prime and K.WHITE or K.BLACK, true)
        end
        draw(tree, x + w * 0.42, y + 60, math.min(160, w * 0.18))
        -- factorisation
        local cnt, order = {}, {}
        local v = n
        while v > 1 do local f = smallestFactor(v); if not cnt[f] then order[#order + 1] = f end cnt[f] = (cnt[f] or 0) + 1; v = v / f end
        local parts, nd = {}, 1
        for _, p in ipairs(order) do parts[#parts + 1] = p .. (cnt[p] > 1 and ("^" .. cnt[p]) or ""); nd = nd * (cnt[p] + 1) end
        local ty = y + h - 150
        K.drawText(bb, K.fmt(n, 0) .. " = " .. table.concat(parts, " × "), 34, x, ty, w, 46, K.C.navy, true)
        local divs = {}
        for d = 1, math.floor(math.sqrt(n)) do if n % d == 0 then divs[#divs + 1] = d; if d * d ~= n then divs[#divs + 1] = n / d end end end
        table.sort(divs)
        local ds = {}
        for i, d in ipairs(divs) do if i > 24 then ds[#ds + 1] = "…"; break end ds[#ds + 1] = K.fmt(d, 0) end
        K.drawWrapped(bb, nd .. " divisors: " .. table.concat(ds, ", ") .. (#order == 1 and cnt[order[1]] == 1 and "  — prime!" or ""), 22, x + 20, ty + 54, w - 40, K.DARK)
    end
    local function set(v) if v and v >= 2 and v < 1e12 then n = math.floor(v); st:saveSetting("n", n); st:flush(); G.redraw(true) end end
    G = K.game{ title = "Factor Tree", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Number…", callback = function() K.input("Number to factor (2 to 10^12)", "", function(t) set(typed(t, "Number to factor", true)) end, tostring(n), true) end },
          { text = "−1", callback = function() set(n - 1) end }, { text = "+1", callback = function() set(n + 1) end },
          { text = "Random", callback = function() K.seed(); set(math.random(12, 5000)) end } } } }
    G.set("Each prime has its own colour"); G.show()
end
