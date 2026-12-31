-- Water Tracker: Tap glasses to log water; daily goal and 14-day history chart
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
    local st = K.settings("water")
    local log = st:readSetting("log") or {}
    local goal = st:readSetting("goal", 8)
    local G
    local function today() return log[K.today()] or 0 end
    -- glasses drawn: the goal, or more once you drink past it (up to 24). They used to keep the
    -- goal's row height, so glasses past the goal were drawn over the history chart.
    local function cells() return math.min(24, math.max(goal, today())) end
    local function set(n) log[K.today()] = math.max(0, n); st:saveSetting("log", log); st:flush(); G.set(today() .. " / " .. goal .. " glasses today"); G.redraw() end
    local function paint(bb, x, y, w, h)
        local gw = math.floor(w / 4)
        local gh = math.floor(h * 0.5 / math.ceil(cells() / 4))
        for i = 1, cells() do
            local gx, gy = x + ((i - 1) % 4) * gw, y + math.floor((i - 1) / 4) * gh
            local full = i <= today()
            K.poly(bb, { gx + 30, gy + 10, gx + gw - 30, gy + 10, gx + gw - 50, gy + gh - 10, gx + 50, gy + gh - 10 }, K.BLACK)
            K.poly(bb, { gx + 36, gy + 16, gx + gw - 36, gy + 16, gx + gw - 54, gy + gh - 16, gx + 54, gy + gh - 16 }, full and K.C.cyan or K.WHITE)
        end
        local vals = {}
        for d = 13, 0, -1 do local day = K.ymd(K.dayNum(K.today()) - d); vals[#vals + 1] = { day:sub(9, 10), log[day] or 0 } end
        K.bars(bb, x, y + math.floor(h * 0.55), w, math.floor(h * 0.45), vals, K.C.blue, function(v) return tostring(math.floor(v)) end)
    end
    local function tap(tx, ty)
        if ty > G.bh * 0.5 then return end
        local gw = math.floor(G.bw / 4)
        local gh = math.floor(G.bh * 0.5 / math.ceil(cells() / 4))
        local i = math.floor(ty / gh) * 4 + math.floor(tx / gw) + 1
        set(i == today() and i - 1 or i)
    end
    G = K.game{ title = "Water", color = K.C.cyan, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "− glass", callback = function() set(today() - 1) end }, { text = "+ glass", bg = K.C.lteal, callback = function() set(today() + 1) end },
          { text = "Goal…", callback = function() K.input("Daily goal (glasses)", "", function(t) goal = K.clamp(typed(t, "Daily goal (glasses)", true) or goal, 1, 20); st:saveSetting("goal", goal); st:flush(); set(today()) end, tostring(goal), true) end } } } }
    G.set(today() .. " / " .. goal .. " glasses today"); G.show()
end
