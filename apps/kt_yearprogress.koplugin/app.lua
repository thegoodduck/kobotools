-- Year Progress: How much of the day, week, month, year and decade has passed
-- ENGINE START
-- Fractions of the current day, week (from Monday), month, year, decade and century that have
-- passed at time `now`. Every period starts and ends at a local midnight (computed with os.time on
-- calendar fields), so a 23- or 25-hour daylight-saving day still runs from 0% to 100%.
local function progress(now)
    local t = os.date("*t", now)
    local function T(y, m, d) return os.time{ year = y, month = m, day = d, hour = 0 } end
    local function frac(a, b) return math.max(0, math.min(1, (now - a) / (b - a))) end
    local wd = (t.wday + 5) % 7 -- days since Monday
    local decade = math.floor(t.year / 10) * 10
    return {
        { "Today", frac(T(t.year, t.month, t.day), T(t.year, t.month, t.day + 1)) },
        { "This week", frac(T(t.year, t.month, t.day - wd), T(t.year, t.month, t.day - wd + 7)) },
        { os.date("%B", now), frac(T(t.year, t.month, 1), T(t.year, t.month + 1, 1)) },
        { "Year " .. t.year, frac(T(t.year, 1, 1), T(t.year + 1, 1, 1)) },
        { decade .. "s", frac(T(decade, 1, 1), T(decade + 10, 1, 1)) },
        { "21st century", frac(T(2001, 1, 1), T(2101, 1, 1)) },
    }
end
-- "Day 364 — 1 day left this year" for time `now`
local function dayLine(now)
    local t = os.date("*t", now)
    local last = os.date("*t", os.time{ year = t.year, month = 12, day = 31, hour = 12 }).yday
    local left = last - t.yday
    return string.format("Day %d — %d day%s left this year", t.yday, left, left == 1 and "" or "s")
end
-- ENGINE END
return function(on_close)
    local K = require("ktkit")
    local alive = true
    local G
    local COLORS = { K.C.orange, K.C.green, K.C.blue, K.C.red, K.C.purple, K.C.teal }
    local function paint(bb, x, y, w, h)
        local bars = progress(os.time())
        local rh = math.floor(h / #bars)
        for i, b in ipairs(bars) do
            local yy = y + (i - 1) * rh
            local col = COLORS[i]
            K.drawTextL(bb, b[1], 36, x, yy + 10, K.BLACK, true)
            K.drawText(bb, string.format("%.1f%%", b[2] * 100), 36, x + w - 220, yy + 4, 220, 50, col, true)
            K.rbox(bb, x, yy + 64, w, rh - 90, K.GRAY_E, K.BLACK, 2, 14)
            K.rrect(bb, x + 3, yy + 67, math.max(1, math.floor((w - 6) * b[2])), rh - 96, col, 12)
        end
    end
    G = K.game{ title = "Year Progress", color = K.C.red, paint = paint, on_close = on_close, on_exit = function() alive = false end, rows = {} }
    G.set(dayLine(os.time()))
    G.show()
    -- the day line follows midnight too
    K.every(300, function() G.set(dayLine(os.time())); G.redraw() end, function() return alive end)
end
