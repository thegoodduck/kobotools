-- Daily Log: One line a day: a quick diary with streaks and on-this-day memories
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
        local md, otd = today:sub(6), {}
        for k in pairs(log) do if k:sub(6) == md and k ~= today then otd[#otd + 1] = k end end
        table.sort(otd, function(a, b) return a > b end) -- newest year first (was in random order)
        for _, k in ipairs(otd) do items[#items + 1] = { text = "On this day " .. k:sub(1, 4) .. ": " .. log[k] } end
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
