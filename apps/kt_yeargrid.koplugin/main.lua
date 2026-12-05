-- Year in Pixels: One coloured square per day for the whole year: rate each day's mood or a habit and watch the year fill in
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.yeargrid = function(on_close)
    local K = require("ktkit")
    local st = K.settings("yeargrid")
    local s = st:readSetting("s") or { title = "My mood", days = {} }
    local COLS = { K.C.red, K.C.orange, K.C.yellow, K.C.lime, K.C.green }
    local LABELS = { "awful", "meh", "okay", "good", "great" }
    local yr = tonumber(os.date("%Y"))
    local G
    local function save() st:saveSetting("s", s); st:flush() end
    local function geom(w, h) local cw = math.floor((w - 80) / 12); local ch = math.floor((h - 140) / 31); return cw, ch end
    local function paint(bb, x, y, w, h)
        local cw, ch = geom(w, h)
        K.drawText(bb, s.title .. " · " .. yr, 30, x, y + 4, w, 40, K.C.navy, true)
        for m = 1, 12 do K.drawText(bb, ("JFMAMJJASOND"):sub(m, m), 20, x + 60 + (m - 1) * cw, y + 46, cw, 26, K.DARK, true) end
        local today = K.today()
        local counts = {}
        for d = 1, 31 do
            K.drawTextL(bb, tostring(d), 18, x + 20, y + 76 + (d - 1) * ch, K.GRAY)
            for m = 1, 12 do
                local t = os.time{ year = yr, month = m, day = d, hour = 12 }
                if tonumber(os.date("%d", t)) == d then
                    local key = string.format("%04d-%02d-%02d", yr, m, d)
                    local v = s.days[key]
                    if v then counts[v] = (counts[v] or 0) + 1 end
                    local px, py = x + 60 + (m - 1) * cw, y + 76 + (d - 1) * ch
                    K.fill(bb, px + 1, py + 1, cw - 2, ch - 2, v and COLS[v] or K.rgb(0xEE, 0xEE, 0xF2))
                    if key == today then K.border(bb, px, py, cw, ch, 3, K.BLACK) end
                end
            end
        end
        local ly = y + h - 50
        for i = 1, 5 do
            local lx = x + 30 + (i - 1) * (w - 60) / 5
            K.rrect(bb, lx, ly, 30, 30, COLS[i], 6)
            K.drawTextL(bb, LABELS[i] .. " " .. (counts[i] or 0), 22, lx + 36, ly + 2, K.DARK)
        end
    end
    local function rate(key) K.choose(key, LABELS, function(i) s.days[key] = i; save(); G.redraw() end) end
    local function tap(tx, ty)
        local cw, ch = geom(G.bw, G.bh)
        local m, d = math.floor((tx - 60) / cw) + 1, math.floor((ty - 76) / ch) + 1
        if m < 1 or m > 12 or d < 1 or d > 31 then return end
        local t = os.time{ year = yr, month = m, day = d, hour = 12 }
        if tonumber(os.date("%d", t)) ~= d then return end
        rate(string.format("%04d-%02d-%02d", yr, m, d))
    end
    G = K.game{ title = "Year in Pixels", color = K.C.green, paint = paint, tap = tap, on_close = on_close, rows = {
        { { text = "Rate today", callback = function() rate(K.today()) end },
          { text = "◀ Year", callback = function() yr = yr - 1; G.redraw(true) end }, { text = "Year ▶", callback = function() yr = yr + 1; G.redraw(true) end },
          { text = "Title…", callback = function() K.input("What are you tracking?", "mood, energy, sleep…", function(t) if t ~= "" then s.title = t; save(); G.redraw() end end, s.title) end } } } }
    G.set("Tap any day to colour it"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_yeargrid", is_doc_only = false }
