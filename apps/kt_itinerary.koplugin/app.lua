-- Trip Itinerary: Plan trips day by day: places, times, bookings and notes

-- ENGINE START
-- Sort keys for stops. Plain text order put "10:00" before "9:00" and "2027-1-5" after
-- "2027-01-10"; these keys sort by the clock and the calendar. Stops without a time come
-- first in their day, text that is not a date or a time goes last.
local function dateKey(s)
    local y, m, d = tostring(s or ""):match("^%s*(%d%d%d%d)-(%d%d?)-(%d%d?)")
    if y then return string.format("%04d-%02d-%02d", tonumber(y), tonumber(m), tonumber(d)) end
    return "~" .. tostring(s or "")
end
local function timeKey(t)
    t = tostring(t or ""):lower()
    if t:match("^%s*$") then return "" end
    local h, m, ap = t:match("^%s*(%d%d?)[:%.h]?(%d?%d?)%s*([ap]?)")
    if not h then return "~" .. t end
    h, m = tonumber(h), tonumber(m) or 0
    if ap == "p" and h < 12 then h = h + 12 elseif ap == "a" and h == 12 then h = 0 end
    return string.format("%02d:%02d", h, m)
end
local function stopBefore(a, b)
    local da, db = dateKey(a.date), dateKey(b.date)
    if da ~= db then return da < db end
    return timeKey(a.time) < timeKey(b.time)
end
-- ENGINE END

return function(on_close)
    local K = require("ktkit")
    local st = K.settings("itinerary")
    local trips = st:readSetting("trips") or {}
    local m
    local top
    local function save() st:saveSetting("trips", trips); st:flush() end
    local function openTrip(t)
        table.sort(t.items, stopBefore)
        local items = {}
        local last
        for i, it in ipairs(t.items) do
            local dn = K.dayNum(it.date) -- a date typed as "tomorrow" used to crash the trip view
            items[#items + 1] = { text = (it.date ~= last and ((dn and os.date("%a %d %b", dn * 86400 + 43200) or tostring(it.date)) .. "  ") or "      ") .. (it.time ~= "" and (it.time .. "  ") or "") .. it.what,
                mandatory = it.ref ~= "" and it.ref or nil, callback = function()
                    K.choose(it.what, { "Delete" }, function() table.remove(t.items, i); save(); openTrip(t) end) end }
            last = it.date
        end
        items[#items + 1] = { text = "＋ Add stop / booking", callback = function()
            K.form("Add", { { "Date YYYY-MM-DD", t.items[#t.items] and t.items[#t.items].date or t.start }, { "Time (optional)", "" }, { "What / where", "" }, { "Booking ref / note", "" } }, function(v)
                if v[3] ~= "" then t.items[#t.items + 1] = { date = v[1], time = v[2], what = v[3], ref = v[4] }; save(); openTrip(t) end end) end }
        items[#items + 1] = { text = "⬆ All trips", callback = top }
        local d = K.dayNum(t.start) and (K.dayNum(t.start) - K.dayNum(K.today())) or 0
        K.refill(m, t.name .. (d > 0 and ("  (in " .. d .. " days)") or ""), items)
    end
    top = function()
        local items = {}
        for i, t in ipairs(trips) do
            items[#items + 1] = { text = t.name, mandatory = t.start, callback = function() openTrip(t) end,
                hold_callback = function() K.confirm("Delete trip " .. t.name .. "?", function() table.remove(trips, i); save(); top() end) end }
        end
        items[#items + 1] = { text = "＋ New trip", callback = function() K.form("New trip", { { "Trip name", "" }, { "Start date YYYY-MM-DD", K.today() } }, function(v)
            if v[1] ~= "" then trips[#trips + 1] = { name = v[1], start = v[2], items = {} }; save(); openTrip(trips[#trips]) end end) end }
        if m then K.refill(m, "Trips (hold = delete)", items) else m = K.menu{ title = "Trips (hold = delete)", items = items, on_close = on_close } end
    end
    top()
end
