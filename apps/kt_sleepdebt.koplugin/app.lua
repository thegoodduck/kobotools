-- Sleep Debt: Log hours slept each night; see your sleep debt against your need over the last two weeks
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
    local st = K.settings("sleepdebt")
    local s = st:readSetting("s") or { need = 8, log = {} }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        local today = K.dayNum(K.today())
        local vals, debt = {}, 0
        for k = 13, 0, -1 do
            local d = K.ymd(today - k)
            local v = s.log[d]
            vals[#vals + 1] = { K.dayDate("%a", (today - k)):sub(1, 2), v or 0 }
            if v then debt = debt + (s.need - v) end
        end
        local logged = 0
    for _, v in ipairs(vals) do if v[2] > 0 then logged = logged + 1 end end
    if logged == 0 then K.drawText(bb, "No nights logged yet", 36, x, y + 10, w, 56, K.GRAY, true) else
    K.drawText(bb, debt > 0 and string.format("Sleep debt: %s h", K.fmt(debt, 1)) or string.format("Well rested: +%s h", K.fmt(-debt, 1)), 40, x, y + 10, w, 56, debt > 5 and K.C.red or (debt > 0 and K.C.orange or K.C.green), true) end
        local cx, cy, cw, chh = x + 30, y + 90, w - 60, math.floor(h * 0.55)
        local bw = cw / 14
        local maxh = 12
        for i, v in ipairs(vals) do
            local hh = math.floor(chh * v[2] / maxh)
            K.fill(bb, cx + (i - 1) * bw + 4, cy + chh - hh, bw - 8, hh, v[2] >= s.need and K.C.blue or (v[2] >= s.need - 1.5 and K.C.lblue or K.C.orange))
            K.drawText(bb, v[1], 20, cx + (i - 1) * bw, cy + chh + 4, bw, 22, K.DARK)
            if v[2] > 0 then K.drawText(bb, K.fmt(v[2], 1), 16, cx + (i - 1) * bw, cy + chh - hh - 24, bw, 22, K.DARK) end
        end
        local ny = cy + chh - chh * s.need / maxh
        K.fill(bb, cx, ny - 1, cw, 3, K.C.green)
        K.drawTextL(bb, "need " .. K.fmt(s.need, 1) .. " h", 18, cx + 4, ny - 26, K.C.green, true)
        K.drawWrapped(bb, "Debt adds up the shortfall over the nights you've logged in the last 14 days. Paying it back takes a few early nights, not one long lie-in.", 22, x + 30, cy + chh + 50, w - 60, K.DARK)
    end
    G = K.game{ title = "Sleep Debt", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Last night…", callback = function() K.input("Hours slept last night", "e.g. 7.5", function(t) local v = typed(t, "Hours slept last night"); if v then s.log[K.today()] = v; save(); G.redraw() end end, "", true) end },
          { text = "Other night…", callback = function() K.form("Hours slept", { { "Date (YYYY-MM-DD)", K.ymd(K.dayNum(K.today()) - 1) }, { "Hours", "", num = true } }, function(v) local h = typed(v[2], "Hours"); if K.dayNum(v[1]) and h then s.log[v[1]] = h; save(); G.redraw() end end) end },
          { text = "My need…", callback = function() K.input("Hours of sleep you need", "", function(t) local v = typed(t, "Hours of sleep you need"); if v then s.need = v; save(); G.redraw() end end, tostring(s.need), true) end } } } }
    G.set("Log each morning"); G.show()
end
