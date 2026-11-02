-- Plant Care: Watering schedule for your plants with overdue alerts
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.plants = function(on_close)
    local K = require("ktkit")
    local function due(r) local last = K.dayNum(r.last) or K.dayNum(K.today()); return last + (r.every or 7) - K.dayNum(K.today()) end
    K.records{ app = "plants", title = "Plant Care", noun = "plant", on_close = on_close,
        fields = { { key = "name", label = "Plant" }, { key = "every", label = "Water every N days", num = true, default = 7 }, { key = "last", label = "Last watered (YYYY-MM-DD)", default = K.today }, { key = "spot", label = "Location / notes", default = "" } },
        text = function(r) local d = due(r); return (d < 0 and "⚠ " or (d == 0 and "● " or "")) .. r.name .. (r.spot ~= "" and (" (" .. r.spot .. ")") or "") end,
        mandatory = function(r) local d = due(r); return d < 0 and ((-d) .. " d overdue") or (d == 0 and "water today" or ("in " .. d .. " d")) end,
        sort = function(a, b) return due(a) < due(b) end,
        summary = function(recs) local n = 0 for _, r in ipairs(recs) do if due(r) <= 0 then n = n + 1 end end return n > 0 and (n .. " plant(s) need water today") or "All plants are happy" end,
        actions = { { text = "Watered today", fn = function(r) r.last = K.today() end } },
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_plants", is_doc_only = false }
