-- Elevation Profile: Terrain height between any two places drawn as a colour profile, plus the height of any town
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.elevation = function(on_close)
    local K = require("ktkit")
    local st = K.settings("elevation")
    local A, B = st:readSetting("a", "Geneva"), st:readSetting("b", "Milan")
    local prof, pa, pb, dist
    local G
    local function geo(name)
        local d = K.getJSON("https://geocoding-api.open-meteo.com/v1/search?count=1&name=" .. K.urlencode(name))
        local r = d and d.results and d.results[1]
        if not r then error("Place not found: " .. name) end
        return { lat = r.latitude, lon = r.longitude, name = r.name .. (r.country_code and (", " .. r.country_code) or "") }
    end
    local function load()
        K.work("Measuring terrain…", function()
            local a, b = geo(A), geo(B)
            local N = 100
            local lats, lons = {}, {}
            for i = 0, N - 1 do
                local t = i / (N - 1)
                lats[#lats + 1] = string.format("%.4f", a.lat + (b.lat - a.lat) * t)
                lons[#lons + 1] = string.format("%.4f", a.lon + (b.lon - a.lon) * t)
            end
            local d = K.getJSON("https://api.open-meteo.com/v1/elevation?latitude=" .. table.concat(lats, ",") .. "&longitude=" .. table.concat(lons, ","))
            if not d or not d.elevation then error("Elevation service unavailable") end
            local R = 6371
            local p1, p2 = math.rad(a.lat), math.rad(b.lat)
            local h = math.sin((p2 - p1) / 2) ^ 2 + math.cos(p1) * math.cos(p2) * math.sin(math.rad(b.lon - a.lon) / 2) ^ 2
            return d.elevation, a, b, 2 * R * math.asin(math.sqrt(h))
        end, function(e, a, b, km)
            prof, pa, pb, dist = e, a, b, km
            G.set(a.name .. " → " .. b.name .. " · " .. K.fmt(km, 0) .. " km"); G.redraw(true)
        end)
    end
    local function hcol(m)
        if m <= 0 then return K.C.blue end
        if m < 200 then return K.rgb(60, 160, 60) end
        if m < 600 then return K.rgb(140, 190, 70) end
        if m < 1200 then return K.rgb(210, 180, 80) end
        if m < 2000 then return K.rgb(170, 110, 50) end
        if m < 3000 then return K.rgb(130, 90, 70) end
        return K.rgb(120, 110, 135)
    end
    local function paint(bb, x, y, w, h)
        if not prof then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local mx, mn, sum = -1e9, 1e9, 0
        for _, v in ipairs(prof) do mx = math.max(mx, v); mn = math.min(mn, v); sum = sum + v end
        local top = math.max(100, mx * 1.1)
        local cy, ch = y + 70, math.floor(h * 0.6)
        K.fill(bb, x + 60, cy, w - 80, ch, K.rgb(0xE8, 0xF4, 0xFF))
        local n = #prof
        local bw = (w - 80) / n
        for i, v in ipairs(prof) do
            local hh = math.floor(math.max(0, v) / top * ch)
            K.fill(bb, x + 60 + math.floor((i - 1) * bw), cy + ch - hh, math.ceil(bw), hh, hcol(v))
            if v >= 2500 then K.fill(bb, x + 60 + math.floor((i - 1) * bw), cy + ch - hh, math.ceil(bw), math.min(hh, 8), K.WHITE) end
        end
        for k = 0, 4 do
            local v = top * k / 4
            local yy = cy + ch - math.floor(ch * k / 4)
            K.fill(bb, x + 60, yy, w - 80, 1, K.GRAY)
            K.drawTextL(bb, K.fmt(v, 0), 18, x + 4, yy - 12, K.DARK)
        end
        K.drawTextL(bb, pa.name, 24, x + 60, cy + ch + 8, K.BLACK, true)
        K.drawTextL(bb, pb.name, 24, x + w - 20 - K.textWidth(pb.name, 24, true), cy + ch + 8, K.BLACK, true)
        local climb = 0
        for i = 2, n do if prof[i] > prof[i - 1] then climb = climb + prof[i] - prof[i - 1] end end
        K.drawText(bb, string.format("Highest %s m · lowest %s m · average %s m", K.fmt(mx, 0), K.fmt(mn, 0), K.fmt(sum / n, 0)), 26, x, y + 10, w, 40, K.C.brown, true)
        K.drawWrapped(bb, string.format("Straight-line distance %s km. Total climb along the line about %s m. Start %s m, end %s m. Heights are sampled at 100 points on a straight line (Copernicus 90 m terrain data).", K.fmt(dist, 0), K.fmt(climb, 0), K.fmt(prof[1], 0), K.fmt(prof[n], 0)), 24, x + 20, cy + ch + 50, w - 40, K.BLACK)
    end
    G = K.game{ title = "Elevation Profile", color = K.C.brown, paint = paint, on_close = on_close, rows = {
        { { text = "From…", callback = function() K.input("Start place", "town or city", function(t) if t ~= "" then A = t; st:saveSetting("a", A); st:flush(); load() end end, A) end },
          { text = "To…", callback = function() K.input("End place", "town or city", function(t) if t ~= "" then B = t; st:saveSetting("b", B); st:flush(); load() end end, B) end },
          { text = "Swap", callback = function() A, B = B, A; st:saveSetting("a", A); st:saveSetting("b", B); st:flush(); load() end },
          { text = "Examples…", callback = function() local ex = { { "Geneva", "Milan" }, { "Denver", "Salt Lake City" }, { "Kathmandu", "Lhasa" }, { "Vancouver", "Calgary" }, { "Lima", "Cusco" }, { "Innsbruck", "Bolzano" } }
              local o = {} for i, e in ipairs(ex) do o[i] = e[1] .. " → " .. e[2] end
              K.choose("Examples", o, function(i) A, B = ex[i][1], ex[i][2]; st:saveSetting("a", A); st:saveSetting("b", B); st:flush(); load() end) end } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_elevation", is_doc_only = false }
