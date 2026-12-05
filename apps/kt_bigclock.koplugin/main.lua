-- Big Clock: Huge desk clock with date, seconds-free, updates each minute
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bigclock = function(on_close)
    local K = require("ktkit")
    K.keepAwake(true) -- nobody taps while it runs: AutoSuspend must not sleep the Kobo
    local Font = require("ui/font")
    local alive = true
    local st = K.settings("bigclock")
    local h24 = st:readSetting("h24", true)
    local G
    local function paint(bb, x, y, w, h)
        local t = os.date("*t")
        local hh = h24 and t.hour or ((t.hour + 11) % 12 + 1)
        local s = string.format(h24 and "%02d:%02d" or "%d:%02d", hh, t.min)
        K.drawText(bb, s, math.floor(w / 3.2), x, y, w, math.floor(h * 0.55), K.BLACK, true)
        if not h24 then K.drawText(bb, t.hour < 12 and "AM" or "PM", 60, x, y + math.floor(h * 0.48), w, 80, K.C.blue, true) end
        K.drawText(bb, os.date("%A"), 80, x, y + math.floor(h * 0.6), w, 100, K.C.red, true)
        K.drawText(bb, os.date("%d %B %Y"), 60, x, y + math.floor(h * 0.6) + 110, w, 90, K.C.navy, false)
        local doy = tonumber(os.date("%j"))
        K.fill(bb, x + 40, y + h - 70, w - 80, 24, K.GRAY_E)
        K.fill(bb, x + 40, y + h - 70, math.floor((w - 80) * doy / 365), 24, K.C.green)
        K.drawText(bb, "Day " .. doy .. " of the year, week " .. os.date("%V"), 26, x, y + h - 44, w, 40, K.DARK)
    end
    G = K.game{ title = "Big Clock", color = K.C.navy, paint = paint, on_close = on_close, on_exit = function() K.keepAwake(false); alive = false end, rows = {
        { { text = "12 / 24 h", callback = function() h24 = not h24; st:saveSetting("h24", h24); st:flush(); G.redraw(true) end } } } }
    G.set("Updates every minute")
    G.show()
    local function tick()
        if not alive then return end
        G.redraw(os.date("*t").min % 10 == 0)
        require("ui/uimanager"):scheduleIn(60 - os.date("*t").sec + 1, tick)
    end
    require("ui/uimanager"):scheduleIn(60 - os.date("*t").sec + 1, tick)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bigclock", is_doc_only = false }
