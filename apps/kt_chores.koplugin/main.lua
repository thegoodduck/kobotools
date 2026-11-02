-- Chore Rota: Share household chores fairly: rotating assignments each week
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chores = function(on_close)
    local K = require("ktkit")
    local st = K.settings("chores")
    local people = st:readSetting("people") or { "Alex", "Sam" }
    local chores = st:readSetting("chores") or { "Dishes", "Vacuum", "Bathroom", "Laundry", "Bins", "Groceries" }
    local done = st:readSetting("done") or {}
    local week = tonumber(os.date("%V"))
    local m
    local build
    local function save() st:saveSetting("people", people); st:saveSetting("chores", chores); st:saveSetting("done", done); st:flush() end
    build = function()
        local items = {}
        for i, c in ipairs(chores) do
            local who = people[((i + week - 2) % math.max(1, #people)) + 1] or "?"
            local key = week .. "_" .. i
            items[#items + 1] = { text = (done[key] and "☑ " or "☐ ") .. c, mandatory = who, callback = function() done[key] = not done[key] or nil; save(); build() end }
        end
        items[#items + 1] = { text = "Edit people (" .. table.concat(people, ", ") .. ")", callback = function() K.input("People, one per line", "", function(t)
            people = {} for p in t:gmatch("[^\n,]+") do p = p:gsub("^%s+", ""):gsub("%s+$", ""); if p ~= "" then people[#people + 1] = p end end save(); build() end, table.concat(people, "\n"), false, true) end }
        items[#items + 1] = { text = "Edit chores", callback = function() K.input("Chores, one per line", "", function(t)
            chores = {} for p in t:gmatch("[^\n]+") do p = p:gsub("^%s+", ""):gsub("%s+$", ""); if p ~= "" then chores[#chores + 1] = p end end save(); build() end, table.concat(chores, "\n"), false, true) end }
        items[#items + 1] = { text = "◀ Previous week", callback = function() week = week - 1; build() end }
        items[#items + 1] = { text = "Next week ▶", callback = function() week = week + 1; build() end }
        local title = "Chores — week " .. week .. (week == tonumber(os.date("%V")) and " (this week)" or "")
        if m then K.refill(m, title, items) else m = K.menu{ title = title, items = items, on_close = on_close, per_page = 12 } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_chores", is_doc_only = false }
