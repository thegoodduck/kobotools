-- Parking Spot: Remember where you parked — level, spot, notes — and when the meter runs out
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.parking = function(on_close)
    local K = require("ktkit")
    local st = K.settings("parking")
    local p = st:readSetting("p")
    local G
    local function save() st:saveSetting("p", p); st:flush() end
    local function paint(bb, x, y, w, h)
        if not p then K.drawText(bb, "Tap Park here when you leave the car", 30, x, y, w, h, K.GRAY) return end
        K.rrect(bb, x + 40, y + 30, w - 80, 300, K.C.blue, 30)
        K.drawText(bb, "P", 160, x + 40, y + 30, 220, 300, K.WHITE, true)
        K.drawTextL(bb, (p.level ~= "" and ("Level " .. p.level) or "Parked"), 44, x + 260, y + 70, K.WHITE, true)
        K.drawTextL(bb, p.spot ~= "" and ("Spot " .. p.spot) or "", 40, x + 260, y + 140, K.WHITE, true)
        K.drawTextL(bb, "since " .. os.date("%H:%M, %a %d %b", p.t), 26, x + 260, y + 220, K.WHITE)
        local ty = y + 370
        if p.note ~= "" then K.drawWrapped(bb, "Note: " .. p.note, 28, x + 40, ty, w - 80, K.BLACK); ty = ty + 100 end
        local mins = math.floor((os.time() - p.t) / 60)
        K.drawText(bb, string.format("Parked for %d h %02d min", math.floor(mins / 60), mins % 60), 32, x, ty, w, 44, K.DARK, true)
        if p.meter and p.meter > 0 then
            local left = p.meter - mins
            K.rrect(bb, x + 40, ty + 70, w - 80, 120, left < 0 and K.C.red or (left < 15 and K.C.orange or K.C.green), 24)
            K.drawText(bb, left < 0 and ("Meter expired " .. (-left) .. " min ago!") or ("Meter: " .. left .. " min left (until " .. os.date("%H:%M", p.t + p.meter * 60) .. ")"), 30, x + 40, ty + 70, w - 80, 120, K.WHITE, true)
        end
    end
    G = K.game{ title = "Parking Spot", color = K.C.blue, paint = paint, on_close = on_close, rows = {
        { { text = "Park here", callback = function() K.form("Where did you park?", { { "Level / floor", "" }, { "Spot / row", "" }, { "Note (street, colour, landmark)", "" }, { "Meter minutes (0 = none)", 0, num = true } }, function(v)
              p = { level = v[1], spot = v[2], note = v[3], meter = tonumber(v[4]) or 0, t = os.time() }; save(); G.redraw(true)
          end) end },
          { text = "Refresh", callback = function() G.redraw() end },
          { text = "Found it ✓", callback = function() p = nil; save(); G.redraw(true) end } } } }
    G.set("Never wander the car park again"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_parking", is_doc_only = false }
