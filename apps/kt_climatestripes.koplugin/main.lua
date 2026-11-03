-- Climate Stripes: Warming stripes for your own town: yearly temperatures since 1940 as colour bands (Open-Meteo)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.climatestripes = function(on_close)
    local K = require("ktkit")
    local years, loc
    local G
    local function stripeColor(a)
        -- anomaly -2.5 .. +2.5 °C -> deep blue .. white .. deep red
        local t = math.max(-1, math.min(1, a / 2.5))
        if t < 0 then
            local k = -t
            return K.rgb(math.floor(255 - k * 225), math.floor(255 - k * 175), math.floor(255 - k * 75))
        end
        return K.rgb(math.floor(255 - t * 75), math.floor(255 - t * 225), math.floor(255 - t * 215))
    end
    local function load(force)
        K.location("climatestripes", function(l)
            loc = l
            local cache = K.dataDir("climatestripes") .. string.format("/%.2f_%.2f.lua", l.lat, l.lon)
            local f = io.open(cache, "r")
            if f and not force then
                local src = f:read("*a"); f:close()
                local ok, t = pcall(function() return loadstring(src)() end)
                if ok and type(t) == "table" then years = t; G.set(l.name .. " · " .. years[1][1] .. "–" .. years[#years][1]); G.redraw(true) return end
            elseif f then f:close() end
            local last = tonumber(os.date("%Y")) - 1
            K.work("Downloading 85 years of weather… (about 10 s)", function()
                return K.getJSON(string.format("https://archive-api.open-meteo.com/v1/archive?latitude=%.3f&longitude=%.3f&start_date=1940-01-01&end_date=%d-12-31&daily=temperature_2m_mean&timezone=GMT", l.lat, l.lon, last))
            end, function(d)
                if not d or not d.daily then K.info("The climate archive is busy. Try Refresh in a minute.") return end
                local sum, cnt = {}, {}
                for i, t in ipairs(d.daily.time or {}) do
                    local v = tonumber(d.daily.temperature_2m_mean[i])
                    if v then local y = tonumber(t:sub(1, 4)); sum[y] = (sum[y] or 0) + v; cnt[y] = (cnt[y] or 0) + 1 end
                end
                years = {}
                for y = 1940, last do if cnt[y] and cnt[y] > 300 then years[#years + 1] = { y, sum[y] / cnt[y] } end end
                local out = io.open(cache, "w")
                if out then
                    local parts = {}
                    for _, e in ipairs(years) do parts[#parts + 1] = string.format("{%d,%.3f}", e[1], e[2]) end
                    out:write("return {" .. table.concat(parts, ",") .. "}"); out:close()
                end
                G.set(l.name .. " · " .. (years[1] and years[1][1] or "") .. "–" .. last); G.redraw(true)
            end)
        end, force)
    end
    local function paint(bb, x, y, w, h)
        if not years or #years == 0 then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local base, n = 0, 0
        for _, e in ipairs(years) do if e[1] >= 1961 and e[1] <= 1990 then base = base + e[2]; n = n + 1 end end
        base = n > 0 and base / n or years[1][2]
        local sh = math.floor(h * 0.48)
        local sw = w / #years
        for i, e in ipairs(years) do K.fill(bb, x + math.floor((i - 1) * sw), y, math.ceil(sw), sh, stripeColor(e[2] - base)) end
        K.drawTextL(bb, tostring(years[1][1]), 24, x + 8, y + sh + 6, K.DARK, true)
        local ls = tostring(years[#years][1])
        K.drawTextL(bb, ls, 24, x + w - 8 - K.textWidth(ls, 24), y + sh + 6, K.DARK, true)
        local pts = {}
        for _, e in ipairs(years) do pts[#pts + 1] = e[2] end
        K.lineChart(bb, x + 10, y + sh + 44, w - 20, math.floor(h * 0.3), pts, K.C.red, function(v) return K.fmt(v, 1) .. "°" end)
        local function decade(a, b) local s, c = 0, 0 for _, e in ipairs(years) do if e[1] >= a and e[1] <= b then s = s + e[2]; c = c + 1 end end return c > 0 and s / c end
        local early, late = decade(1950, 1959), decade(years[#years][1] - 9, years[#years][1])
        local msg = "Each stripe is one year's average temperature compared with 1961–1990 (blue = cooler, red = warmer)."
        if early and late then msg = string.format("The last 10 years averaged %s °C, %s%s °C compared with the 1950s. ", K.fmt(late, 1), late >= early and "+" or "", K.fmt(late - early, 2)) .. msg end
        K.drawWrapped(bb, msg, 24, x + 20, y + sh + 60 + math.floor(h * 0.3), w - 40, K.BLACK)
    end
    G = K.game{ title = "Climate Stripes", color = K.C.red, paint = paint, on_close = on_close, rows = {
        { { text = "Place…", callback = function() years = nil; load(true) end }, { text = "Refresh", callback = function() load(false) end },
          { text = "About", callback = function() K.viewer("Climate Stripes", "Warming stripes were created by climate scientist Ed Hawkins to show temperature change at a glance.\n\nThis app downloads daily mean temperatures for your location from the Open-Meteo historical archive (ERA5 reanalysis, 1940 to last year), averages each year, and colours it relative to the 1961–1990 average.\n\nThe data is cached, so it only downloads once per place.") end } } } }
    G.set("Loading…"); G.show()
    load(false)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_climatestripes", is_doc_only = false }
