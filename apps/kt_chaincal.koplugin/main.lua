-- Chain Calendar: Don't break the chain: mark each day you did your habit and grow a colour streak
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chaincal = function(on_close)
    local K = require("ktkit")
    local st = K.settings("chaincal")
    local goal = st:readSetting("goal", "Read 20 pages")
    local days = st:readSetting("days") or {}
    local G
    local function save() st:saveSetting("days", days); st:saveSetting("goal", goal); st:flush() end
    local function streak()
        local s, d = 0, K.dayNum(K.today())
        if not days[K.today()] then d = d - 1 end
        while days[K.ymd(d)] do s = s + 1; d = d - 1 end
        return s
    end
    local weeks = 12
    local function paint(bb, x, y, w, h)
        K.drawText(bb, goal, 40, x, y, w, 60, K.C.green, true)
        local s = streak()
        K.drawText(bb, s .. "-day chain", 32, x, y + 60, w, 50, K.BLACK, true)
        local gy = y + 130
        local cw = math.floor(w / 7)
        local ch = math.floor((h - 150) / weeks)
        local endDay = K.dayNum(K.today())
        local wd = (tonumber(os.date("%w")) + 6) % 7
        local startDay = endDay - wd - (weeks - 1) * 7
        for i, n in ipairs({ "M", "T", "W", "T", "F", "S", "S" }) do K.drawText(bb, n, 22, x + (i - 1) * cw, gy - 26, cw, 24, K.DARK) end
        for k = 0, weeks * 7 - 1 do
            local dn = startDay + k
            local cx, cy = x + (k % 7) * cw, gy + math.floor(k / 7) * ch
            local ymd = K.ymd(dn)
            local on = days[ymd]
            if dn <= endDay then
                K.rbox(bb, cx + 4, cy + 4, cw - 8, ch - 8, on and K.C.green or K.GRAY_E, ymd == K.today() and K.C.red or K.WHITE, ymd == K.today() and 4 or 1, 10)
                -- day number; the 1st of a month (and the first cell) carries the month's name
                local d = tonumber(ymd:sub(9, 10))
                local MON = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
                local label = (d == 1 or k == 0) and (MON[tonumber(ymd:sub(6, 7))] .. " " .. d) or tostring(d)
                K.drawText(bb, label, (d == 1 or k == 0) and 22 or 20, cx, cy, cw, ch, on and K.WHITE or K.DARK, d == 1 or k == 0)
                if on and days[K.ymd(dn + 1)] and (k % 7) < 6 then K.fill(bb, cx + cw - 6, cy + ch / 2 - 4, 12, 8, K.C.green) end
            end
        end
    end
    local function tap(tx, ty)
        local gy = 130
        local cw = math.floor(G.bw / 7)
        local ch = math.floor((G.bh - 150) / weeks)
        if ty < gy then return end
        local k = math.floor((ty - gy) / ch) * 7 + math.floor(tx / cw)
        local endDay = K.dayNum(K.today())
        local wd = (tonumber(os.date("%w")) + 6) % 7
        local dn = endDay - wd - (weeks - 1) * 7 + k
        if dn > endDay then return end
        local ymd = K.ymd(dn)
        days[ymd] = not days[ymd] or nil
        save(); G.redraw()
    end
    G = K.game{ title = "Chain Calendar", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Done today ✓", bg = K.C.lgreen, callback = function() days[K.today()] = true; save(); G.redraw() end },
          { text = "Goal…", callback = function() K.input("Daily goal", "", function(t) if t ~= "" then goal = t; save(); G.redraw(true) end end, goal) end },
          { text = "Reset", callback = function() K.confirm("Clear the whole chain?", function() days = {}; save(); G.redraw(true) end) end } } } }
    G.set("Tap any day to mark or unmark it"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_chaincal", is_doc_only = false }
