-- Cycle Tracker: Log period start days; predicts the next period and fertile window on a colour calendar
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.cycle = function(on_close)
    local K = require("ktkit")
    local st = K.settings("cycle")
    local starts = st:readSetting("starts") or {}
    local plen = st:readSetting("plen", 5)
    local month = K.dayNum(K.today())
    local G
    local function save() st:saveSetting("starts", starts); st:saveSetting("plen", plen); st:flush() end
    local function avgLen()
        if #starts < 2 then return 28 end
        local s, n = 0, 0
        for i = math.max(2, #starts - 5), #starts do local d = K.dayNum(starts[i]) - K.dayNum(starts[i - 1]); if d > 15 and d < 60 then s = s + d; n = n + 1 end end
        return n > 0 and math.floor(s / n + 0.5) or 28
    end
    local function classify(dn)
        local L = avgLen()
        for _, s in ipairs(starts) do local sd = K.dayNum(s); if dn >= sd and dn < sd + plen then return "period" end end
        if #starts == 0 then return nil end
        local last = K.dayNum(starts[#starts])
        if dn < last then return nil end
        local k = math.floor((dn - last) / L)
        local base = last + k * L
        if k >= 1 and dn < base + plen then return "predicted" end
        local ov = base + L - 14
        if dn == ov then return "ovulation" end
        if dn >= ov - 5 and dn <= ov + 1 then return "fertile" end
        return nil
    end
    local function ymOf(dn) local t = os.date("*t", dn * 86400 + 43200); return t.year, t.month end
    local function paint(bb, x, y, w, h)
        local yr, mo = ymOf(month)
        local first = K.dayNum(string.format("%04d-%02d-01", yr, mo))
        local nextm = K.dayNum(string.format("%04d-%02d-01", mo == 12 and yr + 1 or yr, mo == 12 and 1 or mo + 1))
        local wd = tonumber(os.date("%w", first * 86400 + 43200)) -- 0 = Sunday
        K.drawText(bb, os.date("%B %Y", first * 86400 + 43200), 38, x, y + 4, w, 52, K.C.pink, true)
        local cw = math.floor((w - 20) / 7)
        local chh = math.floor((h * 0.62 - 100) / 6)
        for i, n in ipairs({ "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }) do K.drawText(bb, n, 22, x + 10 + (i - 1) * cw, y + 60, cw, 30, K.DARK, true) end
        local today = K.dayNum(K.today())
        for dn = first, nextm - 1 do
            local idx = wd + (dn - first)
            local cx, cy = x + 10 + (idx % 7) * cw, y + 96 + math.floor(idx / 7) * chh
            local k = classify(dn)
            local bg = k == "period" and K.C.red or (k == "predicted" and K.C.lred or (k == "ovulation" and K.C.purple or (k == "fertile" and K.C.lpurple or K.WHITE)))
            K.rbox(bb, cx + 3, cy + 3, cw - 6, chh - 6, bg, dn == today and K.BLACK or K.LIGHT, dn == today and 4 or 1, 10)
            K.drawText(bb, dn - first + 1, 28, cx, cy, cw, chh, (k == "period" or k == "ovulation") and K.WHITE or K.BLACK, dn == today)
        end
        local ly = y + 96 + 6 * chh + 10
        local leg = { { K.C.red, "Period" }, { K.C.lred, "Predicted" }, { K.C.lpurple, "Fertile" }, { K.C.purple, "Ovulation (est.)" } }
        for i, l in ipairs(leg) do
            local lx = x + 20 + ((i - 1) % 2) * (w / 2)
            local yy = ly + math.floor((i - 1) / 2) * 40
            K.rrect(bb, lx, yy + 4, 28, 28, l[1], 6)
            K.drawTextL(bb, l[2], 24, lx + 40, yy, K.BLACK)
        end
        local info = "Average cycle " .. avgLen() .. " days, period " .. plen .. " days."
        if #starts > 0 then
            local last = K.dayNum(starts[#starts])
            local nxt = last + avgLen()
            while nxt < today do nxt = nxt + avgLen() end
            info = info .. " Next period expected " .. os.date("%a %d %b", nxt * 86400 + 43200) .. " (in " .. (nxt - today) .. " days). Day " .. ((today - last) % avgLen() + 1) .. " of the cycle."
        else info = info .. " Tap a day and choose \"Period started\" to begin." end
        K.drawWrapped(bb, info, 24, x + 20, ly + 90, w - 40, K.DARK)
        K.drawWrapped(bb, "Predictions are estimates only and are not a method of contraception.", 20, x + 20, y + h - 34, w - 40, K.GRAY)
    end
    local function tap(tx, ty)
        local yr, mo = ymOf(month)
        local first = K.dayNum(string.format("%04d-%02d-01", yr, mo))
        local wd = tonumber(os.date("%w", first * 86400 + 43200))
        local cw = math.floor((G.bw - 20) / 7)
        local chh = math.floor((G.bh * 0.62 - 100) / 6)
        if ty < 96 then return end
        local idx = math.floor((ty - 96) / chh) * 7 + math.floor((tx - 10) / cw)
        local dn = first + idx - wd
        if idx < 0 or idx >= 42 or math.floor((ty - 96) / chh) >= 6 or ymOf(dn) ~= yr or select(2, ymOf(dn)) ~= mo then return end
        local ds = K.ymd(dn)
        local pos
        for i, s in ipairs(starts) do if s == ds then pos = i end end
        K.choose(os.date("%A %d %B", dn * 86400 + 43200), { pos and "Remove period start" or "Period started this day" }, function()
            if pos then table.remove(starts, pos) else starts[#starts + 1] = ds; table.sort(starts) end
            save(); G.redraw()
        end)
    end
    G = K.game{ title = "Cycle Tracker", color = K.C.pink, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "◀ Month", callback = function() local yr, mo = ymOf(month); month = K.dayNum(string.format("%04d-%02d-15", mo == 1 and yr - 1 or yr, mo == 1 and 12 or mo - 1)); G.redraw() end },
          { text = "Today", callback = function() month = K.dayNum(K.today()); G.redraw() end },
          { text = "Month ▶", callback = function() local yr, mo = ymOf(month); month = K.dayNum(string.format("%04d-%02d-15", mo == 12 and yr + 1 or yr, mo == 12 and 1 or mo + 1)); G.redraw() end },
          { text = "Period length", callback = function() K.input("Typical period length (days)", "", function(t) local n = tonumber(t); if n and n >= 1 and n <= 10 then plen = math.floor(n); save(); G.redraw() end end, tostring(plen), true) end } } } }
    G.set("Tap a day to log a period start"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_cycle", is_doc_only = false }
