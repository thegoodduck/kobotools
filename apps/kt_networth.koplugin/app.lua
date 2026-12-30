-- Net Worth: Track assets and debts over time with a colour chart of your net worth
return function(on_close)
    local K = require("ktkit")
    local st = K.settings("networth")
    local items = st:readSetting("items") or { { name = "Chequing", v = 2500, debt = false }, { name = "Savings", v = 8000, debt = false }, { name = "Credit card", v = 900, debt = true } }
    local hist = st:readSetting("hist") or {}
    -- repair a damaged file, keeping every account and chart point that is still readable
    if type(items) ~= "table" then items = {} end
    if type(hist) ~= "table" then hist = {} end
    for i = #items, 1, -1 do
        local it = items[i]
        if type(it) ~= "table" then table.remove(items, i)
        else
            if type(it.name) ~= "string" then it.name = "Account" end
            if type(it.v) ~= "number" then it.v = 0 end
            if type(it.debt) ~= "boolean" then it.debt = false end
        end
    end
    for i = #hist, 1, -1 do
        local e = hist[i]
        if type(e) ~= "table" or type(e[2]) ~= "number" then table.remove(hist, i)
        elseif type(e[1]) ~= "string" then e[1] = "?" end
    end
    local G
    local function save() st:saveSetting("items", items); st:saveSetting("hist", hist); st:flush() end
    local function totals() local a, d = 0, 0 for _, it in ipairs(items) do if it.debt then d = d + it.v else a = a + it.v end end return a, d end
    local function paint(bb, x, y, w, h)
        local a, d = totals()
        K.drawText(bb, "Net worth " .. K.fmt(a - d, 0), 42, x, y + 6, w, 56, (a - d) >= 0 and K.C.green or K.C.red, true)
        K.drawText(bb, "Assets " .. K.fmt(a, 0) .. "   ·   Debts " .. K.fmt(d, 0), 26, x, y + 62, w, 36, K.DARK)
        -- assets vs debts bar
        local bw = w - 80
        local tot = math.max(1, a + d)
        K.rrect(bb, x + 40, y + 110, math.floor(bw * a / tot), 34, K.C.green, 8)
        K.rrect(bb, x + 40 + math.floor(bw * a / tot), y + 110, math.floor(bw * d / tot), 34, K.C.red, 8)
        local pts = {}
        for _, e in ipairs(hist) do pts[#pts + 1] = e[2] end
        local ch = math.floor(h * 0.36)
        K.lineChart(bb, x + 10, y + 160, w - 20, ch, pts, K.C.blue, function(v) return K.fmt(v, 0) end)
        if #hist > 0 then
            K.drawTextL(bb, hist[1][1], 20, x + 60, y + 164 + ch, K.DARK)
            K.drawTextL(bb, hist[#hist][1], 20, x + w - 60 - K.textWidth(hist[#hist][1], 20), y + 164 + ch, K.DARK)
        end
        local ty = y + 200 + ch
        local colw = math.floor((w - 40) / 2)
        local ya, yd = ty, ty
        K.drawTextL(bb, "Assets", 28, x + 20, ty - 8, K.C.green, true)
        K.drawTextL(bb, "Debts", 28, x + 20 + colw, ty - 8, K.C.red, true)
        for _, it in ipairs(items) do
            local cx = it.debt and (x + 20 + colw) or (x + 20)
            local yy = (it.debt and yd or ya) + 36
            if yy + 34 < y + h then
                K.drawTextL(bb, it.name, 24, cx, yy, K.BLACK)
                local s = K.fmt(it.v, 0)
                K.drawTextL(bb, s, 24, cx + colw - 30 - K.textWidth(s, 24), yy, it.debt and K.C.red or K.C.green, true)
            end
            if it.debt then yd = yd + 34 else ya = ya + 34 end
        end
    end
    local function editItem(i)
        local it = items[i] or { name = "", v = 0, debt = false }
        K.form(i and "Edit" or "New account", { { "Name", it.name }, { "Value", it.v, num = true }, { "Is it a debt? (yes/no)", it.debt and "yes" or "no" } }, function(v)
            local n = { name = v[1] ~= "" and v[1] or "Account", v = tonumber(v[2]) or 0, debt = (v[3] or ""):lower():sub(1, 1) == "y" }
            if i then items[i] = n else items[#items + 1] = n end
            save(); G.redraw()
        end)
    end
    G = K.game{ title = "Net Worth", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Add", callback = function() editItem(nil) end },
          { text = "Update…", callback = function() local o = {} for i, it in ipairs(items) do o[i] = it.name .. " — " .. K.fmt(it.v, 0) end o[#o + 1] = "(delete one…)"
              K.choose("Update which?", o, function(i) if i <= #items then editItem(i) else local o2 = {} for j, it in ipairs(items) do o2[j] = it.name end K.choose("Delete which?", o2, function(j) table.remove(items, j); save(); G.redraw() end) end end) end },
          { text = "Snapshot", callback = function()
              local a, d = totals()
              if #hist > 0 and hist[#hist][1] == K.today() then hist[#hist][2] = a - d else hist[#hist + 1] = { K.today(), a - d } end
              save(); G.set("Saved today's net worth to the chart"); G.redraw()
          end } } } }
    G.set("Update values, then Snapshot to add a point to the chart"); G.show()
end
