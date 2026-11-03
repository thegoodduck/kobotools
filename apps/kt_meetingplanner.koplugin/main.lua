-- Meeting Planner: Compare working hours across cities to find a good meeting time (enter UTC offsets)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.meetingplanner = function(on_close)
    local K = require("ktkit")
    local st = K.settings("meetingplanner")
    local cities = st:readSetting("cities") or { { "Toronto", -5 }, { "London", 0 }, { "Berlin", 1 }, { "Tokyo", 9 } }
    local G
    local sel
    local function save() st:saveSetting("cities", cities); st:flush() end
    local function localOffset() local t = os.time(); return os.difftime(t, os.time(os.date("!*t", t))) / 3600 end
    local function paint(bb, x, y, w, h)
        local lw = 210
        local hw = (w - lw) / 24
        local rh = math.min(110, math.floor((h - 120) / math.max(1, #cities)))
        local myoff = localOffset()
        for hh = 0, 23, 3 do K.drawText(bb, string.format("%02d", hh), 20, x + lw + hh * hw - 10, y, 40, 30, K.DARK) end
        K.drawTextL(bb, "your time →", 18, x, y + 4, K.DARK)
        for i, c in ipairs(cities) do
            local yy = y + 40 + (i - 1) * rh
            K.drawTextL(bb, c[1], 26, x, yy + 10, K.BLACK, true)
            K.drawTextL(bb, string.format("UTC%+g", c[2]), 20, x, yy + 44, K.DARK)
            for hh = 0, 23 do
                local theirs = (hh - myoff + c[2]) % 24
                local col = (theirs >= 9 and theirs < 17) and K.C.green or ((theirs >= 7 and theirs < 22) and K.C.lyellow or K.C.navy)
                K.fill(bb, x + lw + hh * hw + 1, yy + 6, hw - 2, rh - 14, col)
                if hw > 24 then K.drawText(bb, tostring(math.floor(theirs)), 16, x + lw + hh * hw, yy + 6, hw, rh - 14, col == K.C.navy and K.WHITE or K.BLACK) end
            end
        end
        if sel then K.fill(bb, x + lw + sel * hw, y + 34, 4, #cities * rh + 10, K.C.red) end
        local ly = y + 60 + #cities * rh
        K.fill(bb, x, ly, 30, 24, K.C.green); K.drawTextL(bb, "9–17 work", 22, x + 40, ly, K.BLACK)
        K.fill(bb, x + 230, ly, 30, 24, K.C.lyellow); K.drawTextL(bb, "7–22 awake", 22, x + 270, ly, K.BLACK)
        K.fill(bb, x + 470, ly, 30, 24, K.C.navy); K.drawTextL(bb, "night", 22, x + 510, ly, K.BLACK)
    end
    G = K.game{ title = "Meeting Planner", color = K.C.blue, paint = paint, on_close = on_close,
        tap = function(tx)
            local lw = 210
            local hw = (G.bw - lw) / 24
            local hh = math.floor((tx - lw) / hw)
            if hh < 0 or hh > 23 then return end
            sel = hh
            local myoff = localOffset()
            local t = {}
            for _, c in ipairs(cities) do t[#t + 1] = string.format("%s %02d:00", c[1], (hh - myoff + c[2]) % 24) end
            G.set(table.concat(t, " · ")); G.redraw()
        end,
        rows = { { { text = "＋ City", callback = function() K.form("Add city", { { "City", "" }, { "UTC offset (hours, e.g. -5 or 5.5)", 0, num = true } }, function(v) if v[1] ~= "" then cities[#cities + 1] = { v[1], tonumber(v[2]) or 0 }; save(); G.redraw(true) end end) end },
            { text = "Remove…", callback = function() local n = {} for i, c in ipairs(cities) do n[i] = c[1] end K.choose("Remove city", n, function(i) table.remove(cities, i); save(); G.redraw(true) end) end },
            { text = "Note", callback = function() K.viewer("Offsets", "Enter each city's current UTC offset (remember daylight saving: e.g. New York is −4 in summer, −5 in winter). Tap a column to see that hour in every city.") end } } } }
    G.set("Tap an hour column to compare"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_meetingplanner", is_doc_only = false }
