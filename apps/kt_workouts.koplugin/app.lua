-- Workout Log: Log exercise sessions, minutes and weekly totals

-- ENGINE START
-- minutes in the last 7 days (today and the 6 before) and all time; today = day number,
-- dayNum("YYYY-MM-DD") -> day number or nil. A workout dated in the future (a typo like 2027
-- for 2026) used to count in "Last 7 days" forever.
local function totals(recs, today, dayNum)
    local week, total = 0, 0
    for _, r in ipairs(recs) do
        local m = tonumber(r.min) or 0
        total = total + m
        local d = dayNum(r.date)
        if d and today - d >= 0 and today - d < 7 then week = week + m end
    end
    return week, total
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    K.records{ app = "workouts", title = "Workout Log", noun = "workout", on_close = on_close,
        fields = { { key = "date", label = "Date", default = K.today }, { key = "kind", label = "Activity", default = "Walk" }, { key = "min", label = "Minutes", num = true, default = 30 },
            { key = "dist", label = "Distance km (optional)", num = true, default = 0 }, { key = "note", label = "Notes", default = "" } },
        text = function(r) return r.date .. "  " .. r.kind .. (r.note ~= "" and (" — " .. r.note) or "") end,
        mandatory = function(r) return r.min .. " min" .. ((r.dist or 0) > 0 and (" · " .. r.dist .. " km") or "") end,
        sort = function(a, b) return (a.date or "") > (b.date or "") end,
        summary = function(recs)
            local week, total = totals(recs, K.dayNum(K.today()), K.dayNum)
            return string.format("Last 7 days: %s min   All time: %.1f h  (tap for chart)", K.fmt(week, 0), total / 60)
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
