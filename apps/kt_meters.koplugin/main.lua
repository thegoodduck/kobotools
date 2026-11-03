-- Meter Readings: Log electricity, gas and water meter readings; see daily use and costs as colour charts
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.meters = function(on_close)
    local K = require("ktkit")
    local st = K.settings("meters")
    local s = st:readSetting("s") or { kind = 1, logs = { {}, {}, {} }, price = { 0.15, 0.40, 2.5 } }
    local KINDS = { { "Electricity", "kWh", K.C.orange }, { "Gas", "m³", K.C.red }, { "Water", "m³", K.C.blue } }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        local k = KINDS[s.kind]
        local log = s.logs[s.kind]
        table.sort(log, function(a, b) return a.d < b.d end)
        K.drawText(bb, k[1] .. " · " .. #log .. " readings", 32, x, y + 6, w, 44, k[3], true)
        if #log < 2 then K.drawText(bb, "Add at least two readings to see your usage", 26, x, y + 100, w, 60, K.GRAY) return end
        local per = {}
        for i = 2, #log do
            local days = math.max(1, K.dayNum(log[i].d) - K.dayNum(log[i - 1].d))
            per[#per + 1] = { log[i].d:sub(6), (log[i].v - log[i - 1].v) / days }
        end
        K.bars(bb, x + 20, y + 60, w - 40, math.floor(h * 0.45), per, { k[3] }, function(v) return K.fmt(v, 1) end)
        local total = log[#log].v - log[1].v
        local days = math.max(1, K.dayNum(log[#log].d) - K.dayNum(log[1].d))
        local avg = total / days
        local ty = y + 90 + math.floor(h * 0.45)
        local lines = {
            string.format("Average %s %s per day over %d days", K.fmt(avg, 2), k[2], days),
            string.format("≈ %s %s per month · cost ≈ %s per month at %s per %s", K.fmt(avg * 30.4, 0), k[2], K.fmt(avg * 30.4 * s.price[s.kind], 2), K.fmt(s.price[s.kind], 2), k[2]),
            string.format("Last reading %s on %s", K.fmt(log[#log].v, 1), log[#log].d),
        }
        for i, l in ipairs(lines) do K.drawWrapped(bb, l, 26, x + 30, ty + (i - 1) * 60, w - 60, i == 2 and K.C.green or K.BLACK) end
    end
    G = K.game{ title = "Meter Readings", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Meter ▶", callback = function() s.kind = s.kind % 3 + 1; save(); G.redraw(true) end },
          { text = "＋ Reading", callback = function() K.form(KINDS[s.kind][1] .. " reading", { { "Meter value", "", num = true }, { "Date", K.today() } }, function(v)
              local val = tonumber(v[1]); if not val then return end
              table.insert(s.logs[s.kind], { v = val, d = K.dayNum(v[2]) and v[2] or K.today() }); save(); G.redraw()
          end) end },
          { text = "Price…", callback = function() K.input("Price per " .. KINDS[s.kind][2], "", function(t) local p = tonumber(t); if p then s.price[s.kind] = p; save(); G.redraw() end end, tostring(s.price[s.kind]), true) end },
          { text = "Undo", callback = function() table.remove(s.logs[s.kind]); save(); G.redraw() end } } } }
    G.set("Read the meter weekly for a good picture"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_meters", is_doc_only = false }
