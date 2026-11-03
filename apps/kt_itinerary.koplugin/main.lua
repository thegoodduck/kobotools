-- Trip Itinerary: Plan trips day by day: places, times, bookings and notes
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.itinerary = function(on_close)
    local K = require("ktkit")
    local st = K.settings("itinerary")
    local trips = st:readSetting("trips") or {}
    local m
    local top
    local function save() st:saveSetting("trips", trips); st:flush() end
    local function openTrip(t)
        table.sort(t.items, function(a, b) return (a.date .. (a.time or "")) < (b.date .. (b.time or "")) end)
        local items = {}
        local last
        for i, it in ipairs(t.items) do
            items[#items + 1] = { text = (it.date ~= last and (os.date("%a %d %b", K.dayNum(it.date) * 86400 + 43200) .. "  ") or "      ") .. (it.time ~= "" and (it.time .. "  ") or "") .. it.what,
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
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_itinerary", is_doc_only = false }
