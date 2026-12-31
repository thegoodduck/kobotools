-- Money Jars: Savings goals as colourful jars that fill up as you add money

-- ENGINE START
-- add to the cent, never below 0 (repeated 0.10 deposits used to drift to 0.30000000000000004)
local function addMoney(have, x)
    local c = math.floor((tonumber(have) or 0) * 100 + 0.5) + math.floor((tonumber(x) or 0) * 100 + 0.5)
    return math.max(0, c) / 100
end
-- 250 -> "250", 12.5 -> "12.50" (the jar showed whole units only: 199.60 read as "200 / 200")
local function money(v)
    v = math.floor((tonumber(v) or 0) * 100 + 0.5) / 100
    if v == math.floor(v) then return string.format("%d", v) end
    return string.format("%.2f", v)
end
local function percent(have, goal) -- whole percent, rounded down so 100% means really there
    if not goal or goal <= 0 then return 0 end
    return math.min(100, math.floor(have / goal * 100 + 1e-9))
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
    local st = K.settings("moneyjars")
    local jars = st:readSetting("jars") or { { name = "Holiday", goal = 1000, have = 250 }, { name = "New e-reader", goal = 200, have = 120 } }
    local sel = 1
    local G
    local function save() st:saveSetting("jars", jars); st:flush() end
    local function paint(bb, x, y, w, h)
        local n = math.max(1, #jars)
        local per = math.min(3, n)
        local jw = math.floor(w / per)
        local jh = math.floor(h / math.ceil(n / per))
        for i, j in ipairs(jars) do
            local jx, jy = x + ((i - 1) % per) * jw, y + math.floor((i - 1) / per) * jh
            local bw, bh = jw - 60, jh - 140
            local bx, by = jx + 30, jy + 60
            local pct = j.goal > 0 and math.min(1, j.have / j.goal) or 0
            K.rbox(bb, bx, by, bw, bh, K.WHITE, sel == i and K.C.orange or K.BLACK, sel == i and 7 or 4, 30)
            K.fill(bb, bx + 4, by + bh - 4 - math.floor((bh - 8) * pct), bw - 8, math.floor((bh - 8) * pct), K.SEQ[(i - 1) % #K.SEQ + 1])
            K.fill(bb, bx - 10, by - 20, bw + 20, 24, K.C.brown)
            K.drawText(bb, j.name, 30, jx, jy + 10, jw, 40, K.BLACK, true)
            K.drawText(bb, percent(j.have, j.goal) .. "%", 40, bx, by, bw, bh, pct > 0.5 and K.WHITE or K.BLACK, true)
            K.drawText(bb, money(j.have) .. " / " .. money(j.goal), 26, jx, jy + jh - 70, jw, 40, K.DARK)
        end
    end
    G = K.game{ title = "Money Jars", color = K.C.green, paint = paint, on_close = on_close,
        tap = function(tx, ty)
            local n = math.max(1, #jars)
            local per = math.min(3, n)
            local i = math.floor(ty / math.floor(G.bh / math.ceil(n / per))) * per + math.floor(tx / math.floor(G.bw / per)) + 1
            if jars[i] then sel = i; G.set(jars[i].name .. " selected"); G.redraw() end
        end,
        rows = { { { text = "Add money", bg = K.C.lgreen, callback = function() local j = jars[sel]; if j then K.input("Add to " .. j.name, "amount (negative = take out)", function(t) local x = typed(t, "Amount"); if x then j.have = addMoney(j.have, x); save(); G.redraw() end end, "", true) end end },
            { text = "＋ Jar", callback = function() K.form("New jar", { { "Saving for", "" }, { "Goal amount", 500, num = true } }, function(v) local goal, bad = typed(v[2], "Goal amount"); if bad then return end if v[1] ~= "" then jars[#jars + 1] = { name = v[1], goal = goal or 500, have = 0 }; sel = #jars; save(); G.redraw(true) end end) end },
            { text = "Delete", callback = function() local j = jars[sel]; if j then K.confirm("Delete jar " .. j.name .. "?", function() table.remove(jars, sel); sel = 1; save(); G.redraw(true) end) end end } } } }
    G.set("Tap a jar to select it"); G.show()
end
