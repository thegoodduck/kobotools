-- World Weather Map: Current temperatures in 40 world cities on a colour map, from Open-Meteo, warm red to icy blue
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.worldweather = function(on_close)
    local K = require("ktkit")
    local Blitbuffer = require("ffi/blitbuffer")
    local Screen = require("device").screen
    local WHITE = Blitbuffer.COLOR_WHITE
    local LAND, GRID = Blitbuffer.COLOR_LIGHT_GRAY, Blitbuffer.COLOR_GRAY_E

    -- Coarse hand-simplified world outline: flat {lon, lat, lon, lat, ...} polygons.
    local LANDS = {
        -- North America
        { -168,66, -162,70, -156,71.3, -141,69.6, -128,70, -115,68, -95,68, -90,69, -82,69, -86,66, -94,60,
          -93,58, -85,55, -82,52, -79,52, -78,58, -77,62, -72,61, -65,60, -62,57, -56,52, -60,50, -66,50,
          -71,47, -65,48, -64,46, -61,46, -66,44, -70,43, -70,41.7, -74,40.5, -76,38, -76,35, -81,31, -80,27,
          -80.5,25.2, -82,26.5, -83,29.5, -86,30.3, -89,30.2, -90,29, -94,29.5, -97,27.5, -97.5,22, -96,19,
          -94,18.2, -91,18.7, -90.5,21, -87,21.5, -88,16, -84,15.8, -83.3,11, -79.5,9.5, -77.5,8.5, -79.5,7.2,
          -82,8, -85.5,10, -87.5,13, -92,14.5, -96,15.8, -101,17.3, -105.5,20, -105.5,23, -109,26, -112.5,29.5,
          -114.7,31.7, -112.5,28.5, -110,24, -110,23, -112,24.5, -115,28, -117,32.5, -120.5,34.5, -122.5,37.5,
          -124,40.4, -124,46, -124.7,48.4, -123,49, -127,51, -130,54.5, -134,58, -140,59.8, -146,61, -152,59.5,
          -157,57, -162,55, -165,54.5, -160,58.5, -165,61, -162,64, -168,65.5 },
        -- Greenland
        { -73,78, -60,82, -30,83.5, -20,81, -18,77, -22,70, -32,68, -40,65, -43,60, -49,61, -53,66, -56,72, -68,76 },
        -- Baffin, Victoria, Ellesmere, Newfoundland
        { -80,73, -68,70.5, -62,67, -65,63, -72,64, -78,65, -74,68, -88,70, -90,73 },
        { -118,72.5, -105,73, -101,70, -110,68.5, -118,69.5 },
        { -90,76, -75,79, -62,82, -80,83, -92,81, -80,77 },
        { -59,47.6, -56,51.5, -53,49, -52.7,47.5, -55,46.8 },
        -- Cuba, Hispaniola
        { -85,22, -82,23.2, -77,21.8, -74.2,20.2, -77.5,19.9, -80,21.8, -84,21.8 },
        { -74.4,19.8, -72,19.9, -68.5,18.6, -71.5,17.6, -74.4,18.3 },
        -- South America
        { -77.5,8.5, -75,11, -72,12, -68,10.7, -62,10.7, -60,8.5, -57,6, -52,5, -50,1.5, -50,0, -44,-2.5,
          -39,-3.5, -35,-5.5, -35,-9, -39,-13, -39,-17.5, -41,-22, -45,-23.5, -48,-26, -49,-29, -53,-34, -57,-35,
          -57,-38, -62,-39, -65,-41, -64,-43, -67,-46, -66,-48, -69,-51.5, -68.5,-54, -65,-55, -72,-54, -75,-51,
          -74,-46, -73.5,-41, -73.7,-37, -71.5,-32, -71.5,-28, -70.3,-18, -76,-14, -79,-8, -81,-5, -80,-2,
          -80.5,0, -78.5,2, -77.4,4, -77.3,6.5 },
        -- Africa
        { -5.9,35.8, -2,35.1, 3,36.8, 10,37.2, 11,35, 10.2,33.5, 15,32.3, 20,32, 20,30.5, 25,31.7, 32,31.2,
          32.5,29.9, 35,24, 37.3,18.5, 39.5,15.5, 43,12.7, 44,10.5, 51,11.8, 51,10.4, 48,4.5, 41,-1.8, 39,-5,
          40.5,-10.5, 40.5,-15, 35,-20, 35.5,-24, 32.8,-26, 32.5,-28.8, 30,-31.5, 27,-33.5, 22,-34.2, 18.5,-34.2,
          17.8,-31, 15,-27, 14.5,-22.5, 12,-17, 13.5,-12, 12.2,-6, 9,-1, 9.7,3.5, 8.5,4.5, 5,5.8, 2,6.3, -2,4.8,
          -7.5,4.4, -12,7.5, -15,11, -17,14.7, -16.5,19.5, -17,21, -14.5,26, -10,29.5, -9.8,31, -8.5,33.5, -6,35.5 },
        -- Madagascar
        { 49.3,-12, 50.5,-15.5, 47.5,-24.5, 44,-25, 43.5,-21, 44.5,-16, 47,-15 },
        -- Eurasia
        { -5.9,36, -9,37, -8.8,40, -9.5,43, -2,43.5, -1.5,46, -4.5,48.3, -1.5,48.7, 1.5,50.2, 4,51.5, 5,53,
          8.5,54, 8.5,57, 10.5,57.7, 10.3,55, 12,54.2, 14,54, 19,54.4, 21,56, 21.5,57.5, 24,57.2, 24.2,59.4,
          30,59.9, 28,60.5, 23,60, 21.5,61, 21.3,63, 25,65, 22,65.8, 17.5,62.5, 17,60.5, 19,59.8, 16.5,57,
          14.5,56, 12.8,55.5, 11,59, 8,58, 5,59, 5,62, 10,64, 14,67.5, 18,69.7, 25,71, 31,70, 33,69.4, 41,67,
          40,64.5, 44,66.2, 44,68.5, 53,68.5, 60,69, 68,69, 68,72.5, 73,72.5, 80,73.5, 87,75, 100,77, 105,77.7,
          113,74, 127,73, 140,72.8, 150,71.5, 160,70, 170,70, 180,68.8, 180,65, 178,64.5, 172,64, 177,62.5,
          170,60, 164,59.8, 162,57, 163,54.5, 156,51, 155.5,57, 160,61, 155,59.5, 143,59.2, 137,54, 141,53,
          140,48, 135,43.5, 132,43, 130,42.5, 129.5,40.5, 128,38.5, 129.5,35.2, 126.5,34.5, 126.5,37.5, 125,39.5,
          121.5,39, 121,40.5, 118,39, 119,37.2, 122.5,37.2, 120.5,36, 119,34.5, 121.8,31.7, 122,30, 121,28,
          119.5,25.5, 117,23.5, 114,22.3, 110.5,21, 108,21.5, 106.5,19.5, 108.5,15.5, 109.3,12, 107,10.5, 105,8.7,
          105,10.5, 102.5,12, 100.5,13.5, 99.5,10, 100.5,7, 102,6, 103.5,4, 104,1.4, 103,1.5, 101.5,2.8, 100.5,4.5,
          100.2,6.5, 98.3,8, 98.5,12, 97.7,16.5, 94.5,16.2, 94,18.5, 92,21, 91,22.5, 89,22, 87,21.5, 85,19.8, 82,17,
          80.2,15.5, 80.3,13, 79.8,10.3, 77.5,8.1, 76.2,10, 74.8,12.8, 73,17.5, 72.8,21, 70.5,20.8, 68.8,22.5,
          70,24, 67,24.8, 62,25.2, 57.5,25.7, 56.5,27, 54,26.7, 51,28, 48.5,30, 48,29.5, 49.5,27, 50.2,26, 51.5,24.5,
          54,24.2, 56,26, 56.4,24.5, 59.8,22.5, 57.5,19, 55,17, 52,16, 48,14, 45,12.8, 43.2,13, 42.7,16, 40,20,
          38.5,24, 35,28, 34.9,29.5, 35,32, 35.8,34.5, 36,36, 32,36.2, 28,36.7, 26.5,38.5, 26.3,40, 24,40.7,
          22.7,40.3, 23,38, 22,36.5, 21,38.3, 19.5,40.5, 19.5,42, 16,43.5, 14,45, 13.5,45.7, 12.3,45.3, 13.5,43.5,
          14,42.2, 16,41.8, 18.5,40.2, 17,39, 16.5,38.5, 15.7,38, 16,39.5, 15.7,40, 14,41, 12.5,41.5, 10.5,43,
          8.5,44.3, 7,43.7, 6,43.1, 3.2,43.3, 3,42, 0.7,40.7, -0.3,39, 0.2,38.7, -1,37.5, -2.2,36.7, -5.4,36.1 },
        -- Great Britain, Ireland, Iceland, Svalbard, Novaya Zemlya, Sicily/Sardinia
        { -5.7,50, -3,50.6, 1.4,51.2, 1.7,52.7, 0,53.5, -1.5,55.5, -2,56.5, -3,57.6, -4,57.7, -3,58.6, -5,58.6,
          -6,57.5, -5.5,56, -5,55, -3,54.8, -3,53.5, -4.5,53.3, -4.2,52.3, -5.2,51.7, -3,51.4, -4.5,51 },
        { -10,51.7, -6,52.2, -6,54, -5.5,54.5, -7.5,55.2, -10,54, -9.5,53 },
        { -24,65.5, -22,66.4, -16,66.5, -14,65, -18,63.5, -22,63.8 },
        { 11,78.5, 16,80, 25,80.2, 20,77, 15,77 },
        { 52,71, 56,74, 68,77, 60,75, 55,72 },
        { 12.5,38, 15.5,38.2, 15,36.7 },
        { 8.5,41, 9.7,41, 9.5,39, 8.5,39 },
        -- Japan, Sakhalin, Taiwan, Hainan, Sri Lanka
        { 130.9,34, 133,35.5, 136,36, 137,37.3, 139,38, 140,40.5, 141.5,41.4, 142,39.5, 141,37, 140.8,35.7,
          139.8,35, 138,34.7, 136.8,34.5, 135.5,33.5, 135,34.6, 132.5,34.3 },
        { 140,41.5, 141,45.4, 145.5,43.3, 143,42 },
        { 130,33.5, 131.8,33.2, 131.2,31.2, 130.2,31.2, 129.8,33 },
        { 142,54, 143.5,53, 143,49, 142,46, 142,50 },
        { 121.5,25, 122,24.5, 120.8,22, 120.1,23.5 },
        { 108.7,19.5, 110.5,20, 111,19.5, 109.5,18.2 },
        { 79.8,9.8, 81.8,7.5, 81,6, 80,6.5, 79.8,8.5 },
        -- Sumatra, Java, Borneo, Sulawesi, New Guinea, Luzon, Mindanao
        { 95.3,5.5, 98,4, 100.5,2, 103.5,-1, 106,-3, 105.8,-5.8, 104.5,-5.8, 101,-2.5, 98.5,1, 96,3 },
        { 105.2,-6.8, 108,-6.5, 111,-6.5, 114.5,-7.7, 114,-8.7, 110,-8, 106,-7.2 },
        { 109,1.5, 111,1.8, 113,3.2, 115.5,5, 117,7, 119,5, 117.5,4, 118.5,1, 117,-1, 116,-3.5, 114.5,-4,
          111.5,-3.2, 110,-2.5, 109.5,0 },
        { 119.5,0, 121,1.4, 125,1.5, 123,0.5, 121.5,-1, 123,-1, 123,-4, 121.5,-4.7, 121,-2.8, 120.5,-5.5,
          119.5,-5.5, 119,-3 },
        { 131,-0.8, 134,-0.8, 135,-3.3, 138,-1.7, 141,-2.6, 145.8,-5.3, 147.5,-6, 147.5,-8, 150.5,-10.5,
          147,-10, 144,-7.8, 141,-9.1, 138,-8.3, 137.8,-5.5, 133,-4, 132,-2.8 },
        { 120.5,18.5, 122.2,18.4, 122,16.5, 121.6,14.2, 124,12.7, 123,13.8, 120.7,14.3, 120,16 },
        { 122,7, 123.5,8.5, 126.5,9, 126.3,6.8, 125.5,5.8, 124,6.5 },
        -- Australia, Tasmania, New Zealand
        { 113.5,-22, 114.2,-26, 115,-30, 115,-34.3, 118,-35, 123.5,-34, 126,-32.3, 131,-31.5, 134,-32.8,
          135.5,-34.8, 137.5,-35.5, 140,-38, 143.5,-38.8, 146.3,-39, 148,-37.8, 150,-37, 151.3,-33.8, 153.2,-30,
          153.5,-27, 152.5,-24, 150.5,-22.3, 148.7,-20.3, 146.2,-19, 145.3,-15, 143.5,-14, 142.5,-10.8,
          141.5,-13.5, 141.5,-17, 139.5,-17.5, 137,-15.5, 135.5,-14.8, 136.8,-12.2, 132.5,-11.4, 130,-13,
          129.5,-15, 127,-14, 124,-16.3, 122.2,-17.5, 121,-19.5, 117.5,-20.8, 114.5,-21.7 },
        { 145,-40.8, 148.3,-41, 147.8,-43.2, 146.2,-43.5 },
        { 172.7,-34.5, 175.5,-37, 178.5,-37.7, 177,-39.5, 175,-41.5, 174.8,-39.5, 173.8,-39.2, 174.7,-37 },
        { 172.7,-40.5, 174,-41.5, 173,-43.5, 171,-44.5, 170.5,-46, 168,-46.5, 166.5,-45.8, 168.5,-44, 171,-42.5 },
        -- Antarctica
        { -180,-78, -160,-78, -140,-75, -120,-74, -100,-72.5, -80,-73, -72,-70, -64,-65, -58,-64, -62,-70,
          -60,-75, -45,-78, -30,-78, -15,-72, 0,-70, 20,-69, 40,-68, 60,-67, 70,-69.5, 80,-67, 100,-66, 120,-66.5,
          140,-66.5, 150,-70, 165,-71, 170,-77, 180,-78, 180,-90, -180,-90 },
    }
    -- Inland seas (painted white on top of the land).
    local SEAS = {
        { 28,41.9, 28.7,43.5, 29.7,45.2, 30.5,46.5, 32.5,45.4, 33.7,44.4, 35.5,45.3, 38,46.5, 37.5,44.7,
          41.5,43, 41.5,41.5, 36,41.5, 31,41.2, 29,41.1 },
        { 47,45, 49,46.5, 53,46.8, 53.5,45, 51,44.5, 51,42, 53,40, 53.8,37.5, 51,36.7, 49,38, 49,40,
          50.3,40.4, 49.5,42, 47.5,43 },
    }

    local MAPW = 1032
    local MAPH = 516

    local function px(lon) return math.floor((lon + 180) / 360 * (MAPW - 1) + 0.5) end
    local function py(lat) return math.floor((90 - lat) / 180 * (MAPH - 1) + 0.5) end

    -- Scanline polygon fill (even-odd), poly = flat lon/lat list.
    local function fillPoly(bb, ox, oy, poly, color)
        local n = #poly / 2
        local X, Y = {}, {}
        local ymin, ymax = math.huge, -math.huge
        for i = 1, n do
            X[i], Y[i] = px(poly[2 * i - 1]), py(poly[2 * i])
            if Y[i] < ymin then ymin = Y[i] end
            if Y[i] > ymax then ymax = Y[i] end
        end
        for y = ymin, ymax do
            local xs = {}
            local j = n
            for i = 1, n do
                local y1, y2 = Y[j], Y[i]
                if (y1 <= y and y2 > y) or (y2 <= y and y1 > y) then
                    xs[#xs + 1] = X[j] + (y - y1) * (X[i] - X[j]) / (y2 - y1)
                end
                j = i
            end
            table.sort(xs)
            for k = 1, #xs - 1, 2 do
                local a, b = math.floor(xs[k] + 0.5), math.floor(xs[k + 1] + 0.5)
                if b >= a then if Blitbuffer.isColor8(color) then bb:paintRect(ox + a, oy + y, b - a + 1, 1, color) else bb:paintRectRGB32(ox + a, oy + y, b - a + 1, 1, color) end end
            end
        end
    end

    local function strokePoly(bb, ox, oy, poly, color, closed)
        local n = #poly / 2
        local last = closed and n + 1 or n
        for i = 2, last do
            local a = (i - 1)
            local b = (i > n) and 1 or i
            K.line(bb, ox + px(poly[2 * a - 1]), oy + py(poly[2 * a]), ox + px(poly[2 * b - 1]), oy + py(poly[2 * b]), 2, color)
        end
    end

    -- Pre-render the static world map once into a bitmap (fast repaints on e-ink).
    local mapbb
    local function worldBitmap()
        if mapbb then return mapbb end
        local bb = Blitbuffer.new(MAPW, MAPH, Screen.bb and Screen.bb:getType() or nil)
        local KK = package.loaded["ktkit"]
        local SEA = KK and KK.C.lblue or WHITE
        local LANDC = KK and KK.rgb(0x9C, 0xD0, 0x80) or LAND
        if KK and bb:getType() ~= Blitbuffer.TYPE_BBRGB32 then
            bb:free(); bb = Blitbuffer.new(MAPW, MAPH, Blitbuffer.TYPE_BBRGB32)
        end
        if KK then KK.fill(bb, 0, 0, MAPW, MAPH, SEA) else bb:fill(WHITE) end
        -- graticule every 30 degrees
        for lon = -180, 180, 30 do bb:paintRect(px(lon), 0, 1, MAPH, GRID) end
        for lat = -90, 90, 30 do bb:paintRect(0, math.min(py(lat), MAPH - 1), MAPW, 1, GRID) end
        bb:paintRect(0, py(0), MAPW, 2, Blitbuffer.COLOR_GRAY_B) -- equator
        for _i, p in ipairs(LANDS) do fillPoly(bb, 0, 0, p, LANDC) end
        for _i, p in ipairs(SEAS) do fillPoly(bb, 0, 0, p, SEA) end
        for i, p in ipairs(LANDS) do strokePoly(bb, 0, 0, p, Blitbuffer.COLOR_GRAY_5, i < #LANDS) end
        for _i, p in ipairs(SEAS) do strokePoly(bb, 0, 0, p, Blitbuffer.COLOR_GRAY_5, true) end
        mapbb = bb
        return bb
    end
    local CITIES = { { "Reykjavik", 64.1, -21.9 }, { "London", 51.5, -0.1 }, { "Madrid", 40.4, -3.7 }, { "Rome", 41.9, 12.5 }, { "Berlin", 52.5, 13.4 }, { "Moscow", 55.8, 37.6 }, { "Istanbul", 41.0, 29.0 },
        { "Cairo", 30.0, 31.2 }, { "Lagos", 6.5, 3.4 }, { "Nairobi", -1.3, 36.8 }, { "Cape Town", -33.9, 18.4 }, { "Dubai", 25.2, 55.3 }, { "Karachi", 24.9, 67.0 }, { "Delhi", 28.6, 77.2 },
        { "Mumbai", 19.1, 72.9 }, { "Bangkok", 13.8, 100.5 }, { "Singapore", 1.35, 103.8 }, { "Jakarta", -6.2, 106.8 }, { "Beijing", 39.9, 116.4 }, { "Shanghai", 31.2, 121.5 }, { "Tokyo", 35.7, 139.7 },
        { "Seoul", 37.6, 127.0 }, { "Manila", 14.6, 121.0 }, { "Sydney", -33.9, 151.2 }, { "Perth", -31.95, 115.9 }, { "Auckland", -36.8, 174.8 }, { "Honolulu", 21.3, -157.9 }, { "Anchorage", 61.2, -149.9 },
        { "Vancouver", 49.3, -123.1 }, { "Los Angeles", 34.1, -118.2 }, { "Denver", 39.7, -105.0 }, { "Mexico City", 19.4, -99.1 }, { "Chicago", 41.9, -87.6 }, { "Toronto", 43.65, -79.4 }, { "New York", 40.7, -74.0 },
        { "Miami", 25.8, -80.2 }, { "Bogota", 4.7, -74.1 }, { "Lima", -12.0, -77.0 }, { "Sao Paulo", -23.5, -46.6 }, { "Buenos Aires", -34.6, -58.4 } }
    local temps, G
    local function load()
        local la, lo = {}, {}
        for i, c in ipairs(CITIES) do la[i], lo[i] = c[2], c[3] end
        K.work("Checking the world's weather…", function() return K.getJSON("https://api.open-meteo.com/v1/forecast?current=temperature_2m,weather_code&latitude=" .. table.concat(la, ",") .. "&longitude=" .. table.concat(lo, ",")) end, function(d)
            if type(d) ~= "table" then K.info("Could not reach Open-Meteo.") return end
            if d.latitude then d = { d } end
            temps = {}
            for i, r in ipairs(d) do temps[i] = r.current and tonumber(r.current.temperature_2m) end
            G.set("Updated " .. os.date("%H:%M") .. " · current air temperature"); G.redraw(true)
        end)
    end
    local function tcol(t)
        local u = math.max(0, math.min(1, (t + 20) / 60))
        if u < 0.5 then local k = u / 0.5; return K.rgb(math.floor(40 + 160 * k), math.floor(80 + 160 * k), 240) end
        local k = (u - 0.5) / 0.5
        return K.rgb(240, math.floor(240 - 200 * k), math.floor(200 - 190 * k))
    end
    local function paint(bb, x, y, w, h)
        local map = worldBitmap()
        local ox, oy = x, y + 10
        bb:blitFrom(map, ox, oy, 0, 0, math.min(MAPW, w), MAPH)
        if not temps then return end
        local hot, cold = nil, nil
        for i, c in ipairs(CITIES) do
            local t = temps[i]
            if t then
                local qx, qy = ox + px(c[3]), oy + py(c[2])
                K.rrect(bb, qx - 24, qy - 16, 48, 32, tcol(t), 10)
                K.drawText(bb, K.fmt(t, 0), 20, qx - 24, qy - 16, 48, 32, K.BLACK, true)
                if not hot or t > temps[hot] then hot = i end
                if not cold or t < temps[cold] then cold = i end
            end
        end
        local ty = oy + MAPH + 20
        for k = 0, 12 do local t = -20 + k * 5; K.fill(bb, x + 60 + k * 70, ty, 70, 24, tcol(t)); K.drawText(bb, tostring(t), 16, x + 60 + k * 70, ty + 26, 70, 22, K.DARK) end
        if hot and cold then K.drawWrapped(bb, string.format("Hottest: %s %s °C · Coldest: %s %s °C", CITIES[hot][1], K.fmt(temps[hot], 1), CITIES[cold][1], K.fmt(temps[cold], 1)), 26, x + 30, ty + 70, w - 60, K.BLACK, true) end
        -- every city, hottest first, in as many columns as it takes to fit the space left
        local list = {}
        for i in ipairs(CITIES) do if temps[i] then list[#list + 1] = i end end
        table.sort(list, function(a, b) return temps[a] > temps[b] end)
        local ly, rh = ty + 120, 36
        local rows = math.max(1, math.floor((y + h - ly - 6) / rh))
        local cols = math.max(1, math.ceil(#list / rows))
        rows = math.ceil(#list / cols)
        local cw = math.floor((w - 40) / cols)
        local fs = cols > 3 and 20 or 24
        for n, i in ipairs(list) do
            local c, r = math.floor((n - 1) / rows), (n - 1) % rows
            local cx, cy = x + 20 + c * cw, ly + r * rh
            K.rrect(bb, cx, cy + 3, 58, rh - 6, tcol(temps[i]), 8)
            K.drawText(bb, K.fmt(temps[i], 0) .. "°", fs, cx, cy + 3, 58, rh - 6, K.BLACK, true)
            K.drawTextL(bb, CITIES[i][1], fs, cx + 66, cy + math.floor((rh - fs * 1.4) / 2), K.BLACK)
        end
    end
    G = K.game{ title = "World Weather Map", color = K.C.cyan, paint = paint, on_close = on_close, rows = { { { text = "Refresh", callback = load } } } }
    G.set("Loading…"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_worldweather", is_doc_only = false }
