-- Prayer Times: Daily Islamic prayer times for your location with the next prayer highlighted (Aladhan)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.prayertimes = function(on_close)
    local K = require("ktkit")
    local st = K.settings("prayertimes")
    local method = st:readSetting("method", 2)
    local METHODS = { { 2, "ISNA (North America)" }, { 3, "Muslim World League" }, { 4, "Umm al-Qura, Makkah" }, { 5, "Egyptian Authority" }, { 1, "Karachi" }, { 7, "Tehran" }, { 12, "France (UOIF)" }, { 13, "Turkey (Diyanet)" }, { 15, "Moonsighting Committee" } }
    local data, loc
    local G
    local NAMES = { "Fajr", "Sunrise", "Dhuhr", "Asr", "Maghrib", "Isha" }
    local COLS = { K.C.navy, K.C.orange, K.C.brown, K.C.teal, K.C.red, K.C.purple }
    local function load(force)
        K.location("prayertimes", function(l)
            loc = l
            K.work("Loading prayer times…", function()
                return K.getJSON(string.format("https://api.aladhan.com/v1/timings/%s?latitude=%.4f&longitude=%.4f&method=%d", os.date("%d-%m-%Y"), l.lat, l.lon, method))
            end, function(d)
                if not d or not d.data then K.info("Could not load prayer times.") return end
                data = d.data
                G.set(l.name .. " · " .. ((data.date and data.date.readable) or ""))
                G.redraw(true)
            end)
        end, force)
    end
    local function mins(s) local h, m = tostring(s or ""):match("(%d+):(%d+)"); return h and (tonumber(h) * 60 + tonumber(m)) end
    local function paint(bb, x, y, w, h)
        if not data then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local t = data.timings
        local now = tonumber(os.date("%H")) * 60 + tonumber(os.date("%M"))
        local nextI
        for i, n in ipairs(NAMES) do if n ~= "Sunrise" and mins(t[n]) and mins(t[n]) > now then nextI = i; break end end
        local tomorrow = not nextI
        if tomorrow then nextI = 1 end
        local hj = data.date and data.date.hijri
        if hj then K.drawText(bb, string.format("%s %s %s AH", hj.day or "", hj.month and hj.month.en or "", hj.year or ""), 30, x, y + 6, w, 44, K.C.green, true) end
        -- day timeline
        local ty = y + 70
        K.fill(bb, x + 30, ty + 30, w - 60, 10, K.LIGHT)
        for i, n in ipairs(NAMES) do
            local m = mins(t[n])
            if m then
                local px = x + 30 + (w - 60) * m / 1440
                K.circle(bb, px, ty + 35, i == nextI and 18 or 12, COLS[i])
            end
        end
        local nx = x + 30 + (w - 60) * now / 1440
        K.fill(bb, nx - 2, ty + 5, 4, 60, K.C.red)
        K.drawText(bb, "now", 18, nx - 30, ty + 66, 60, 24, K.C.red, true)
        local rh = math.floor((h - 200) / 6)
        for i, n in ipairs(NAMES) do
            local ry = ty + 110 + (i - 1) * rh
            local isNext = i == nextI
            K.rbox(bb, x + 20, ry + 6, w - 40, rh - 12, isNext and K.C.lyellow or K.WHITE, COLS[i], isNext and 6 or 3, 16)
            K.rrect(bb, x + 20, ry + 6, 24, rh - 12, COLS[i], 12)
            K.drawTextL(bb, n .. (isNext and (tomorrow and "  — next (tomorrow)" or "  — next") or ""), 34, x + 64, ry + rh / 2 - 22, K.BLACK, true)
            local tt = tostring(t[n] or "")
            K.drawTextL(bb, tt, 40, x + w - 50 - K.textWidth(tt, 40, true), ry + rh / 2 - 26, COLS[i], true)
            if isNext and mins(t[n]) then
                local left = mins(t[n]) - now
                if tomorrow then left = left + 1440 end
                K.drawTextL(bb, string.format("in %d h %02d min", math.floor(left / 60), left % 60), 22, x + 64, ry + rh / 2 + 16, K.DARK)
            end
        end
    end
    G = K.game{ title = "Prayer Times", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Place…", callback = function() load(true) end }, { text = "Refresh", callback = function() load(false) end },
          { text = "Method…", callback = function() local o = {} for i, m in ipairs(METHODS) do o[i] = m[2] .. (m[1] == method and "  ✓" or "") end K.choose("Calculation method", o, function(i) method = METHODS[i][1]; st:saveSetting("method", method); st:flush(); load(false) end) end } } } }
    G.set("Loading…"); G.show()
    load(false)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_prayertimes", is_doc_only = false }
