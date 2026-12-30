-- Gratitude Journal: Three good things each day, with a random memory from the past

-- ENGINE START
-- streak of consecutive days with an entry, ending today, or yesterday while today's entry
-- is not written yet (it used to read 0 every morning until you wrote today's).
-- have = { ["YYYY-MM-DD"] = true }, today = day number, ymd(n) -> "YYYY-MM-DD"
local function streak(have, today, ymd)
    local s, d = 0, today
    if not have[ymd(d)] then d = d - 1 end
    while have[ymd(d)] do s = s + 1; d = d - 1 end
    return s
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    K.records{ app = "gratitude", title = "Gratitude Journal", noun = "entry", on_close = on_close,
        fields = { { key = "date", label = "Date", default = K.today }, { key = "a", label = "Good thing 1" }, { key = "b", label = "Good thing 2" }, { key = "c", label = "Good thing 3" } },
        text = function(r) return r.date .. ": " .. (r.a or "") end,
        sort = function(a, b) return (a.date or "") > (b.date or "") end,
        summary = function(recs)
            if #recs == 0 then return "Write three good things about today" end
            local have = {} for _, r in ipairs(recs) do have[r.date] = true end
            return #recs .. " entries · streak " .. streak(have, K.dayNum(K.today()), K.ymd) .. " days · tap for a random memory"
        end,
        on_summary = function(recs)
            if #recs == 0 then return end
            local r = recs[math.random(#recs)]
            K.viewer("From " .. r.date, "• " .. (r.a or "") .. "\n• " .. (r.b or "") .. "\n• " .. (r.c or ""), { font_size = 32 })
        end,
        actions = { { text = "Read entry", fn = function(r) K.viewer(r.date, "• " .. (r.a or "") .. "\n• " .. (r.b or "") .. "\n• " .. (r.c or ""), { font_size = 32 }) end } },
    }
end
