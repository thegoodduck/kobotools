-- Price Book: Track what everyday items cost at each store over time; charts show the trend and the cheapest shop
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
    local st = K.settings("pricebook")
    local items = st:readSetting("items") or { ["Milk 2L"] = { { d = K.ymd(K.dayNum(K.today()) - 60), p = 4.29, s = "Shop A" }, { d = K.ymd(K.dayNum(K.today()) - 20), p = 4.59, s = "Shop B" } } }
    local cur
    local G
    local function save() st:saveSetting("items", items); st:flush() end
    local function names() local n = {} for k in pairs(items) do n[#n + 1] = k end table.sort(n) return n end
    local function paint(bb, x, y, w, h)
        if not cur then local n = names(); cur = n[1] end
        if not cur then K.drawText(bb, "Add an item and its price", 30, x, y, w, h, K.GRAY) return end
        local log = items[cur]
        table.sort(log, function(a, b) return a.d < b.d end)
        K.drawText(bb, cur, 36, x, y + 6, w, 48, K.C.navy, true)
        local pts = {}
        for _, e in ipairs(log) do pts[#pts + 1] = e.p end
        K.lineChart(bb, x + 10, y + 60, w - 20, math.floor(h * 0.38), pts, K.C.orange, function(v) return K.fmt(v, 2) end)
        -- cheapest by store
        local by = {}
        for _, e in ipairs(log) do if not by[e.s] or e.p < by[e.s] then by[e.s] = e.p end end
        local vals = {}
        for s2, p in pairs(by) do vals[#vals + 1] = { s2:sub(1, 10), p } end
        table.sort(vals, function(a, b) return a[2] < b[2] end)
        local ty = y + 80 + math.floor(h * 0.38)
        K.drawTextL(bb, "Lowest price seen by store", 22, x + 20, ty, K.DARK, true)
        K.bars(bb, x + 20, ty + 30, w - 40, math.floor(h * 0.25), vals, K.SEQ, function(v) return K.fmt(v, 2) end)
        local first, last = log[1], log[#log]
        if first and last and first ~= last then
            local ch = (last.p / first.p - 1) * 100
            K.drawText(bb, string.format("%s → %s: %s%s%%", first.d, last.d, ch >= 0 and "+" or "", K.fmt(ch, 1)), 24, x, y + h - 50, w, 36, ch > 0 and K.C.red or K.C.green, true)
        end
    end
    G = K.game{ title = "Price Book", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Item…", callback = function() local n = names() n[#n + 1] = "＋ New item" K.choose("Item", n, function(i) if i <= #names() then cur = names()[i]; G.redraw() else K.input("New item (e.g. Eggs 12)", "", function(t) if t ~= "" then items[t] = {}; cur = t; save(); G.redraw() end end) end end) end },
          { text = "＋ Price", callback = function() if not cur then return end K.form("Price for " .. cur, { { "Price", "", num = true }, { "Store", "" }, { "Date", K.today() } }, function(v)
              local p = typed(v[1], "Price"); if not p then return end
              table.insert(items[cur], { p = p, s = v[2] ~= "" and v[2] or "?", d = K.dayNum(v[3]) and v[3] or K.today() }); save(); G.redraw()
          end) end },
          { text = "History", callback = function() if not cur then return end local t = {} for _, e in ipairs(items[cur]) do t[#t + 1] = e.d .. "  " .. K.fmt(e.p, 2) .. "  " .. e.s end K.viewer(cur, table.concat(t, "\n"), { mono = true }) end } } } }
    G.set("Know a good price when you see one"); G.show()
end
