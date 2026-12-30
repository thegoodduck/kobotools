-- Practice Log: Minutes practised per day for an instrument, language or skill: streak, weekly totals and a colour chart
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
    local st = K.settings("practicelog")
    local s = st:readSetting("s") or { skill = "Piano", goal = 20, log = {} }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        local today = K.dayNum(K.today())
        local streak, d = 0, today
        if not s.log[K.ymd(d)] then d = d - 1 end
        while (s.log[K.ymd(d)] or 0) > 0 do streak = streak + 1; d = d - 1 end
        local week, total = 0, 0
        for k = 0, 6 do week = week + (s.log[K.ymd(today - k)] or 0) end
        for _, v in pairs(s.log) do total = total + v end
        K.drawText(bb, s.skill, 36, x, y + 6, w, 46, K.C.purple, true)
        K.drawText(bb, string.format("streak %d days · this week %d min · all time %s h", streak, week, K.fmt(total / 60, 1)), 24, x, y + 54, w, 34, K.DARK, true)
        local today_m = s.log[K.today()] or 0
        K.rrect(bb, x + 40, y + 100, w - 80, 40, K.LIGHT, 20)
        K.rrect(bb, x + 40, y + 100, math.max(40, math.floor((w - 80) * math.min(1, today_m / s.goal))), 40, today_m >= s.goal and K.C.green or K.C.purple, 20)
        K.drawText(bb, "Today " .. today_m .. " / " .. s.goal .. " min", 24, x + 40, y + 100, w - 80, 40, K.BLACK, true)
        -- 8 weeks of squares, GitHub-style
        local cell = math.floor(math.min((w - 80) / 8, (h - 260) / 7))
        local start = today - 55
        local wd0 = (tonumber(K.dayDate("%w", start)) + 6) % 7
        start = start - wd0
        for k = 0, 55 + wd0 do
            local dn = start + k
            if dn > today then break end
            local v = s.log[K.ymd(dn)] or 0
            local t = math.min(1, v / math.max(1, s.goal))
            local col = v == 0 and K.rgb(0xEE, 0xEE, 0xF2) or K.rgb(math.floor(230 - 130 * t), math.floor(200 - 160 * t), math.floor(250 - 60 * t))
            local cx, cy = x + 40 + math.floor(k / 7) * cell, y + 170 + (k % 7) * cell
            K.fill(bb, cx + 2, cy + 2, cell - 4, cell - 4, col)
        end
        for i, n in ipairs({ "M", "T", "W", "T", "F", "S", "S" }) do K.drawTextL(bb, n, 20, x + 14, y + 170 + (i - 1) * cell + cell / 2 - 10, K.GRAY) end
    end
    G = K.game{ title = "Practice Log", color = K.C.purple, paint = paint, on_close = on_close, rows = {
        { { text = "+10 min", callback = function() s.log[K.today()] = (s.log[K.today()] or 0) + 10; save(); G.redraw() end },
          { text = "+ Minutes…", callback = function() K.input("Minutes practised today", "", function(t) local v = typed(t, "Minutes practised today"); if v then s.log[K.today()] = math.max(0, (s.log[K.today()] or 0) + math.floor(v)); save(); G.redraw() end end, "", true) end },
          { text = "Skill…", callback = function() K.form("Practice", { { "What are you practising?", s.skill }, { "Daily goal (minutes)", s.goal, num = true } }, function(v) local goal, bad = typed(v[2], "Daily goal (minutes)", true); if bad then return end s.skill = v[1]; s.goal = math.max(1, goal or 20); save(); G.redraw() end) end } } } }
    G.set("Little and often beats long and rare"); G.show()
end
