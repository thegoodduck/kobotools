-- Debt Payoff: Plan paying off debts with the snowball or avalanche method; see the debt-free date and chart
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
    local st = K.settings("debtpayoff")
    local debts = st:readSetting("debts") or { { name = "Credit card", bal = 3200, apr = 21.9, min = 90 }, { name = "Car loan", bal = 8400, apr = 6.5, min = 220 }, { name = "Student loan", bal = 12000, apr = 4.2, min = 130 } }
    local extra = st:readSetting("extra", 150)
    local method = st:readSetting("method", "avalanche")
    local G
    local function save() st:saveSetting("debts", debts); st:saveSetting("extra", extra); st:saveSetting("method", method); st:flush() end
    local function simulate()
        local d = {}
        for i, x in ipairs(debts) do d[i] = { name = x.name, bal = x.bal, apr = x.apr, min = x.min, paidOff = nil } end
        local months, interest, totals = 0, 0, {}
        local budget = extra
        for _, x in ipairs(d) do budget = budget + x.min end
        while months < 600 do
            local remaining = 0
            for _, x in ipairs(d) do remaining = remaining + x.bal end
            totals[#totals + 1] = remaining
            if remaining <= 0.005 then break end
            months = months + 1
            for _, x in ipairs(d) do if x.bal > 0 then local i = x.bal * x.apr / 1200; x.bal = x.bal + i; interest = interest + i end end
            local pay = budget
            for _, x in ipairs(d) do if x.bal > 0 then local p = math.min(x.min, x.bal); x.bal = x.bal - p; pay = pay - p end end
            local order = {}
            for i, x in ipairs(d) do if x.bal > 0 then order[#order + 1] = i end end
            table.sort(order, function(a, b) if method == "avalanche" then return d[a].apr > d[b].apr end return d[a].bal < d[b].bal end)
            for _, i in ipairs(order) do if pay <= 0 then break end local p = math.min(pay, d[i].bal); d[i].bal = d[i].bal - p; pay = pay - p end
            for _, x in ipairs(d) do if x.bal <= 0.005 and not x.paidOff then x.bal = 0; x.paidOff = months end end
        end
        return months, interest, totals, d
    end
    local function paint(bb, x, y, w, h)
        local months, interest, totals, d = simulate()
        if months >= 600 then K.drawText(bb, "Payments are too small to ever clear these debts.", 30, x, y, w, 100, K.C.red, true) return end
        local free = os.date("%B %Y", os.time() + months * 30.44 * 86400)
        K.drawText(bb, "Debt-free in " .. months .. " months · " .. free, 34, x, y + 6, w, 46, K.C.green, true)
        K.drawText(bb, string.format("Total interest %s · method: %s · extra %s/month", K.fmt(interest, 0), method, K.fmt(extra, 0)), 24, x, y + 54, w, 34, K.DARK)
        local pts = {}
        local step = math.max(1, math.ceil(#totals / 60))
        for i = 1, #totals, step do pts[#pts + 1] = totals[i] end
        pts[#pts + 1] = 0
        K.lineChart(bb, x + 10, y + 100, w - 20, math.floor(h * 0.42), pts, K.C.red, function(v) return K.fmt(v, 0) end)
        local ty = y + 120 + math.floor(h * 0.42)
        for i, x2 in ipairs(d) do
            local yy = ty + (i - 1) * 64
            if yy + 60 > y + h then break end
            local c = K.SEQ[(i - 1) % #K.SEQ + 1]
            K.rrect(bb, x + 20, yy + 10, 28, 28, c, 8)
            K.drawTextL(bb, debts[i].name, 28, x + 60, yy + 4, K.BLACK, true)
            K.drawTextL(bb, string.format("%s at %s%% · min %s", K.fmt(debts[i].bal, 0), K.fmt(debts[i].apr, 2), K.fmt(debts[i].min, 0)), 22, x + 60, yy + 38, K.DARK)
            local when = x2.paidOff and ("paid off month " .. x2.paidOff) or "—"
            K.drawTextL(bb, when, 24, x + w - K.textWidth(when, 24) - 20, yy + 14, c, true)
        end
    end
    local function editDebt(i)
        local dd = debts[i] or { name = "", bal = 1000, apr = 10, min = 50 }
        K.form(i and "Edit debt" or "New debt", { { "Name", dd.name }, { "Balance", dd.bal, num = true }, { "Interest rate % (APR)", dd.apr, num = true }, { "Minimum payment / month", dd.min, num = true } }, function(v)
            local nums, labels = {}, { "Balance", "Interest rate % (APR)", "Minimum payment / month" }
            for k = 1, 3 do local x, bad = typed(v[k + 1], labels[k]); if bad then return end nums[k] = x or 0 end
            local n = { name = v[1] ~= "" and v[1] or "Debt", bal = nums[1], apr = nums[2], min = nums[3] }
            if i then debts[i] = n else debts[#debts + 1] = n end
            save(); G.redraw()
        end)
    end
    G = K.game{ title = "Debt Payoff", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Add debt", callback = function() editDebt(nil) end },
          { text = "Edit…", callback = function() local o = {} for i, d in ipairs(debts) do o[i] = d.name end o[#o + 1] = "(delete a debt…)"
              K.choose("Edit which?", o, function(i) if i <= #debts then editDebt(i) else local o2 = {} for j, d in ipairs(debts) do o2[j] = d.name end K.choose("Delete which?", o2, function(j) table.remove(debts, j); save(); G.redraw() end) end end) end },
          { text = "Extra/month", callback = function() K.input("Extra payment each month", "", function(t) extra = typed(t, "Extra payment each month") or extra; save(); G.redraw() end, tostring(extra), true) end },
          { text = "Method", callback = function() method = method == "avalanche" and "snowball" or "avalanche"; save(); G.set(method == "avalanche" and "Avalanche: highest interest first (cheapest)" or "Snowball: smallest balance first (quick wins)"); G.redraw() end } } } }
    G.set(method == "avalanche" and "Avalanche: highest interest first (cheapest)" or "Snowball: smallest balance first (quick wins)"); G.show()
end
