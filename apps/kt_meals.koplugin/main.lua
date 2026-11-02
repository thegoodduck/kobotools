-- Meal Planner: Plan breakfast, lunch and dinner for the week and build a shopping list
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.meals = function(on_close)
    local K = require("ktkit")
    local st = K.settings("meals")
    local plan = st:readSetting("plan") or {}
    local DAYS = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" }
    local MEALS = { "Breakfast", "Lunch", "Dinner" }
    local m
    local build
    build = function()
        local items = {}
        for d = 1, 7 do
            for k = 1, 3 do
                local key = d .. "_" .. k
                local e = plan[key]
                items[#items + 1] = { text = (k == 1 and (DAYS[d] .. " · ") or "      ") .. MEALS[k] .. ": " .. (e and e.dish or "—"), callback = function()
                    K.form(DAYS[d] .. " " .. MEALS[k], { { "Dish", e and e.dish or "" }, { "Ingredients (comma separated)", e and e.ing or "" } }, function(v)
                        plan[key] = v[1] ~= "" and { dish = v[1], ing = v[2] } or nil
                        st:saveSetting("plan", plan); st:flush(); build()
                    end)
                end }
            end
        end
        items[#items + 1] = { text = "Ingredient list for the week", callback = function()
            local cnt = {}
            for _, e in pairs(plan) do for ing in (e.ing or ""):gmatch("[^,]+") do ing = ing:gsub("^%s+", ""):gsub("%s+$", ""):lower(); if ing ~= "" then cnt[ing] = (cnt[ing] or 0) + 1 end end end
            local t = {} for k, n in pairs(cnt) do t[#t + 1] = "☐ " .. k .. (n > 1 and (" ×" .. n) or "") end
            table.sort(t)
            K.viewer("Ingredients", #t > 0 and table.concat(t, "\n") or "Add ingredients to your meals first", { font_size = 28 }) end }
        items[#items + 1] = { text = "Clear week", callback = function() K.confirm("Clear all meals?", function() plan = {}; st:saveSetting("plan", plan); st:flush(); build() end) end }
        if m then K.refill(m, "Meal Planner", items) else m = K.menu{ title = "Meal Planner", items = items, on_close = on_close, per_page = 12 } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_meals", is_doc_only = false }
