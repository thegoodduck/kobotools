-- Car Log: Fuel fill-ups with consumption, cost per km and service notes

-- ENGINE START
-- full-tank method over fill-ups sorted newest odometer first: the fuel of every fill-up but the
-- oldest was burnt over (newest - oldest) km. Fill-ups left at odometer 0 (the form's default) are
-- skipped: one used to count as the oldest and stretch the distance to the whole odometer reading.
-- Returns L/100 km, cost per km, km (nil when fewer than two usable fill-ups).
local function consumption(recs)
    local use = {}
    for _, r in ipairs(recs) do if (tonumber(r.odo) or 0) > 0 then use[#use + 1] = r end end
    if #use < 2 then return nil end
    local dist = use[1].odo - use[#use].odo
    if dist <= 0 then return nil end
    local l, c = 0, 0
    for i = 1, #use - 1 do l = l + (tonumber(use[i].litres) or 0); c = c + (tonumber(use[i].cost) or 0) end
    return l / dist * 100, c / dist, dist
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    K.records{ app = "carlog", title = "Car Log", noun = "fill-up", on_close = on_close,
        fields = { { key = "date", label = "Date", default = K.today }, { key = "odo", label = "Odometer km", num = true, default = 0 }, { key = "litres", label = "Litres (full tank)", num = true, default = 40 },
            { key = "cost", label = "Total cost", num = true, default = 70 }, { key = "note", label = "Note (service etc.)", default = "" } },
        text = function(r) return r.date .. "  " .. K.fmt(r.odo, 0) .. " km" .. (r.note ~= "" and (" — " .. r.note) or "") end,
        mandatory = function(r) return K.fmt(r.litres, 1) .. " L · " .. K.fmt(r.cost, 2) end,
        sort = function(a, b) return (a.odo or 0) > (b.odo or 0) end,
        summary = function(recs)
            local lp, cpk, dist = consumption(recs)
            if not lp then return "Add two full-tank fill-ups (with odometer) to see consumption" end
            return string.format("%.1f L/100km   %.3f per km   %.0f km logged", lp, cpk, dist)
        end,
    }
end
