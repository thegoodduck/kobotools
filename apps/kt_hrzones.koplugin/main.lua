-- Heart Rate Zones: Your five training zones from age and resting heart rate (Karvonen), as a colour chart
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.hrzones = function(on_close)
    local K = require("ktkit")
    local st = K.settings("hrzones")
    local s = st:readSetting("s") or { age = 35, rest = 62 }
    local Z = { { "Zone 1 · recovery", 0.5, 0.6, K.C.lblue }, { "Zone 2 · endurance", 0.6, 0.7, K.C.green }, { "Zone 3 · tempo", 0.7, 0.8, K.C.yellow }, { "Zone 4 · threshold", 0.8, 0.9, K.C.orange }, { "Zone 5 · maximum", 0.9, 1.0, K.C.red } }
    local G
    local function paint(bb, x, y, w, h)
        local mx = 208 - 0.7 * s.age
        local reserve = mx - s.rest
        K.drawText(bb, string.format("Max heart rate ≈ %d bpm · resting %d", math.floor(mx), s.rest), 28, x, y + 10, w, 40, K.C.navy, true)
        local zh = math.floor((h - 160) / 5)
        for i = 5, 1, -1 do
            local z = Z[i]
            local lo, hi = math.floor(s.rest + reserve * z[2]), math.floor(s.rest + reserve * z[3])
            local ry = y + 70 + (5 - i) * zh
            local bw = math.floor((w - 60) * (0.45 + i * 0.11))
            K.rrect(bb, x + 30, ry + 6, bw, zh - 12, z[4], 18)
            K.drawTextL(bb, z[1], 28, x + 50, ry + 14, i >= 4 and K.WHITE or K.BLACK, true)
            K.drawTextL(bb, lo .. "–" .. hi .. " bpm", 32, x + 50, ry + zh - 58, i >= 4 and K.WHITE or K.BLACK, true)
        end
        K.drawWrapped(bb, "Most training time belongs in zone 2; short intervals in zones 4–5. Uses Tanaka max HR (208 − 0.7 × age) and heart-rate reserve.", 20, x + 30, y + h - 80, w - 60, K.DARK)
    end
    G = K.game{ title = "Heart Rate Zones", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "Age & resting HR…", callback = function() K.form("About you", { { "Age", s.age, num = true }, { "Resting heart rate", s.rest, num = true } }, function(v) s.age = tonumber(v[1]) or s.age; s.rest = tonumber(v[2]) or s.rest; st:saveSetting("s", s); st:flush(); G.redraw(true) end) end } } } }
    G.set("Measure resting HR first thing in the morning"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_hrzones", is_doc_only = false }
