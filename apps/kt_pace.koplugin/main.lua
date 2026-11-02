-- Pace Calculator: Running/cycling pace, time and distance; race-time predictions
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.pace = function(on_close)
    local K = require("ktkit")
    local function parseTime(t)
        local h, m, s = tostring(t):match("^(%d+):(%d+):(%d+)$")
        if h then return h * 3600 + m * 60 + s end
        m, s = tostring(t):match("^(%d+):(%d+)$")
        if m then return m * 60 + s end
        return tonumber(t) and tonumber(t) * 60 or nil
    end
    local function fmtT(s) s = math.floor(s + 0.5); return s >= 3600 and string.format("%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) or string.format("%d:%02d", s / 60, s % 60) end
    K.calcApp{ app = "pace", title = "Pace Calculator", on_close = on_close,
        inputs = { { key = "d", label = "Distance (km)", default = 10, num = true }, { key = "t", label = "Time (h:mm:ss or mm:ss)", default = "55:00" } },
        compute = function(v)
            local secs = parseTime(v.t)
            local d = v.d or 0
            if not secs or d <= 0 then return "Enter distance and time" end
            local pace = secs / d
            local out = { { "Pace", fmtT(pace) .. " /km" }, { "Pace (mile)", fmtT(pace * 1.609344) .. " /mi" }, { "Speed", K.fmt(d / secs * 3600, 2) .. " km/h" } }
            for _, r in ipairs({ { "5 km", 5 }, { "10 km", 10 }, { "Half marathon", 21.0975 }, { "Marathon", 42.195 } }) do
                out[#out + 1] = { "Predicted " .. r[1], fmtT(secs * (r[2] / d) ^ 1.06) }
            end
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_pace", is_doc_only = false }
