-- Shopping List: Shopping list grouped by aisle, tap to tick, reuse past items
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.shopping = function(on_close)
    local K = require("ktkit")
    local st = K.settings("shopping")
    local items = st:readSetting("items") or {}
    local known = st:readSetting("known") or {}
    local AISLES = { "Produce", "Bakery", "Dairy", "Meat & fish", "Pantry", "Frozen", "Drinks", "Household", "Other" }
    local m
    local function save() st:saveSetting("items", items); st:saveSetting("known", known); st:flush() end
    local build
    local function addItem(name, aisle)
        items[#items + 1] = { name = name, aisle = aisle, done = false }
        known[name] = aisle
        save(); build()
    end
    build = function()
        table.sort(items, function(a, b)
            if a.done ~= b.done then return not a.done end
            local ia, ib = 99, 99
            for i, n in ipairs(AISLES) do if n == a.aisle then ia = i end if n == b.aisle then ib = i end end
            if ia ~= ib then return ia < ib end
            return a.name < b.name
        end)
        local list = {
            { text = "＋ Add item", callback = function() K.input("Item", "e.g. milk", function(t)
                if t == "" then return end
                if known[t] then addItem(t, known[t]) else K.choose("Aisle for " .. t, AISLES, function(_, a) addItem(t, a) end) end end) end },
            { text = "↻ Add from past items", callback = function()
                local names = {} for n in pairs(known) do names[#names + 1] = n end
                table.sort(names)
                if #names == 0 then K.info("No past items yet") return end
                K.choose("Past items", names, function(_, n) addItem(n, known[n]) end) end },
            { text = "✓ Clear ticked items", callback = function() local keep = {} for _, it in ipairs(items) do if not it.done then keep[#keep + 1] = it end end items = keep; save(); build() end },
        }
        local last
        for _, it in ipairs(items) do
            local head = it.done and "Done" or it.aisle
            list[#list + 1] = { text = (it.done and "☑ " or "☐ ") .. it.name, mandatory = head ~= last and head or "", callback = function()
                it.done = not it.done; save(); build() end, hold_callback = function()
                K.confirm("Remove " .. it.name .. "?", function() for i, x in ipairs(items) do if x == it then table.remove(items, i) end end save(); build() end) end }
            last = head
        end
        local left = 0 for _, it in ipairs(items) do if not it.done then left = left + 1 end end
        local title = "Shopping (" .. left .. " to get)"
        if m then K.refill(m, title, list) else m = K.menu{ title = title, items = list, on_close = on_close, per_page = 12 } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_shopping", is_doc_only = false }
