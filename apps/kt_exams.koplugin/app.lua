-- Exam Countdown: Study planner: exams with countdowns, topics and revision progress

-- ENGINE START
-- countdown text for days until the exam (nil = the date could not be read; such an exam used to
-- show "TODAY" with a warning sign, and sat first in the list as the next exam)
local function countdown(d)
    if not d then return "date?" end
    if d < 0 then return "done" elseif d == 0 then return "TODAY" elseif d == 1 then return "tomorrow" end
    return d .. " days"
end
-- topics a day to finish revising the next exam: d days left, n topics left. On the day itself
-- everything left is for today.
local function perDay(n, d)
    n = math.max(0, n)
    if d <= 0 then return n end
    return math.floor(n / d * 10 + 0.5) / 10
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    local function days(r) local d = K.dayNum(r.date); return d and (d - K.dayNum(K.today())) or nil end
    local function sortDays(r) return days(r) or math.huge end
    K.records{ app = "exams", title = "Exam Countdown", noun = "exam", on_close = on_close,
        fields = { { key = "subject", label = "Subject" }, { key = "date", label = "Date YYYY-MM-DD", default = function() return K.ymd(K.dayNum(K.today()) + 21) end },
            { key = "topics", label = "Number of topics", num = true, default = 10 }, { key = "done", label = "Topics revised", num = true, default = 0 } },
        text = function(r) local d = days(r); return (not d and "" or d < 0 and "✓ " or (d <= 7 and "⚠ " or "")) .. r.subject .. "  " .. string.format("%d/%d revised", r.done or 0, r.topics or 0) end,
        mandatory = function(r) return countdown(days(r)) end,
        sort = function(a, b) return sortDays(a) < sortDays(b) end,
        summary = function(recs)
            local soon
            for _, r in ipairs(recs) do local d = days(r); if d and d >= 0 and (not soon or d < days(soon)) then soon = r end end
            if not soon then return "No upcoming exams" end
            local d = days(soon)
            local per = K.fmt(perDay((soon.topics or 0) - (soon.done or 0), d), 1)
            if d == 0 then return string.format("Today: %s — %s topics left to revise", soon.subject, per) end
            return string.format("Next: %s in %s — %s topics/day to finish", soon.subject, countdown(d), per)
        end,
        actions = { { text = "+1 topic revised", fn = function(r) r.done = math.min(r.topics or 0, (r.done or 0) + 1) end } },
    }
end
