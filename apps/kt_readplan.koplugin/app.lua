-- Reading Plan: Pages per day to finish a book by a date, with progress log

-- ENGINE START
-- results for total pages, current page, deadline and today as day numbers (due nil = no valid
-- date), speed in pages/hour, ymd(daynum) -> "YYYY-MM-DD". On the deadline day itself it used to say
-- only "today or passed!", with no pages to read; progress could pass 100%.
local function plan(v, due, today, ymd)
    local total, cur, speed = tonumber(v.total) or 0, tonumber(v.cur) or 0, math.max(1, tonumber(v.speed) or 1)
    local left = math.max(0, total - cur)
    local days = (due or today) - today
    local out = { { "Pages left", left }, { "Progress", string.format("%.1f", math.min(100, math.max(0, cur / math.max(1, total) * 100))):gsub("%.0$", "") .. "%" } }
    if left == 0 then out[#out + 1] = { "Finished", "well done!" }
    elseif not due then out[#out + 1] = { "Deadline", "type a date as YYYY-MM-DD" }
    elseif days < 0 then out[#out + 1] = { "Deadline", "passed " .. (-days) .. (days == -1 and " day ago" or " days ago") }
    elseif days == 0 then
        out[#out + 1] = { "Deadline", "today" }
        out[#out + 1] = { "Pages today", left }
        out[#out + 1] = { "Minutes today", math.ceil(left / speed * 60) }
    else
        local ppd = left / days
        out[#out + 1] = { "Days left", days }
        out[#out + 1] = { "Pages per day", math.ceil(ppd) }
        out[#out + 1] = { "Minutes per day", math.ceil(ppd / speed * 60) }
    end
    out[#out + 1] = { "Total reading time left", string.format("%.1f", left / speed):gsub("%.0$", "") .. " h" }
    for _, n in ipairs({ 10, 20, 30, 50 }) do out[#out + 1] = { "At " .. n .. " pages/day finish", ymd(today + math.ceil(left / n)) } end
    return out
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "readplan", title = "Reading Plan", on_close = on_close,
        inputs = { { key = "book", label = "Book", default = "My book" }, { key = "total", label = "Total pages", default = 320, num = true },
            { key = "cur", label = "Current page", default = 1, num = true }, { key = "due", label = "Finish by (YYYY-MM-DD)", default = K.ymd(K.dayNum(K.today()) + 14) },
            { key = "speed", label = "Your speed (pages/hour)", default = 40, num = true } },
        compute = function(v) return plan(v, K.dayNum(v.due), K.dayNum(K.today()), K.ymd) end }
end
