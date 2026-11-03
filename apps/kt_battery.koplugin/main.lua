-- Battery History: Log and chart your Kobo's battery level each time you check
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.battery = function(on_close)
    local K = require("ktkit")
    local lfs = require("libs/libkoreader-lfs")
    local st = K.settings("battery")
    local log = st:readSetting("log") or {}
    local G
    local function read()
        local base = "/sys/class/power_supply"
        if lfs.attributes(base, "mode") ~= "directory" then return nil end
        for d in lfs.dir(base) do
            local f = io.open(base .. "/" .. d .. "/capacity")
            if f then
                local cap = tonumber(f:read("*l"))
                f:close()
                local s = io.open(base .. "/" .. d .. "/status")
                local status = s and s:read("*l") or "?"
                if s then s:close() end
                if cap then return cap, status, d end
            end
        end
    end
    local function sample()
        local cap, status = read()
        if not cap then return end
        local last = log[#log]
        if not last or os.time() - last.t > 600 or last.p ~= cap then log[#log + 1] = { t = os.time(), p = cap, s = status }; while #log > 300 do table.remove(log, 1) end st:saveSetting("log", log); st:flush() end
    end
    local function paint(bb, x, y, w, h)
        local cap, status, dev = read()
        if not cap then K.drawText(bb, "No battery information on this device", 32, x, y, w, 200, K.GRAY) return end
        local col = cap > 50 and K.C.green or (cap > 20 and K.C.orange or K.C.red)
        K.rbox(bb, x + 40, y + 20, w - 120, 200, K.WHITE, K.BLACK, 6, 20)
        K.fill(bb, x + w - 80, y + 80, 30, 80, K.BLACK)
        K.fill(bb, x + 50, y + 30, math.floor((w - 140) * cap / 100), 180, col)
        K.drawText(bb, cap .. "%", 90, x + 40, y + 20, w - 120, 200, K.BLACK, true)
        K.drawText(bb, status .. "  (" .. dev .. ")", 28, x, y + 230, w, 40, K.DARK)
        local pts = {}
        local since = os.time() - 7 * 86400
        for _, e in ipairs(log) do if e.t > since then pts[#pts + 1] = e.p end end
        K.drawTextL(bb, "Last 7 days (each check)", 24, x, y + 290, K.BLACK, true)
        K.lineChart(bb, x, y + 330, w, h - 340, pts, col, function(v) return K.fmt(v, 0) .. "%" end)
    end
    sample()
    G = K.game{ title = "Battery History", color = K.C.green, paint = paint, on_close = on_close, rows = {
        { { text = "Check now", callback = function() sample(); G.redraw() end }, { text = "Clear log", callback = function() log = {}; st:saveSetting("log", log); st:flush(); G.redraw(true) end } } } }
    G.set("Logged each time you open or check"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_battery", is_doc_only = false }
