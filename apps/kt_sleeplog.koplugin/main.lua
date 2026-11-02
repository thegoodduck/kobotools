-- Sleep Log: Log bed and wake times, see hours slept and a 2-week chart
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sleeplog = function(on_close)
    local K = require("ktkit")
    local function hours(r)
        local bh, bm = tostring(r.bed or ""):match("(%d+):(%d+)")
        local wh, wm = tostring(r.wake or ""):match("(%d+):(%d+)")
        if not bh or not wh then return 0 end
        local m = (tonumber(wh) * 60 + tonumber(wm)) - (tonumber(bh) * 60 + tonumber(bm))
        if m < 0 then m = m + 1440 end
        return m / 60
    end
    K.records{ app = "sleeplog", title = "Sleep Log", noun = "night", on_close = on_close,
        fields = { { key = "date", label = "Date (morning)", default = K.today }, { key = "bed", label = "Bed time HH:MM", default = "23:00" }, { key = "wake", label = "Wake time HH:MM", default = "07:00" },
            { key = "q", label = "Quality 1-5", num = true, default = 3 } },
        text = function(r) return string.format("%s   %s → %s", r.date, r.bed, r.wake) end,
        mandatory = function(r) return string.format("%.1f h  %s", hours(r), string.rep("★", r.q or 0)) end,
        sort = function(a, b) return (a.date or "") > (b.date or "") end,
        summary = function(recs)
            if #recs == 0 then return nil end
            local s, n = 0, 0
            for i = 1, math.min(7, #recs) do s = s + hours(recs[i]); n = n + 1 end
            return string.format("Average last %d nights: %.1f h  (tap for chart)", n, s / n)
        end,
        on_summary = function(recs)
            local pts = {}
            for i = math.min(14, #recs), 1, -1 do pts[#pts + 1] = hours(recs[i]) end
            K.picture("Sleep — last nights", K.C.navy, function(bb, x, y, w, h) K.lineChart(bb, x, y, w, h, pts, K.C.purple, function(v) return K.fmt(v, 1) .. " h" end) end, nil)
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sleeplog", is_doc_only = false }
