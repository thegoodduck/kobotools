-- Workout Log: Log exercise sessions, minutes and weekly totals
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.workouts = function(on_close)
    local K = require("ktkit")
    K.records{ app = "workouts", title = "Workout Log", noun = "workout", on_close = on_close,
        fields = { { key = "date", label = "Date", default = K.today }, { key = "kind", label = "Activity", default = "Walk" }, { key = "min", label = "Minutes", num = true, default = 30 },
            { key = "dist", label = "Distance km (optional)", num = true, default = 0 }, { key = "note", label = "Notes", default = "" } },
        text = function(r) return r.date .. "  " .. r.kind .. (r.note ~= "" and (" — " .. r.note) or "") end,
        mandatory = function(r) return r.min .. " min" .. ((r.dist or 0) > 0 and (" · " .. r.dist .. " km") or "") end,
        sort = function(a, b) return (a.date or "") > (b.date or "") end,
        summary = function(recs)
            local week, total = 0, 0
            local today = K.dayNum(K.today())
            for _, r in ipairs(recs) do total = total + (r.min or 0); if today - (K.dayNum(r.date) or 0) < 7 then week = week + (r.min or 0) end end
            return string.format("Last 7 days: %d min   All time: %.1f h  (tap for chart)", week, total / 60)
        end,
        on_summary = function(recs)
            local vals = {}
            local today = K.dayNum(K.today())
            for d = 13, 0, -1 do
                local s = 0 for _, r in ipairs(recs) do if K.dayNum(r.date) == today - d then s = s + (r.min or 0) end end
                vals[#vals + 1] = { K.ymd(today - d):sub(9, 10), s }
            end
            K.picture("Minutes per day", K.C.orange, function(bb, x, y, w, h) K.bars(bb, x, y, w, h, vals, K.C.orange, function(v) return tostring(math.floor(v)) end) end, nil)
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_workouts", is_doc_only = false }
