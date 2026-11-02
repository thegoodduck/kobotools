-- Age Calculator: Exact age in years, months, days, hours; next birthday; age on other planets
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.agecalc = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "agecalc", title = "Age Calculator", on_close = on_close,
        inputs = { { key = "b", label = "Birth date (YYYY-MM-DD)", default = "1990-06-15" } },
        compute = function(v)
            local y, m, d = tostring(v.b):match("(%d+)-(%d+)-(%d+)")
            if not y then return "Use YYYY-MM-DD" end
            y, m, d = tonumber(y), tonumber(m), tonumber(d)
            local now = os.date("*t")
            local years = now.year - y - ((now.month < m or (now.month == m and now.day < d)) and 1 or 0)
            local months = (now.year - y) * 12 + now.month - m - (now.day < d and 1 or 0)
            local days = K.dayNum(K.today()) - K.dayNum(v.b)
            local ny = now.year + ((now.month > m or (now.month == m and now.day > d)) and 1 or 0)
            local nextB = K.dayNum(string.format("%04d-%02d-%02d", ny, m, d)) - K.dayNum(K.today())
            local wd = os.date("%A", os.time{ year = y, month = m, day = d, hour = 12 })
            local planets = { { "Mercury", 0.2408 }, { "Venus", 0.6152 }, { "Mars", 1.8809 }, { "Jupiter", 11.862 }, { "Saturn", 29.457 } }
            local out = { { "Age", years .. " years" }, { "Months", months }, { "Weeks", math.floor(days / 7) }, { "Days", days },
                { "Hours (approx.)", K.fmt(days * 24, 0) }, { "Born on a", wd }, { "Next birthday", nextB == 0 and "Today! Happy birthday!" or ("in " .. nextB .. " days, turning " .. (ny - y)) },
                { "Days to 10,000-day mark", 10000 - days > 0 and (10000 - days) or ("passed " .. (days - 10000) .. " days ago") } }
            for _, p in ipairs(planets) do out[#out + 1] = { "Age on " .. p[1], K.fmt(days / 365.25 / p[2], 2) .. " years" } end
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_agecalc", is_doc_only = false }
