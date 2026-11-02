-- Home Inventory: Where things are stored: rooms, boxes, quantities, search
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.inventory = function(on_close)
    local K = require("ktkit")
    K.records{ app = "inventory", title = "Home Inventory", noun = "item", on_close = on_close,
        fields = { { key = "item", label = "Item" }, { key = "place", label = "Room / box / shelf" }, { key = "qty", label = "Quantity", num = true, default = 1 }, { key = "note", label = "Notes", default = "" } },
        text = function(r) return r.item .. "  — " .. (r.place or "") end,
        mandatory = function(r) return "×" .. (r.qty or 1) end,
        sort = function(a, b) return (a.item or ""):lower() < (b.item or ""):lower() end,
        top = { { text = "Search…", fn = function(recs)
            K.input("Search items or places", "", function(q)
                q = q:lower()
                local t = {}
                for _, r in ipairs(recs) do if (r.item or ""):lower():find(q, 1, true) or (r.place or ""):lower():find(q, 1, true) then t[#t + 1] = r.item .. " → " .. r.place .. " (×" .. (r.qty or 1) .. ")" end end
                K.viewer("Search: " .. q, #t > 0 and table.concat(t, "\n") or "Nothing found")
            end)
        end }, { text = "By place", fn = function(recs)
            local by = {}
            for _, r in ipairs(recs) do by[r.place or "?"] = by[r.place or "?"] or {}; table.insert(by[r.place or "?"], r.item .. " ×" .. (r.qty or 1)) end
            local t = {} for p, l in pairs(by) do t[#t + 1] = p .. ":\n  " .. table.concat(l, "\n  ") end
            table.sort(t)
            K.viewer("By place", #t > 0 and table.concat(t, "\n\n") or "Empty")
        end } },
        actions = { { text = "+1", fn = function(r) r.qty = (r.qty or 0) + 1 end }, { text = "−1", fn = function(r) r.qty = math.max(0, (r.qty or 0) - 1) end } },
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_inventory", is_doc_only = false }
