-- Weight Log: Track body weight with trend chart and BMI
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.weightlog = function(on_close)
    local K = require("ktkit")
    K.records{ app = "weightlog", title = "Weight Log", noun = "weigh-in", on_close = on_close,
        fields = { { key = "date", label = "Date", default = K.today }, { key = "kg", label = "Weight", num = true, default = 70 } },
        text = function(r) return r.date end,
        mandatory = function(r) return K.fmt(r.kg, 1) end,
        sort = function(a, b) return (a.date or "") > (b.date or "") end,
        summary = function(recs)
            if #recs == 0 then return nil end
            local first, last = recs[#recs], recs[1]
            return string.format("Now %s, change %+.1f since %s  (tap for chart)", K.fmt(last.kg, 1), last.kg - first.kg, first.date)
        end,
        on_summary = function(recs)
            local pts = {}
            for i = #recs, math.max(1, #recs - 29), -1 do pts[#pts + 1] = recs[i].kg end
            K.picture("Weight trend", K.C.teal, function(bb, x, y, w, h) K.lineChart(bb, x, y, w, h, pts, K.C.teal) end, nil)
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_weightlog", is_doc_only = false }
