-- Exam Countdown: Study planner: exams with countdowns, topics and revision progress
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.exams = function(on_close)
    local K = require("ktkit")
    local function days(r) return (K.dayNum(r.date) or K.dayNum(K.today())) - K.dayNum(K.today()) end
    K.records{ app = "exams", title = "Exam Countdown", noun = "exam", on_close = on_close,
        fields = { { key = "subject", label = "Subject" }, { key = "date", label = "Date YYYY-MM-DD", default = function() return K.ymd(K.dayNum(K.today()) + 21) end },
            { key = "topics", label = "Number of topics", num = true, default = 10 }, { key = "done", label = "Topics revised", num = true, default = 0 } },
        text = function(r) local d = days(r); return (d < 0 and "✓ " or (d <= 7 and "⚠ " or "")) .. r.subject .. "  " .. string.format("%d/%d revised", r.done or 0, r.topics or 0) end,
        mandatory = function(r) local d = days(r); return d < 0 and "done" or (d == 0 and "TODAY" or (d .. " days")) end,
        sort = function(a, b) return days(a) < days(b) end,
        summary = function(recs)
            local soon
            for _, r in ipairs(recs) do if days(r) >= 0 and (not soon or days(r) < days(soon)) then soon = r end end
            if not soon then return "No upcoming exams" end
            local left = math.max(0, (soon.topics or 0) - (soon.done or 0))
            return string.format("Next: %s in %d days — %s topics/day to finish", soon.subject, days(soon), days(soon) > 0 and K.fmt(left / days(soon), 1) or tostring(left))
        end,
        actions = { { text = "+1 topic revised", fn = function(r) r.done = math.min(r.topics or 0, (r.done or 0) + 1) end } },
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_exams", is_doc_only = false }
