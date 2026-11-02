-- Car Log: Fuel fill-ups with consumption, cost per km and service notes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.carlog = function(on_close)
    local K = require("ktkit")
    K.records{ app = "carlog", title = "Car Log", noun = "fill-up", on_close = on_close,
        fields = { { key = "date", label = "Date", default = K.today }, { key = "odo", label = "Odometer km", num = true, default = 0 }, { key = "litres", label = "Litres (full tank)", num = true, default = 40 },
            { key = "cost", label = "Total cost", num = true, default = 70 }, { key = "note", label = "Note (service etc.)", default = "" } },
        text = function(r) return r.date .. "  " .. K.fmt(r.odo, 0) .. " km" .. (r.note ~= "" and (" — " .. r.note) or "") end,
        mandatory = function(r) return K.fmt(r.litres, 1) .. " L · " .. K.fmt(r.cost, 2) end,
        sort = function(a, b) return (a.odo or 0) > (b.odo or 0) end,
        summary = function(recs)
            if #recs < 2 then return "Add two full-tank fill-ups to see consumption" end
            local dist = recs[1].odo - recs[#recs].odo
            local l, c = 0, 0
            for i = 1, #recs - 1 do l = l + recs[i].litres; c = c + recs[i].cost end
            if dist <= 0 then return nil end
            return string.format("%.1f L/100km   %.3f per km   %.0f km logged", l / dist * 100, c / dist, dist)
        end,
    }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_carlog", is_doc_only = false }
