-- Aurora Forecast: Planetary Kp index chart and 3-day geomagnetic forecast (NOAA SWPC)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.aurora = function(on_close)
    local K = require("ktkit")
    local G
    local obs, fc = {}, {}
    local function kpColor(k) return k >= 7 and K.C.red or (k >= 5 and K.C.orange or (k >= 4 and K.C.yellow or K.C.green)) end
    local function load()
        K.work("Loading NOAA data…", function() return K.getJSON("https://services.swpc.noaa.gov/products/noaa-planetary-k-index-forecast.json") end, function(d, err)
            if not d then K.info("Could not load: " .. tostring(err)) return end
            obs, fc = {}, {}
            for _, r in ipairs(d) do
                local kp = tonumber(r.kp)
                if kp then
                    local e = { t = r.time_tag or "", kp = kp }
                    if r.observed == "observed" or r.observed == "estimated" then obs[#obs + 1] = e else fc[#fc + 1] = e end
                end
            end
            local now = obs[#obs]
            local mx = 0 for _, e in ipairs(fc) do mx = math.max(mx, e.kp) end
            G.set(string.format("Now Kp %.1f   Forecast max Kp %.1f   %s", now and now.kp or 0, mx, mx >= 5 and "Storm likely: aurora at mid-latitudes!" or (mx >= 4 and "Active: aurora at high latitudes" or "Quiet")))
            G.redraw(true)
        end)
    end
    G = K.game{ title = "Aurora Forecast", color = K.C.green, on_close = on_close, paint = function(bb, x, y, w, h)
        local all = {}
        for i = math.max(1, #obs - 15), #obs do all[#all + 1] = { obs[i], false } end
        for _, e in ipairs(fc) do all[#all + 1] = { e, true } end
        if #all == 0 then K.drawText(bb, "No data yet", 36, x, y, w, h, K.GRAY) return end
        local ch = h - 200
        local bw = math.floor((w - 34) / #all)
        for k = 0, 9 do
            local yy = y + ch - math.floor(ch * k / 9)
            K.fill(bb, x, yy, w, 1, K.LIGHT)
            K.drawTextL(bb, tostring(k), 20, x + 2, yy - 24, K.DARK)
        end
        for i, a in ipairs(all) do
            local e, f = a[1], a[2]
            local bh = math.floor(ch * e.kp / 9)
            K.fill(bb, x + 30 + (i - 1) * bw, y + ch - bh, bw - 4, bh, kpColor(e.kp))
            if f then K.border(bb, x + 30 + (i - 1) * bw, y + ch - bh, bw - 4, bh, 2, K.BLACK) end
            if e.t:sub(12, 13) == "00" then K.drawText(bb, e.t:sub(9, 10), 20, x + 30 + (i - 1) * bw - 10, y + ch + 4, 40, 30, K.BLACK) end
        end
        K.drawTextL(bb, "Bars: 3-hour Kp. Outlined = forecast. Day of month below.", 24, x, y + ch + 50, K.DARK)
        K.drawTextL(bb, "Kp 4 yellow: active  ·  5 orange: storm  ·  7 red: strong storm", 24, x, y + ch + 90, K.DARK)
        K.drawTextL(bb, "Rule of thumb: Kp 5 → aurora visible near 56° magnetic latitude.", 24, x, y + ch + 130, K.DARK)
    end, rows = { { { text = "Refresh", callback = load } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_aurora", is_doc_only = false }
