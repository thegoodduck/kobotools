-- Speed Distance Time: Solve speed, distance or time from the other two, in km/h, mph, knots
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.speeddist = function(on_close)
    local K = require("ktkit")
    local MODES = { "Find time", "Find speed", "Find distance" }
    K.calcApp{ app = "speeddist", title = "Speed Distance Time", on_close = on_close,
        inputs = { { key = "mode", label = "Solve for", default = MODES[1], choices = MODES }, { key = "d", label = "Distance (km)", default = 120, num = true },
            { key = "s", label = "Speed (km/h)", default = 80, num = true }, { key = "t", label = "Time (hours, e.g. 1.5)", default = 1.5, num = true } },
        compute = function(v)
            local d, s, t = v.d or 0, v.s or 0, v.t or 0
            if v.mode == MODES[1] then t = s > 0 and d / s or 0 elseif v.mode == MODES[2] then s = t > 0 and d / t or 0 else d = s * t end
            local hh = math.floor(t); local mm = math.floor((t - hh) * 60 + 0.5)
            return { { "Distance", K.fmt(d, 2) .. " km = " .. K.fmt(d * 0.621371, 2) .. " mi" }, { "Speed", K.fmt(s, 2) .. " km/h = " .. K.fmt(s * 0.621371, 1) .. " mph = " .. K.fmt(s * 0.539957, 1) .. " kn = " .. K.fmt(s / 3.6, 2) .. " m/s" },
                { "Time", string.format("%dh %02dm", hh, mm) .. "  (" .. K.fmt(t, 3) .. " h)" }, { "Pace", s > 0 and (K.fmt(60 / s, 2) .. " min/km") or "—" } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_speeddist", is_doc_only = false }
