-- UV & Sunshine: Daily UV index, sunshine hours and sun-protection advice (Open-Meteo)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.uvindex = function(on_close)
    local K = require("ktkit")
    local G
    local data
    local function load(force)
        K.location("uvindex", function(l)
            K.work("Loading…", function()
                return K.getJSON(string.format("https://api.open-meteo.com/v1/forecast?latitude=%.3f&longitude=%.3f&daily=uv_index_max,sunshine_duration,sunrise,sunset&timezone=auto&forecast_days=7", l.lat, l.lon))
            end, function(d) data = d; G.set(l.name .. " · 7 days"); G.redraw(true) end)
        end, force)
    end
    local function uvCol(u) return u < 3 and K.C.green or (u < 6 and K.C.yellow or (u < 8 and K.C.orange or (u < 11 and K.C.red or K.C.purple))) end
    local function advice(u) return u < 3 and "Low – no protection needed" or (u < 6 and "Moderate – hat & sunscreen at midday" or (u < 8 and "High – SPF 30+, shade 11–15h" or (u < 11 and "Very high – avoid midday sun" or "Extreme – stay inside at midday"))) end
    local function paint(bb, x, y, w, h)
        if not data or not data.daily then K.drawText(bb, "Loading…", 36, x, y, w, h, K.GRAY) return end
        local d = data.daily
        local today = tonumber(d.uv_index_max[1]) or 0
        K.rbox(bb, x, y, w, 240, uvCol(today), K.BLACK, 3, 24)
        K.drawText(bb, "UV " .. K.fmt(today, 1), 90, x, y, w, 160, K.BLACK, true)
        K.drawText(bb, advice(today), 32, x, y + 160, w, 60, K.BLACK)
        local rh = math.floor((h - 280) / 7)
        for i = 1, math.min(7, #(d.time or {})) do
            local yy = y + 270 + (i - 1) * rh
            local u = tonumber(d.uv_index_max[i]) or 0
            local sun = (tonumber(d.sunshine_duration[i]) or 0) / 3600
            K.drawTextL(bb, os.date("%a %d", K.dayNum(d.time[i]) * 86400 + 43200), 28, x, yy + 10, K.BLACK, true)
            K.fill(bb, x + 160, yy + 10, math.floor((w - 520) * math.min(1, u / 11)), rh - 20, uvCol(u))
            K.drawTextL(bb, string.format("UV %.1f  ☀ %.1f h  %s–%s", u, sun, (d.sunrise[i] or ""):sub(12, 16), (d.sunset[i] or ""):sub(12, 16)), 24, x + w - 350, yy + 12, K.BLACK)
        end
    end
    G = K.game{ title = "UV & Sunshine", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Place…", callback = function() load(true) end }, { text = "Refresh", callback = function() load(false) end } } } }
    G.set("Loading…"); G.show()
    load(false)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_uvindex", is_doc_only = false }
