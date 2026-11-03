-- Weekly Review: A guided weekly reflection: wins, lessons, priorities — saved week by week
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.weeklyreview = function(on_close)
    local K = require("ktkit")
    local st = K.settings("weeklyreview")
    local reviews = st:readSetting("reviews") or {}
    local QS = { "What went well this week?", "What didn't go well, and why?", "What did I learn?", "What am I grateful for?", "Top 3 priorities for next week?", "One thing to stop doing?" }
    local function weekKey() return os.date("%G-W%V") end
    local m
    local build
    local function answer(i)
        local wk = weekKey()
        reviews[wk] = reviews[wk] or {}
        K.input(QS[i], "", function(t) reviews[wk][i] = t; st:saveSetting("reviews", reviews); st:flush(); build() end, reviews[wk][i] or "", false, true)
    end
    build = function()
        local wk = weekKey()
        local cur = reviews[wk] or {}
        local items = {}
        for i, q in ipairs(QS) do items[#items + 1] = { text = (cur[i] and "✓ " or "○ ") .. q, callback = function() answer(i) end } end
        local keys = {} for k in pairs(reviews) do if k ~= wk then keys[#keys + 1] = k end end
        table.sort(keys, function(a, b) return a > b end)
        for _, k in ipairs(keys) do
            items[#items + 1] = { text = "Read review " .. k, callback = function()
                local t = {} for i, q in ipairs(QS) do if reviews[k][i] then t[#t + 1] = q .. "\n" .. reviews[k][i] end end
                K.viewer("Week " .. k, table.concat(t, "\n\n"), { font_size = 26 }) end }
        end
        if m then K.refill(m, "Weekly Review · " .. wk, items) else m = K.menu{ title = "Weekly Review · " .. wk, items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_weeklyreview", is_doc_only = false }
