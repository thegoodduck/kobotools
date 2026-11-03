-- Cash Counter: Count banknotes and coins by denomination for a quick till or savings total
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.cashcounter = function(on_close)
    local K = require("ktkit")
    local st = K.settings("cashcounter")
    local DEN = st:readSetting("den") or { 100, 50, 20, 10, 5, 2, 1, 0.5, 0.2, 0.1, 0.05, 0.01 }
    local cnt = st:readSetting("cnt") or {}
    local sel = 1
    local G
    local function save() st:saveSetting("cnt", cnt); st:flush() end
    local function total() local s = 0 for i, d in ipairs(DEN) do s = s + d * (cnt[i] or 0) end return s end
    local function paint(bb, x, y, w, h)
        local rh = math.floor((h - 90) / #DEN)
        for i, d in ipairs(DEN) do
            local yy = y + (i - 1) * rh
            local note = d >= 5
            K.rbox(bb, x, yy + 3, w, rh - 6, sel == i and K.C.lyellow or (note and K.C.lgreen or K.C.lbrown), sel == i and K.C.orange or K.GRAY, sel == i and 4 or 1, 10)
            K.drawTextL(bb, K.fmt(d, 2), 30, x + 20, yy + rh / 2 - 18, K.BLACK, true)
            K.drawText(bb, "× " .. (cnt[i] or 0), 30, x + w / 2 - 100, yy, 200, rh, K.BLACK, true)
            local sub = K.fmt(d * (cnt[i] or 0), 2)
            K.drawTextL(bb, sub, 30, x + w - 30 - K.textWidth(sub, 30), yy + rh / 2 - 18, K.C.navy)
        end
        local ts = "Total " .. K.fmt(total(), 2)
        K.drawText(bb, ts, 48, x, y + h - 80, w, 70, K.C.green, true)
    end
    G = K.game{ title = "Cash Counter", color = K.C.green, paint = paint, on_close = on_close,
        tap = function(_, ty) local rh = math.floor((G.bh - 90) / #DEN); local i = math.floor(ty / rh) + 1; if DEN[i] then sel = i; G.redraw() end end,
        rows = { { { text = "−1", callback = function() cnt[sel] = math.max(0, (cnt[sel] or 0) - 1); save(); G.redraw() end }, { text = "+1", bg = K.C.lgreen, callback = function() cnt[sel] = (cnt[sel] or 0) + 1; save(); G.redraw() end },
            { text = "+10", callback = function() cnt[sel] = (cnt[sel] or 0) + 10; save(); G.redraw() end },
            { text = "Set…", callback = function() K.input("How many?", "", function(t) cnt[sel] = math.max(0, math.floor(tonumber(t) or 0)); save(); G.redraw() end, tostring(cnt[sel] or 0), true) end },
            { text = "Clear", callback = function() cnt = {}; save(); G.redraw(true) end } } } }
    G.set("Tap a denomination, then +/−"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_cashcounter", is_doc_only = false }
