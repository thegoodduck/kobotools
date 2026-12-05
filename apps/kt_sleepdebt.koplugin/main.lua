-- Sleep Debt: Log hours slept each night; see your sleep debt against your need over the last two weeks
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sleepdebt = function(on_close)
    local K = require("ktkit")
    local st = K.settings("sleepdebt")
    local s = st:readSetting("s") or { need = 8, log = {} }
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function paint(bb, x, y, w, h)
        local today = K.dayNum(K.today())
        local vals, debt = {}, 0
        for k = 13, 0, -1 do
            local d = K.ymd(today - k)
            local v = s.log[d]
            vals[#vals + 1] = { os.date("%a", (today - k) * 86400 + 43200):sub(1, 2), v or 0 }
            if v then debt = debt + (s.need - v) end
        end
        local logged = 0
    for _, v in ipairs(vals) do if v[2] > 0 then logged = logged + 1 end end
    if logged == 0 then K.drawText(bb, "No nights logged yet", 36, x, y + 10, w, 56, K.GRAY, true) else
    K.drawText(bb, debt > 0 and string.format("Sleep debt: %s h", K.fmt(debt, 1)) or string.format("Well rested: +%s h", K.fmt(-debt, 1)), 40, x, y + 10, w, 56, debt > 5 and K.C.red or (debt > 0 and K.C.orange or K.C.green), true) end
        local cx, cy, cw, chh = x + 30, y + 90, w - 60, math.floor(h * 0.55)
        local bw = cw / 14
        local maxh = 12
        for i, v in ipairs(vals) do
            local hh = math.floor(chh * v[2] / maxh)
            K.fill(bb, cx + (i - 1) * bw + 4, cy + chh - hh, bw - 8, hh, v[2] >= s.need and K.C.blue or (v[2] >= s.need - 1.5 and K.C.lblue or K.C.orange))
            K.drawText(bb, v[1], 20, cx + (i - 1) * bw, cy + chh + 4, bw, 22, K.DARK)
            if v[2] > 0 then K.drawText(bb, K.fmt(v[2], 1), 16, cx + (i - 1) * bw, cy + chh - hh - 24, bw, 22, K.DARK) end
        end
        local ny = cy + chh - chh * s.need / maxh
        K.fill(bb, cx, ny - 1, cw, 3, K.C.green)
        K.drawTextL(bb, "need " .. K.fmt(s.need, 1) .. " h", 18, cx + 4, ny - 26, K.C.green, true)
        K.drawWrapped(bb, "Debt adds up the shortfall over the nights you've logged in the last 14 days. Paying it back takes a few early nights, not one long lie-in.", 22, x + 30, cy + chh + 50, w - 60, K.DARK)
    end
    G = K.game{ title = "Sleep Debt", color = K.C.navy, paint = paint, on_close = on_close, rows = {
        { { text = "Last night…", callback = function() K.input("Hours slept last night", "e.g. 7.5", function(t) local v = tonumber(t); if v then s.log[K.today()] = v; save(); G.redraw() end end, "", true) end },
          { text = "Other night…", callback = function() K.form("Hours slept", { { "Date (YYYY-MM-DD)", K.ymd(K.dayNum(K.today()) - 1) }, { "Hours", "", num = true } }, function(v) if K.dayNum(v[1]) and tonumber(v[2]) then s.log[v[1]] = tonumber(v[2]); save(); G.redraw() end end) end },
          { text = "My need…", callback = function() K.input("Hours of sleep you need", "", function(t) local v = tonumber(t); if v then s.need = v; save(); G.redraw() end end, tostring(s.need), true) end } } } }
    G.set("Log each morning"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sleepdebt", is_doc_only = false }
