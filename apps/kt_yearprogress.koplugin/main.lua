-- Year Progress: How much of the day, week, month, year and decade has passed
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.yearprogress = function(on_close)
    local K = require("ktkit")
    local alive = true
    local G
    local function paint(bb, x, y, w, h)
        local now = os.time()
        local t = os.date("*t", now)
        local function frac(a, b) return (now - a) / (b - a) end
        local function T(y2, m, d, hh) return os.time{ year = y2, month = m, day = d, hour = hh or 0 } end
        local dayStart = T(t.year, t.month, t.day)
        local wd = (t.wday + 5) % 7
        local weekStart = dayStart - wd * 86400
        local nm, ny = t.month + 1, t.year
        if nm > 12 then nm, ny = 1, ny + 1 end
        local decade = math.floor(t.year / 10) * 10
        local bars = {
            { "Today", frac(dayStart, dayStart + 86400), K.C.orange },
            { "This week", frac(weekStart, weekStart + 7 * 86400), K.C.green },
            { os.date("%B"), frac(T(t.year, t.month, 1), T(ny, nm, 1)), K.C.blue },
            { "Year " .. t.year, frac(T(t.year, 1, 1), T(t.year + 1, 1, 1)), K.C.red },
            { decade .. "s", frac(T(decade, 1, 1), T(decade + 10, 1, 1)), K.C.purple },
            { "21st century", frac(T(2001, 1, 1), T(2101, 1, 1)), K.C.teal },
        }
        local rh = math.floor(h / #bars)
        for i, b in ipairs(bars) do
            local yy = y + (i - 1) * rh
            K.drawTextL(bb, b[1], 36, x, yy + 10, K.BLACK, true)
            K.drawText(bb, string.format("%.1f%%", b[2] * 100), 36, x + w - 220, yy + 4, 220, 50, b[3], true)
            K.rbox(bb, x, yy + 64, w, rh - 90, K.GRAY_E, K.BLACK, 2, 14)
            K.rrect(bb, x + 3, yy + 67, math.max(1, math.floor((w - 6) * b[2])), rh - 96, b[3], 12)
        end
    end
    G = K.game{ title = "Year Progress", color = K.C.red, paint = paint, on_close = on_close, on_exit = function() alive = false end, rows = {} }
    local doy = tonumber(os.date("%j"))
    G.set(string.format("Day %d — %d days left this year", doy, (os.date("*t", os.time{ year = tonumber(os.date("%Y")), month = 12, day = 31 }).yday) - doy))
    G.show()
    K.every(300, function() G.redraw() end, function() return alive end)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_yearprogress", is_doc_only = false }
