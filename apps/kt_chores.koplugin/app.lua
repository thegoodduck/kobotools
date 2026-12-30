-- Chore Rota: Share household chores fairly: rotating assignments each week

-- ENGINE START
-- Weeks are counted on from ISO week 1 of 2026 (Monday 2025-12-29) instead of using the ISO
-- week number, which restarts at 1 each January: the rota keeps rotating across New Year
-- (W53 -> W01 used to give the same person the same chore twice when the people count does
-- not divide the year's week count) and last January's ticks no longer show this January.
local function civil(y, m, d) -- days since 1970-01-01
    y = (m <= 2) and y - 1 or y
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
    return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
end
local function yearOf(n) -- calendar year of day number n
    n = n + 719468
    local era = math.floor(n / 146097)
    local doe = n - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    return yoe + era * 400 + (mp >= 10 and 1 or 0)
end
local BASE = civil(2025, 12, 29) -- Monday of ISO week 2026-W01
local function weekIndex(y, m, d) return math.floor((civil(y, m, d) - BASE) / 7) + 1 end
-- ISO year and week of a week index
local function isoWeek(idx)
    local thu = BASE + (idx - 1) * 7 + 3
    local y = yearOf(thu)
    return y, math.floor((thu - civil(y, 1, 1)) / 7) + 1
end
local function weekLabel(idx) local y, w = isoWeek(idx); return string.format("%04d-W%02d", y, w) end
-- who does chore i in week idx (same as the old ISO-week formula all through 2026)
local function assignee(i, idx, n) return ((i + idx - 2) % math.max(1, n)) + 1 end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    local st = K.settings("chores")
    local people = st:readSetting("people") or { "Alex", "Sam" }
    local chores = st:readSetting("chores") or { "Dishes", "Vacuum", "Bathroom", "Laundry", "Bins", "Groceries" }
    local done = st:readSetting("done") or {}
    local function thisWeek() local t = os.date("*t"); return weekIndex(t.year, t.month, t.day) end
    local week = thisWeek()
    if st:readSetting("keys") ~= 2 then -- ticks saved as "53_1" (no year): file each under the latest week with that number
        local old = {}
        for k, v in pairs(done) do old[#old + 1] = { k, v } end
        for _, kv in ipairs(old) do
            local k, v = kv[1], kv[2]
            local w, i = tostring(k):match("^(%d+)_(%d+)$")
            if w then
                for back = 0, 60 do
                    local _, ww = isoWeek(week - back)
                    if ww == tonumber(w) then
                        local nk = weekLabel(week - back) .. "_" .. i
                        if done[nk] == nil then done[nk] = v end
                        break
                    end
                end
                done[k] = nil
            end
        end
        st:saveSetting("keys", 2); st:saveSetting("done", done); st:flush()
    end
    local m
    local build
    local function save() st:saveSetting("people", people); st:saveSetting("chores", chores); st:saveSetting("done", done); st:flush() end
    build = function()
        local items = {}
        for i, c in ipairs(chores) do
            local who = people[assignee(i, week, #people)] or "?"
            local key = weekLabel(week) .. "_" .. i
            items[#items + 1] = { text = (done[key] and "☑ " or "☐ ") .. c, mandatory = who, callback = function() done[key] = not done[key] or nil; save(); build() end }
        end
        items[#items + 1] = { text = "Edit people (" .. table.concat(people, ", ") .. ")", callback = function() K.input("People, one per line", "", function(t)
            people = {} for p in t:gmatch("[^\n,]+") do p = p:gsub("^%s+", ""):gsub("%s+$", ""); if p ~= "" then people[#people + 1] = p end end save(); build() end, table.concat(people, "\n"), false, true) end }
        items[#items + 1] = { text = "Edit chores", callback = function() K.input("Chores, one per line", "", function(t)
            chores = {} for p in t:gmatch("[^\n]+") do p = p:gsub("^%s+", ""):gsub("%s+$", ""); if p ~= "" then chores[#chores + 1] = p end end save(); build() end, table.concat(chores, "\n"), false, true) end }
        items[#items + 1] = { text = "◀ Previous week", callback = function() week = week - 1; build() end }
        items[#items + 1] = { text = "Next week ▶", callback = function() week = week + 1; build() end }
        local y, w = isoWeek(week)
        local title = "Chores — week " .. w .. (week == thisWeek() and " (this week)" or (y ~= tonumber(os.date("%Y")) and (", " .. y) or ""))
        if m then K.refill(m, title, items) else m = K.menu{ title = title, items = items, on_close = on_close, per_page = 12 } end
    end
    build()
end
