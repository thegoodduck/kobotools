-- Packing Lists: Trip packing checklists from templates: weekend, beach, business, hiking
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.packing = function(on_close)
    local K = require("ktkit")
    local st = K.settings("packing")
    local TEMPL = {
        Basics = { "Phone + charger", "Wallet", "Keys", "ID / passport", "Toothbrush", "Toothpaste", "Medication", "Underwear", "Socks", "Pyjamas", "E-reader" },
        Beach = { "Swimsuit", "Sunscreen", "Sunglasses", "Hat", "Beach towel", "Flip-flops", "Water bottle" },
        Business = { "Laptop + charger", "Suit / smart clothes", "Shoes", "Notebook", "Business cards", "Adapter" },
        Hiking = { "Boots", "Rain jacket", "Map", "First-aid kit", "Snacks", "Headlamp", "Water bottle", "Warm layer" },
        Winter = { "Coat", "Gloves", "Scarf", "Beanie", "Thermal layers", "Lip balm" },
        Baby = { "Nappies", "Wipes", "Bottles", "Formula / snacks", "Change of clothes", "Favourite toy" },
    }
    local lists = st:readSetting("lists") or {}
    local m
    local function save() st:saveSetting("lists", lists); st:flush() end
    local top
    local function openList(i)
        local L = lists[i]
        local items = {}
        local done = 0
        for k, it in ipairs(L.items) do
            if it.done then done = done + 1 end
            items[#items + 1] = { text = (it.done and "☑ " or "☐ ") .. it.t, callback = function() it.done = not it.done; save(); openList(i) end,
                hold_callback = function() table.remove(L.items, k); save(); openList(i) end }
        end
        items[#items + 1] = { text = "＋ Add item", callback = function() K.input("Item", "", function(t) if t ~= "" then L.items[#L.items + 1] = { t = t }; save(); openList(i) end end) end }
        items[#items + 1] = { text = "Untick all", callback = function() for _, it in ipairs(L.items) do it.done = false end save(); openList(i) end }
        items[#items + 1] = { text = "⬆ All lists", callback = top }
        K.refill(m, L.name .. " (" .. done .. "/" .. #L.items .. " packed)", items)
    end
    top = function()
        local items = {}
        for i, L in ipairs(lists) do
            local done = 0 for _, it in ipairs(L.items) do if it.done then done = done + 1 end end
            items[#items + 1] = { text = L.name, mandatory = done .. "/" .. #L.items, callback = function() openList(i) end,
                hold_callback = function() K.confirm("Delete list " .. L.name .. "?", function() table.remove(lists, i); save(); top() end) end }
        end
        items[#items + 1] = { text = "＋ New list from templates", callback = function()
            K.input("Trip name", "e.g. Rome weekend", function(name)
                if name == "" then return end
                local names = {} for k in pairs(TEMPL) do if k ~= "Basics" then names[#names + 1] = k end end
                table.sort(names)
                table.insert(names, 1, "Basics only")
                K.choose("Add template to Basics", names, function(_, t)
                    local L = { name = name, items = {} }
                    for _, x in ipairs(TEMPL.Basics) do L.items[#L.items + 1] = { t = x } end
                    if TEMPL[t] then for _, x in ipairs(TEMPL[t]) do L.items[#L.items + 1] = { t = x } end end
                    lists[#lists + 1] = L; save(); openList(#lists)
                end)
            end) end }
        if m then K.refill(m, "Packing Lists (hold = delete)", items) else m = K.menu{ title = "Packing Lists (hold = delete)", items = items, on_close = on_close, per_page = 12 } end
    end
    top()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_packing", is_doc_only = false }
