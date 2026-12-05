-- Moon Calendar: Moon phases for every day of the month, with full and new moon dates
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.mooncal = function(on_close)
    local K = require("ktkit")
    local month = os.date("*t")
    month = { y = month.year, m = month.month }
    local G
    local function phase(t) -- 0 = new, 0.5 = full
        local jd = t / 86400 + 2440587.5
        local p = ((jd - 2451550.1) / 29.530588853) % 1
        return p
    end
    local function moon(bb, cx, cy, r, p)
        K.circle(bb, cx, cy, r, K.DARK)
        -- lit part: scanlines; terminator x = r*cos(2πp) per row
        local k = math.cos(2 * math.pi * p)
        for dy = -r, r do
            local half = math.sqrt(r * r - dy * dy)
            local t = half * k
            local x1, x2
            if p < 0.5 then x1, x2 = cx + t, cx + half else x1, x2 = cx - half, cx - t end
            if x2 > x1 then K.fill(bb, math.floor(x1), cy + dy, math.ceil(x2 - x1), 1, K.C.lyellow) end
        end
        K.ring(bb, cx, cy, r, K.GRAY, 2)
    end
    local function paint(bb, x, y, w, h)
        local first = os.time{ year = month.y, month = month.m, day = 1, hour = 12 }
        local wd = (tonumber(os.date("%w", first)) + 6) % 7
        local days = tonumber(os.date("%d", os.time{ year = month.y, month = month.m + 1, day = 0, hour = 12 }))
        local cw, ch = math.floor(w / 7), math.floor((h - 60) / 6)
        for i, n in ipairs({ "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su" }) do K.drawText(bb, n, 26, x + (i - 1) * cw, y, cw, 50, K.DARK, true) end
        for d = 1, days do
            local slot = wd + d - 1
            local cx, cy = x + (slot % 7) * cw, y + 50 + math.floor(slot / 7) * ch
            local t = os.time{ year = month.y, month = month.m, day = d, hour = 12 }
            local p = phase(t)
            local today = os.date("%Y-%m-%d", t) == K.today()
            K.rbox(bb, cx + 3, cy + 3, cw - 6, ch - 6, today and K.C.navy or K.rgb(0x20, 0x28, 0x50), false, 0, 10)
            moon(bb, cx + cw / 2, cy + ch / 2 + 6, math.floor(math.min(cw, ch) * 0.3), p)
            K.drawTextL(bb, tostring(d), 22, cx + 10, cy + 6, K.WHITE, true)
        end
    end
    -- status line: month, full and new moon dates (set before painting: the status is drawn first)
    local function label()
        local first = os.time{ year = month.y, month = month.m, day = 1, hour = 12 }
        local days = tonumber(os.date("%d", os.time{ year = month.y, month = month.m + 1, day = 0, hour = 12 }))
        local notes = {}
        for d = 1, days do
            local t = os.time{ year = month.y, month = month.m, day = d, hour = 12 }
            local p, pn = phase(t), phase(t - 86400)
            if pn < 0.5 and p >= 0.5 then notes[#notes + 1] = "○ Full " .. d end
            if pn > p then notes[#notes + 1] = "● New " .. d end
        end
        G.set(os.date("%B %Y", first) .. "   " .. table.concat(notes, "  ·  "))
    end
    local function shift(n) month.m = month.m + n; if month.m > 12 then month.m, month.y = 1, month.y + 1 elseif month.m < 1 then month.m, month.y = 12, month.y - 1 end label(); G.redraw(true) end
    G = K.game{ title = "Moon Calendar", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "◀ Month", callback = function() shift(-1) end }, { text = "This month", callback = function() local t = os.date("*t"); month = { y = t.year, m = t.month }; label(); G.redraw(true) end }, { text = "Month ▶", callback = function() shift(1) end } } } }
    label()
    G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_mooncal", is_doc_only = false }
