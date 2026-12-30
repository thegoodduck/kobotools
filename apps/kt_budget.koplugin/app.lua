-- Budget: Monthly budget envelopes with spending per category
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
    local st = K.settings("budget")
    local month = os.date("%Y-%m")
    local cats = st:readSetting("cats") or { { name = "Groceries", limit = 400 }, { name = "Transport", limit = 120 }, { name = "Fun", limit = 150 }, { name = "Bills", limit = 600 } }
    local spend = st:readSetting("spend") or {}
    -- repair a damaged file, keeping every entry that is still readable
    if type(cats) ~= "table" then cats = {} end
    if type(spend) ~= "table" then spend = {} end
    for i = #cats, 1, -1 do
        local c = cats[i]
        if type(c) ~= "table" or type(c.name) ~= "string" then table.remove(cats, i)
        elseif type(c.limit) ~= "number" then c.limit = 0 end
    end
    for i = #spend, 1, -1 do
        local e = spend[i]
        if type(e) ~= "table" or type(e.amount) ~= "number" then table.remove(spend, i)
        else
            if type(e.cat) ~= "string" then e.cat = "?" end
            if type(e.date) ~= "string" then e.date = nil end
        end
    end
    local G
    local function save() st:saveSetting("cats", cats); st:saveSetting("spend", spend); st:flush() end
    local function spent(cat)
        local s = 0
        for _, e in ipairs(spend) do if e.month == month and e.cat == cat then s = s + e.amount end end
        return s
    end
    local function status()
        local tl, ts = 0, 0
        for _, c in ipairs(cats) do tl = tl + c.limit; ts = ts + spent(c.name) end
        G.set(string.format("%s   spent %.2f of %.2f   left %.2f", month, ts, tl, tl - ts))
    end
    local function paint(bb, x, y, w, h)
        local rh = math.min(140, math.floor(h / math.max(1, #cats)))
        for i, c in ipairs(cats) do
            local yy = y + (i - 1) * rh
            if yy + rh > y + h then break end
            local s = spent(c.name)
            local pct = c.limit > 0 and s / c.limit or 0
            local col = pct > 1 and K.C.red or (pct > 0.8 and K.C.orange or K.C.green)
            K.rbox(bb, x, yy + 6, w, rh - 12, K.WHITE, K.GRAY, 2, 14)
            K.drawTextL(bb, c.name, 32, x + 20, yy + 16, K.BLACK, true)
            K.drawText(bb, string.format("%.2f / %.2f", s, c.limit), 28, x + w - 360, yy + 12, 340, 44, col, true)
            K.fill(bb, x + 20, yy + rh - 48, w - 40, 26, K.GRAY_E)
            K.fill(bb, x + 20, yy + rh - 48, math.floor((w - 40) * math.min(1, pct)), 26, col)
        end
    end
    local function tap(tx, ty)
        local rh = math.min(140, math.floor(G.bh / math.max(1, #cats)))
        local c = cats[math.floor(ty / rh) + 1]
        if not c then return end
        K.input("Spend in " .. c.name, "amount", function(t)
            local a = typed(t, "Spend in " .. c.name)
            if a then spend[#spend + 1] = { month = month, cat = c.name, amount = a, date = K.today() }; save(); status(); G.redraw() end
        end, "", true)
    end
    G = K.game{ title = "Budget", color = K.C.teal, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀ Month", callback = function() local y, m = month:match("(%d+)-(%d+)"); y, m = tonumber(y), tonumber(m) - 1; if m < 1 then m, y = 12, y - 1 end month = string.format("%04d-%02d", y, m); status(); G.redraw() end },
          { text = "Month ▶", callback = function() local y, m = month:match("(%d+)-(%d+)"); y, m = tonumber(y), tonumber(m) + 1; if m > 12 then m, y = 1, y + 1 end month = string.format("%04d-%02d", y, m); status(); G.redraw() end },
          { text = "History", callback = function()
            local t = {}
            for i = #spend, 1, -1 do local e = spend[i]; if e.month == month then t[#t + 1] = string.format("%s  %-12s %.2f", e.date or "", e.cat, e.amount) end end
            K.viewer("Spending " .. month, #t > 0 and table.concat(t, "\n") or "Nothing yet", { mono = true }) end } },
        { { text = "＋ Category", callback = function() K.form("New category", { { "Name", "" }, { "Monthly limit", 100, num = true } }, function(v) local lim, bad = typed(v[2], "Monthly limit"); if bad then return end if v[1] ~= "" then cats[#cats + 1] = { name = v[1], limit = lim or 100 }; save(); status(); G.redraw() end end) end },
          { text = "Edit limits", callback = function()
            local names = {} for i, c in ipairs(cats) do names[i] = c.name .. " (" .. c.limit .. ")" end
            K.choose("Category", names, function(i) K.form(cats[i].name, { { "Name", cats[i].name }, { "Limit", cats[i].limit, num = true } }, function(v)
                local lim, bad = typed(v[2], "Limit"); if bad then return end
                if v[1] == "" then table.remove(cats, i) else cats[i].name = v[1]; cats[i].limit = lim or cats[i].limit end
                save(); status(); G.redraw() end) end) end },
          { text = "Undo last", callback = function() table.remove(spend); save(); status(); G.redraw() end } } } }
    G.set("Tap a category to add spending"); status(); G.show()
end
