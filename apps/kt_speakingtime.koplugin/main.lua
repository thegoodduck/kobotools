-- Speaking Time: Track who's talking in a meeting: tap a person when they start; colour bars show the share of airtime
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.speakingtime = function(on_close)
    local K = require("ktkit")
    local UIManager = require("ui/uimanager")
    local st = K.settings("speakingtime")
    local people = st:readSetting("people") or { "Ana", "Ben", "Chen", "Dee" }
    local secs, cur, running, G = {}, nil, false, nil
    for i = 1, #people do secs[i] = 0 end
    local function fmt(t) return string.format("%d:%02d", math.floor(t / 60), t % 60) end
    local function paint(bb, x, y, w, h)
        local total = 0
        for i = 1, #people do total = total + (secs[i] or 0) end
        K.drawText(bb, "Total " .. fmt(total), 34, x, y + 6, w, 44, K.C.navy, true)
        local rh = math.floor(math.min(160, (h - 80) / #people))
        for i, p in ipairs(people) do
            local ry = y + 60 + (i - 1) * rh
            local c = K.SEQ[(i - 1) % #K.SEQ + 1]
            local share = total > 0 and (secs[i] / total) or 0
            K.rbox(bb, x + 14, ry + 6, w - 28, rh - 12, cur == i and K.C.lyellow or K.WHITE, c, cur == i and 6 or 3, 16)
            K.rrect(bb, x + 30, ry + rh - 44, math.max(10, math.floor((w - 60) * share)), 24, c, 10)
            K.drawTextL(bb, p .. (cur == i and "  ● speaking" or ""), 30, x + 30, ry + 16, K.BLACK, true)
            local t = fmt(secs[i]) .. "  " .. K.fmt(share * 100, 0) .. "%"
            K.drawTextL(bb, t, 28, x + w - 40 - K.textWidth(t, 28, true), ry + 18, c, true)
        end
    end
    local function tick()
        if not running then return end
        if cur then secs[cur] = secs[cur] + 5 end
        G.redraw()
        UIManager:scheduleIn(5, tick)
    end
    local function tap(tx, ty)
        local rh = math.floor(math.min(160, (G.bh - 80) / #people))
        local i = math.floor((ty - 60) / rh) + 1
        if not people[i] then return end
        cur = (cur == i) and nil or i
        if not running then running = true; UIManager:scheduleIn(5, tick) end
        G.redraw()
    end
    G = K.game{ title = "Speaking Time", color = K.C.navy, paint = paint, tap = tap, on_close = on_close, on_exit = function() running = false end, rows = {
        { { text = "Pause", callback = function() cur = nil; G.redraw() end },
          { text = "Reset", callback = function() for i = 1, #people do secs[i] = 0 end cur = nil; G.redraw(true) end },
          { text = "People…", callback = function() K.input("Names, comma separated", "", function(t) local n = {} for p in t:gmatch("[^,]+") do p = p:gsub("^%s+", ""):gsub("%s+$", ""); if p ~= "" then n[#n + 1] = p end end if #n > 0 then people = n; secs = {} for i = 1, #n do secs[i] = 0 end cur = nil; st:saveSetting("people", n); st:flush(); G.redraw(true) end end, table.concat(people, ", ")) end } } } }
    G.set("Tap whoever is speaking (updates every 5 s to spare the screen)"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_speakingtime", is_doc_only = false }
