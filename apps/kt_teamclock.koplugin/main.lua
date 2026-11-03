-- Team Clock: Local time for everyone on your team or family abroad, with day/night colours and working-hours overlap
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.teamclock = function(on_close)
    local K = require("ktkit")
    local st = K.settings("teamclock")
    local people = st:readSetting("people") or { { "You", -5 }, { "Ana (Lisbon)", 0 }, { "Ravi (Bangalore)", 5.5 }, { "Mei (Sydney)", 11 } }
    local G
    local function save() st:saveSetting("people", people); st:flush() end
    local function localHour(off) local utc = os.time(os.date("!*t")); local t = utc + off * 3600; return tonumber(os.date("%H", t)) + tonumber(os.date("%M", t)) / 60, t end
    local function paint(bb, x, y, w, h)
        local rh = math.floor(math.min(150, (h - 260) / math.max(1, #people)))
        for i, p in ipairs(people) do
            local ry = y + 10 + (i - 1) * rh
            local hr, t = localHour(p[2])
            local day = hr >= 7 and hr < 21
            local work = hr >= 9 and hr < 17
            local bg = work and K.C.lgreen or (day and K.C.lyellow or K.rgb(0x30, 0x30, 0x60))
            K.rrect(bb, x + 14, ry + 6, w - 28, rh - 12, bg, 16)
            local fg = day and K.BLACK or K.WHITE
            K.drawTextL(bb, p[1], 28, x + 34, ry + 16, fg, true)
            K.drawTextL(bb, string.format("UTC%s%s · %s", p[2] >= 0 and "+" or "", K.fmt(p[2], 1), work and "working hours" or (day and "awake" or "night")), 20, x + 34, ry + rh - 44, fg)
            local ts = os.date("%H:%M", t)
            K.drawTextL(bb, ts, 54, x + w - 40 - K.textWidth(ts, 54, true), ry + rh / 2 - 34, fg, true)
            K.drawTextL(bb, os.date("%a", t), 20, x + w - 40 - K.textWidth(ts, 54, true) - 60, ry + rh / 2 - 12, fg)
        end
        -- 24-hour overlap strip in the first person's time
        local ty = y + 30 + #people * rh
        K.drawTextL(bb, "Working hours (9–17) across the day, in " .. people[1][1] .. "'s time", 20, x + 20, ty, K.DARK, true)
        local sw = (w - 80) / 24
        for i, p in ipairs(people) do
            local yy = ty + 30 + (i - 1) * 30
            for hh = 0, 23 do
                local theirs = (hh - people[1][2] + p[2]) % 24
                local col = (theirs >= 9 and theirs < 17) and K.SEQ[(i - 1) % #K.SEQ + 1] or K.rgb(0xEC, 0xEC, 0xF0)
                K.fill(bb, x + 60 + hh * sw, yy, sw - 1, 24, col)
            end
        end
        for hh = 0, 24, 6 do K.drawText(bb, tostring(hh), 16, x + 60 + hh * sw - 20, ty + 34 + #people * 30, 40, 22, K.DARK) end
    end
    G = K.game{ title = "Team Clock", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "＋ Person", callback = function() K.form("Add person", { { "Name / city", "" }, { "UTC offset (e.g. -5, 1, 5.5)", 0, num = true } }, function(v) if v[1] ~= "" then people[#people + 1] = { v[1], tonumber(v[2]) or 0 }; save(); G.redraw() end end) end },
          { text = "Remove…", callback = function() local o = {} for i, p in ipairs(people) do o[i] = p[1] end K.choose("Remove", o, function(i) if #people > 1 then table.remove(people, i); save(); G.redraw() end end) end },
          { text = "Refresh", callback = function() G.redraw() end } } } }
    G.set("Green = working hours · yellow = awake · dark = night (set offsets for daylight saving)"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_teamclock", is_doc_only = false }
