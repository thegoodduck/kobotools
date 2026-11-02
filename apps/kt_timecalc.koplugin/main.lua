-- Time Calculator: Add and subtract durations, time between two clock times, and decimal hours
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.timecalc = function(on_close)
    local K = require("ktkit")
    local function parse(t)
        local neg = tostring(t):find("^%-") and -1 or 1
        local h, m, s = tostring(t):match("(%d+):(%d+):?(%d*)")
        if h then return neg * (tonumber(h) * 3600 + tonumber(m) * 60 + (tonumber(s) or 0)) end
        local x = tonumber(t)
        return x and x * 3600 or nil
    end
    local function fmt(s) local neg = s < 0; s = math.abs(math.floor(s + 0.5)); return (neg and "−" or "") .. string.format("%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) end
    K.calcApp{ app = "timecalc", title = "Time Calculator", on_close = on_close,
        inputs = { { key = "a", label = "Time A (h:mm[:ss] or decimal h)", default = "1:45" }, { key = "b", label = "Time B", default = "0:50" } },
        compute = function(v)
            local a, b = parse(v.a), parse(v.b)
            if not a or not b then return "Enter times like 1:45 or 2.5" end
            local diff = b - a
            if diff < 0 then diff = diff + 86400 end
            return { { "A + B", fmt(a + b) }, { "A − B", fmt(a - b) }, { "A × 2", fmt(a * 2) }, { "A as decimal hours", K.fmt(a / 3600, 4) },
                { "A in minutes", K.fmt(a / 60, 2) }, { "Clock: from A to B", fmt(diff) .. " (wraps midnight)" }, { "A + B as decimal", K.fmt((a + b) / 3600, 3) .. " h" } }
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_timecalc", is_doc_only = false }
