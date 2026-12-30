-- Plant Care: Watering schedule for your plants with overdue alerts

-- ENGINE START
local MDAYS = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
local function dayNum(s) -- "YYYY-MM-DD" -> days since 1970-01-01, or nil when it isn't a real date
    local y, m, d = tostring(s or ""):match("^%s*(%d%d%d%d)-(%d%d?)-(%d%d?)%f[%D]")
    if not y then return nil end
    y, m, d = tonumber(y), tonumber(m), tonumber(d)
    local leap = (y % 4 == 0 and y % 100 ~= 0) or y % 400 == 0
    if m < 1 or m > 12 or d < 1 or d > ((m == 2 and leap) and 29 or MDAYS[m]) then return nil end
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
    return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
end
-- days until the next watering (0 = today, negative = overdue), or nil when "last watered" can't be
-- read: that used to count as watered today, hiding a plant that may need water
local function due(r, today)
    local last = dayNum(r.last)
    if not last then return nil end
    local every = tonumber(r.every) or 7
    return last + every - today
end
-- unknown dates first (they need a look), then the most overdue
local function before(a, b, today)
    local da, db = due(a, today), due(b, today)
    if da == nil or db == nil then return da == nil and db ~= nil end
    return da < db
end
local function label(d)
    if d == nil then return "date?" end
    if d < 0 then return (-d) .. " d overdue" end
    return d == 0 and "water today" or ("in " .. d .. " d")
end
local function summary(recs, today)
    local water, unknown = 0, 0
    for _, r in ipairs(recs) do
        local d = due(r, today)
        if d == nil then unknown = unknown + 1 elseif d <= 0 then water = water + 1 end
    end
    local parts = {}
    if water > 0 then parts[#parts + 1] = water .. " plant(s) need water today" end
    if unknown > 0 then parts[#parts + 1] = unknown .. " with an unreadable date" end
    return #parts > 0 and table.concat(parts, " · ") or "All plants are happy"
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    local function today() return K.dayNum(K.today()) end
    K.records{ app = "plants", title = "Plant Care", noun = "plant", on_close = on_close,
        fields = { { key = "name", label = "Plant" }, { key = "every", label = "Water every N days", num = true, default = 7 }, { key = "last", label = "Last watered (YYYY-MM-DD)", default = K.today }, { key = "spot", label = "Location / notes", default = "" } },
        text = function(r) local d = due(r, today()); return ((d == nil or d < 0) and "⚠ " or (d == 0 and "● " or "")) .. r.name .. (r.spot ~= "" and (" (" .. r.spot .. ")") or "") end,
        mandatory = function(r) return label(due(r, today())) end,
        sort = function(a, b) return before(a, b, today()) end,
        summary = function(recs) return summary(recs, today()) end,
        actions = { { text = "Watered today", fn = function(r) r.last = K.today() end } },
    }
end
