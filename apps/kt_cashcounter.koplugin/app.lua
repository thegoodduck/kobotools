-- Cash Counter: Count banknotes and coins by denomination for a quick till or savings total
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
    local st = K.settings("cashcounter")
    local DEN = st:readSetting("den") or { 100, 50, 20, 10, 5, 2, 1, 0.5, 0.2, 0.1, 0.05, 0.01 }
    local cnt = st:readSetting("cnt") or {}
    local sel = 1
    local G
    local function save() st:saveSetting("cnt", cnt); st:flush() end
    local function total() local s = 0 for i, d in ipairs(DEN) do s = s + d * (cnt[i] or 0) end return s end
    local function paint(bb, x, y, w, h)
        local rh = math.floor((h - 90) / #DEN)
        for i, d in ipairs(DEN) do
            local yy = y + (i - 1) * rh
            local note = d >= 5
            K.rbox(bb, x, yy + 3, w, rh - 6, sel == i and K.C.lyellow or (note and K.C.lgreen or K.C.lbrown), sel == i and K.C.orange or K.GRAY, sel == i and 4 or 1, 10)
            K.drawTextL(bb, K.fmt(d, 2), 30, x + 20, yy + rh / 2 - 18, K.BLACK, true)
            K.drawText(bb, "× " .. (cnt[i] or 0), 30, x + w / 2 - 100, yy, 200, rh, K.BLACK, true)
            local sub = K.fmt(d * (cnt[i] or 0), 2)
            K.drawTextL(bb, sub, 30, x + w - 30 - K.textWidth(sub, 30), yy + rh / 2 - 18, K.C.navy)
        end
        local ts = "Total " .. K.fmt(total(), 2)
        K.drawText(bb, ts, 48, x, y + h - 80, w, 70, K.C.green, true)
    end
    G = K.game{ title = "Cash Counter", color = K.C.green, paint = paint, on_close = on_close,
        tap = function(_, ty) local rh = math.floor((G.bh - 90) / #DEN); local i = math.floor(ty / rh) + 1; if DEN[i] then sel = i; G.redraw() end end,
        rows = { { { text = "−1", callback = function() cnt[sel] = math.max(0, (cnt[sel] or 0) - 1); save(); G.redraw() end }, { text = "+1", bg = K.C.lgreen, callback = function() cnt[sel] = (cnt[sel] or 0) + 1; save(); G.redraw() end },
            { text = "+10", callback = function() cnt[sel] = (cnt[sel] or 0) + 10; save(); G.redraw() end },
            { text = "Set…", callback = function() K.input("How many?", "", function(t) local n, bad = typed(t, "How many?", true); if bad then return end cnt[sel] = math.max(0, n or 0); save(); G.redraw() end, tostring(cnt[sel] or 0), true) end },
            { text = "Clear", callback = function() cnt = {}; save(); G.redraw(true) end } } } }
    G.set("Tap a denomination, then +/−"); G.show()
end
