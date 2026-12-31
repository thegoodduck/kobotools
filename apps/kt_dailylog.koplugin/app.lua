-- Daily Log: One line a day: a quick diary with streaks and on-this-day memories

-- ENGINE START
local function isLeap(y) return (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0 end
-- "on this day" entries for today ("YYYY-MM-DD"): the same month and day in other years, newest year
-- first. In a year with no Feb 29, Feb 28 also shows the Feb 29 entries (they used to never show).
local function memories(log, today)
    local md, y = today:sub(6), tonumber(today:sub(1, 4))
    local leapday = md == "02-28" and y and not isLeap(y)
    local out = {}
    for k in pairs(log) do
        if type(k) == "string" and k ~= today then
            local kmd = k:sub(6)
            if kmd == md or (leapday and kmd == "02-29") then out[#out + 1] = k end
        end
    end
    table.sort(out, function(a, b) return a > b end) -- newest year first (was in random order)
    return out
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    local st = K.settings("dailylog")
    local log = st:readSetting("log") or {}
    local m
    local build
    local function save() st:saveSetting("log", log); st:flush() end
    build = function()
        local today = K.today()
        local items = { { text = (log[today] and "✎ Today: " .. log[today] or "＋ Write today's line"), callback = function()
            K.input("Today in one line", "", function(t) log[today] = t ~= "" and t or nil; save(); build() end, log[today] or "") end } }
        local streak, d = 0, K.dayNum(today)
        if not log[today] then d = d - 1 end
        while log[K.ymd(d)] do streak = streak + 1; d = d - 1 end
        items[#items + 1] = { text = "Streak: " .. streak .. (streak == 1 and " day" or " days") }
        for _, k in ipairs(memories(log, today)) do
            local leap = k:sub(6) == "02-29" and today:sub(6) ~= "02-29"
            items[#items + 1] = { text = "On this day " .. k:sub(1, 4) .. (leap and " (29 Feb)" or "") .. ": " .. log[k] }
        end
        local keys = {} for k in pairs(log) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return a > b end)
        for _, k in ipairs(keys) do
            if k ~= today then items[#items + 1] = { text = k .. "  " .. log[k], callback = function()
                K.input(k, "", function(t) log[k] = t ~= "" and t or nil; save(); build() end, log[k]) end } end
        end
        if m then K.refill(m, "Daily Log", items) else m = K.menu{ title = "Daily Log", items = items, on_close = on_close, multiline = true, max_lines = 2 } end
    end
    build()
end
