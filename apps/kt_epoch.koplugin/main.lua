-- Date Formats: Unix time, ISO week, day of year, Julian day and more for any date
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.epoch = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "epoch", title = "Date Formats", on_close = on_close,
        inputs = { { key = "d", label = "Date/time (YYYY-MM-DD HH:MM) or Unix seconds", default = os.date("%Y-%m-%d %H:%M") } },
        compute = function(v)
            local s = tostring(v.d or "")
            local t
            local y, m, d, hh, mm = s:match("(%d%d%d%d)-(%d+)-(%d+)%s*(%d*):?(%d*)")
            if y then t = os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = tonumber(hh) or 12, min = tonumber(mm) or 0 }
            elseif tonumber(s) then t = tonumber(s) end
            if not t then return "Enter a date or a Unix timestamp" end
            local jd = t / 86400 + 2440587.5
            return { { "Unix time", string.format("%d", t) }, { "Unix ms", string.format("%d000", t) }, { "ISO 8601", os.date("!%Y-%m-%dT%H:%M:%SZ", t) },
                { "Local", os.date("%A %d %B %Y, %H:%M", t) }, { "Day of year", os.date("%j", t) }, { "ISO week", os.date("%G-W%V", t) },
                { "Julian day", K.fmt(jd, 4) }, { "Days from today", K.fmt((t - os.time()) / 86400, 1) }, { "RFC 2822", os.date("!%a, %d %b %Y %H:%M:%S GMT", t) },
                { "Hex timestamp", string.format("0x%X", t) } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_epoch", is_doc_only = false }
