-- Calendar Converter: One date in many calendars: Julian day, Islamic, Hebrew year, Mayan long count, Chinese zodiac, ISO week
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.calconv = function(on_close)
    local K = require("ktkit")
    local ANIMALS = { "Rat", "Ox", "Tiger", "Rabbit", "Dragon", "Snake", "Horse", "Goat", "Monkey", "Rooster", "Dog", "Pig" }
    local ELEMENTS = { "Wood", "Wood", "Fire", "Fire", "Earth", "Earth", "Metal", "Metal", "Water", "Water" }
    local IMONTHS = { "Muharram", "Safar", "Rabi' al-Awwal", "Rabi' al-Thani", "Jumada al-Ula", "Jumada al-Akhirah", "Rajab", "Sha'ban", "Ramadan", "Shawwal", "Dhu al-Qi'dah", "Dhu al-Hijjah" }
    local function jdn(y, m, d)
        local a = math.floor((14 - m) / 12)
        local yy, mm = y + 4800 - a, m + 12 * a - 3
        return d + math.floor((153 * mm + 2) / 5) + 365 * yy + math.floor(yy / 4) - math.floor(yy / 100) + math.floor(yy / 400) - 32045
    end
    local function julianCal(J)
        local c = J + 32082
        local d = math.floor((4 * c + 3) / 1461)
        local e = c - math.floor(1461 * d / 4)
        local m = math.floor((5 * e + 2) / 153)
        return d - 4800 + math.floor((m + 2) / 12), m + 3 - 12 * math.floor((m + 2) / 12), e - math.floor((153 * m + 2) / 5) + 1
    end
    local function islamic(J)
        local l = J - 1948440 + 10632
        local n = math.floor((l - 1) / 10631)
        l = l - 10631 * n + 354
        local j = math.floor((10985 - l) / 5316) * math.floor((50 * l) / 17719) + math.floor(l / 5670) * math.floor((43 * l) / 15238)
        l = l - math.floor((30 - j) / 15) * math.floor((17719 * j) / 50) - math.floor(j / 16) * math.floor((15238 * j) / 43) + 29
        local m = math.floor((24 * l) / 709)
        local d = l - math.floor((709 * m) / 24)
        local y = 30 * n + j - 30
        return y, m, d
    end
    local function mayan(J)
        local days = J - 584283
        local b = math.floor(days / 144000); days = days % 144000
        local k = math.floor(days / 7200); days = days % 7200
        local t = math.floor(days / 360); days = days % 360
        local u = math.floor(days / 20)
        return string.format("%d.%d.%d.%d.%d", b, k, t, u, days % 20)
    end
    K.calcApp{ app = "calconv", title = "Calendar Converter", on_close = on_close, inputs = {
        { key = "date", label = "Date (YYYY-MM-DD, Gregorian)", default = K.today() },
    }, compute = function(v)
        local y, m, d = tostring(v.date):match("^(%-?%d+)-(%d+)-(%d+)$")
        if not y then error("Use the form 2026-11-03") end
        y, m, d = tonumber(y), tonumber(m), tonumber(d)
        local J = jdn(y, m, d)
        local jy, jm, jd = julianCal(J)
        local iy, im, id = islamic(J)
        local t = os.time{ year = y, month = m, day = d, hour = 12 }
        local doy = tonumber(os.date("%j", t))
        local wd = os.date("%A", t)
        local cy = y - 4
        local today = jdn(tonumber(os.date("%Y")), tonumber(os.date("%m")), tonumber(os.date("%d")))
        return {
            { "Weekday", wd },
            { "Day of year", doy .. " of " .. ((y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)) and 366 or 365) },
            { "ISO week", os.date("%G-W%V", t) },
            { "Julian Day Number", tostring(J) },
            { "Julian calendar", string.format("%04d-%02d-%02d", jy, jm, jd) },
            { "Islamic (tabular)", string.format("%d %s %d AH", id, IMONTHS[im] or "?", iy) },
            { "Hebrew year", tostring(y + 3760 + ((m > 9 or (m == 9 and d >= 15)) and 1 or 0)) .. " AM (approx.; new year in Sep/Oct)" },
            { "Mayan long count", mayan(J) },
            { "Chinese zodiac", ELEMENTS[cy % 10 + 1] .. " " .. ANIMALS[cy % 12 + 1] .. " (year changes at Chinese New Year)" },
            { "Unix time (noon)", tostring(t) },
            { "Days from today", tostring(J - today) },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_calconv", is_doc_only = false }
