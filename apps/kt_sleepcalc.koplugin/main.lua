-- Sleep Calculator: Best bed and wake-up times by 90-minute sleep cycles
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sleepcalc = function(on_close)
    local K = require("ktkit")
    K.calcApp{ app = "sleepcalc", title = "Sleep Calculator", on_close = on_close,
        inputs = { { key = "wake", label = "Wake up at (HH:MM)", default = "07:00" }, { key = "fall", label = "Minutes to fall asleep", default = 15, num = true } },
        compute = function(v)
            local hh, mm = tostring(v.wake):match("(%d+):(%d+)")
            if not hh then return "Use HH:MM" end
            local wake = tonumber(hh) * 60 + tonumber(mm)
            local out = {}
            for cycles = 6, 3, -1 do
                local bed = (wake - cycles * 90 - (v.fall or 15)) % 1440
                out[#out + 1] = { string.format("Bed for %d cycles (%.1f h)", cycles, cycles * 1.5), string.format("%02d:%02d", math.floor(bed / 60), bed % 60) }
            end
            local now = os.date("*t")
            local n = now.hour * 60 + now.min + (v.fall or 15)
            for cycles = 4, 6 do
                local w = (n + cycles * 90) % 1440
                out[#out + 1] = { string.format("If you sleep now, wake (%d cycles)", cycles), string.format("%02d:%02d", math.floor(w / 60), w % 60) }
            end
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sleepcalc", is_doc_only = false }
