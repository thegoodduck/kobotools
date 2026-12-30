-- Split Bills: Share trip or household costs: log who paid, see balances in colour and the fewest payments to settle up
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
    local st = K.settings("splitbills")
    local s = st:readSetting("s") or { people = { "Ana", "Ben", "Cleo" }, items = {} }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function balances()
        local bal = {}
        for _, p in ipairs(s.people) do bal[p] = 0 end
        for _, it in ipairs(s.items) do
            local share = it.amt / #it.among
            bal[it.payer] = (bal[it.payer] or 0) + it.amt
            for _, p in ipairs(it.among) do bal[p] = (bal[p] or 0) - share end
        end
        return bal
    end
    local function settle()
        local bal = balances()
        local cred, debt = {}, {}
        for p, v in pairs(bal) do if v > 0.005 then cred[#cred + 1] = { p, v } elseif v < -0.005 then debt[#debt + 1] = { p, -v } end end
        table.sort(cred, function(a, b) return a[2] > b[2] end); table.sort(debt, function(a, b) return a[2] > b[2] end)
        local out, i, j = {}, 1, 1
        while i <= #debt and j <= #cred do
            local x = math.min(debt[i][2], cred[j][2])
            out[#out + 1] = { debt[i][1], cred[j][1], x }
            debt[i][2] = debt[i][2] - x; cred[j][2] = cred[j][2] - x
            if debt[i][2] < 0.005 then i = i + 1 end
            if cred[j][2] < 0.005 then j = j + 1 end
        end
        return out
    end
    local function paint(bb, x, y, w, h)
        local bal = balances()
        local total = 0
        for _, it in ipairs(s.items) do total = total + it.amt end
        K.drawText(bb, "Total spent " .. K.fmt(total, 2) .. " · " .. #s.items .. " expenses", 30, x, y + 6, w, 40, K.C.navy, true)
        local mx = 1
        for _, v in pairs(bal) do mx = math.max(mx, math.abs(v)) end
        local rh = math.floor(math.min(70, (h * 0.45) / math.max(1, #s.people)))
        local mid = x + w / 2
        for i, p in ipairs(s.people) do
            local ry = y + 60 + (i - 1) * rh
            local v = bal[p] or 0
            local bw = math.floor((w / 2 - 160) * math.abs(v) / mx)
            K.drawTextL(bb, p, 26, x + 20, ry + rh / 2 - 18, K.BLACK, true)
            if v >= 0 then K.rrect(bb, mid, ry + 10, math.max(4, bw), rh - 20, K.C.green, 8) else K.rrect(bb, mid - bw, ry + 10, math.max(4, bw), rh - 20, K.C.red, 8) end
            local lbl = (v >= 0 and "+" or "") .. K.fmt(v, 2)
            K.drawTextL(bb, lbl, 22, v >= 0 and (mid + bw + 8) or (mid - bw - 8 - K.textWidth(lbl, 22, true)), ry + rh / 2 - 15, v >= 0 and K.C.green or K.C.red, true)
        end
        K.fill(bb, mid - 1, y + 56, 3, #s.people * rh + 8, K.DARK)
        local ty = y + 80 + #s.people * rh
        K.drawTextL(bb, "To settle up:", 26, x + 20, ty, K.DARK, true)
        local pays = settle()
        if #pays == 0 then K.drawTextL(bb, "Everyone is even ✓", 26, x + 40, ty + 40, K.C.green, true) end
        for k, pmt in ipairs(pays) do
            local yy = ty + 40 + (k - 1) * 44
            if yy > y + h - 40 then break end
            K.drawTextL(bb, pmt[1], 26, x + 40, yy, K.C.red, true)
            K.drawTextL(bb, "→  pays  " .. K.fmt(pmt[3], 2) .. "  →", 26, x + 220, yy, K.BLACK)
            K.drawTextL(bb, pmt[2], 26, x + 560, yy, K.C.green, true)
        end
    end
    local function addExpense()
        K.choose("Who paid?", s.people, function(i)
            local payer = s.people[i]
            K.form("Expense paid by " .. payer, { { "What for", "" }, { "Amount", "", num = true }, { "Shared among (names, blank = everyone)", "" } }, function(v)
                local amt, bad = typed(v[2], "Amount"); if bad then return end
                if not amt or amt <= 0 then K.info("Enter an amount.") return end
                local among = {}
                if v[3] ~= "" then for n in v[3]:gmatch("[^,]+") do n = n:gsub("^%s+", ""):gsub("%s+$", ""); for _, p in ipairs(s.people) do if p:lower() == n:lower() then among[#among + 1] = p end end end end
                if #among == 0 then for _, p in ipairs(s.people) do among[#among + 1] = p end end
                s.items[#s.items + 1] = { what = v[1] ~= "" and v[1] or "Expense", amt = amt, payer = payer, among = among, d = K.today() }
                save(); G.redraw()
            end)
        end)
    end
    G = K.game{ title = "Split Bills", color = K.C.teal, paint = paint, on_close = on_close, rows = {
        { { text = "＋ Expense", callback = addExpense },
          { text = "List", callback = function()
              local t = {}
              for k = #s.items, 1, -1 do local it = s.items[k]; t[#t + 1] = string.format("%s  %s  %s paid %s (split %d)", it.d, it.what, it.payer, K.fmt(it.amt, 2), #it.among) end
              K.viewer("Expenses", #t > 0 and table.concat(t, "\n") or "No expenses yet.")
          end },
          { text = "People…", callback = function() K.input("Names, separated by commas", "", function(t) local n = {} for p in t:gmatch("[^,]+") do p = p:gsub("^%s+", ""):gsub("%s+$", ""); if p ~= "" then n[#n + 1] = p end end if #n >= 2 then s.people = n; save(); G.redraw(true) end end, table.concat(s.people, ", ")) end },
          { text = "Clear", callback = function() K.confirm("Delete all expenses (settled up)?", function() s.items = {}; save(); G.redraw(true) end, "Clear") end } } } }
    G.set("Green = is owed money, red = owes"); G.show()
end
