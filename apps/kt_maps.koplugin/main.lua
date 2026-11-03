-- Maps: Colour OpenStreetMap viewer with pan, zoom, place search and a rain-radar overlay
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.maps = function(on_close)
    local K = require("ktkit")
    local RenderImage = require("ui/renderimage")
    local lfs = require("libs/libkoreader-lfs")
    local st = K.settings("maps")
    local view = st:readSetting("view") or { lat = 51.5074, lon = -0.1278, z = 12, name = "London" }
    local radar = false
    local tiles = {}
    local cacheDir = K.dataDir("maps") .. "/tiles"
    lfs.mkdir(cacheDir)
    local UA = { ["User-Agent"] = "kobotools/2.0 (KOReader map viewer on a Kobo e-reader)" }
    local L = K.layout(2)
    local W, H = L.bw, L.avail
    local SC = 1.5 -- tile scale for the 300 dpi screen
    local TS = math.floor(256 * SC)
    local G
    local function lon2x(lon, z) return (lon + 180) / 360 * 2 ^ z end
    local function lat2y(lat, z) local r = math.rad(lat); return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * 2 ^ z end
    local function x2lon(x, z) return x / 2 ^ z * 360 - 180 end
    local function y2lat(y, z) local n = math.pi - 2 * math.pi * y / 2 ^ z; return math.deg(math.atan(0.5 * (math.exp(n) - math.exp(-n)))) end
    local function freeTiles() for _, t in pairs(tiles) do if t.bb then t.bb:free() end if t.rb then t.rb:free() end end tiles = {} end
    local function getTile(url, file)
        local f = file and io.open(file, "rb")
        local data
        if f then data = f:read("*a"); f:close() end
        if not data or #data < 100 then
            data = K.fetch(url, UA)
            if data and #data > 100 and file then local o = io.open(file, "wb"); if o then o:write(data); o:close() end end
        end
        if not data then return nil end
        local ok, bb = pcall(function() return RenderImage:renderImageData(data, #data, false) end)
        if ok and bb then
            local s = RenderImage:scaleBlitBuffer(bb, TS, TS, true)
            return s
        end
    end
    local function load()
        freeTiles()
        K.work("Loading map tiles…", function()
            local cx, cy = lon2x(view.lon, view.z) * TS, lat2y(view.lat, view.z) * TS
            local x0, y0 = cx - W / 2, cy - H / 2
            local radarPath
            if radar and view.z <= 7 then
                local d = K.getJSON("https://api.rainviewer.com/public/weather-maps.json")
                local past = d and d.radar and d.radar.past
                if past and #past > 0 then radarPath = d.host .. past[#past].path end
            end
            local n = 2 ^ view.z
            for ty = math.floor(y0 / TS), math.floor((y0 + H) / TS) do
                for tx = math.floor(x0 / TS), math.floor((x0 + W) / TS) do
                    if ty >= 0 and ty < n then
                        local wx = tx % n
                        local t = { px = tx * TS - x0, py = ty * TS - y0 }
                        t.bb = getTile(string.format("https://tile.openstreetmap.org/%d/%d/%d.png", view.z, wx, ty), string.format("%s/%d_%d_%d.png", cacheDir, view.z, wx, ty))
                        if radarPath then t.rb = getTile(string.format("%s/256/%d/%d/%d/2/1_1.png", radarPath, view.z, wx, ty), nil) end
                        tiles[#tiles + 1] = t
                    end
                end
            end
            return true
        end, function()
            st:saveSetting("view", view); st:flush()
            G.set(string.format("%s   zoom %d   %.4f, %.4f%s", view.name or "", view.z, view.lat, view.lon, radar and (view.z <= 7 and "   radar on" or "   radar: zoom out to 7") or ""))
            G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        K.fill(bb, x, y, w, h, K.C.lblue)
        for _, t in ipairs(tiles) do
            if t.bb then
                local sx, sy = math.max(0, -t.px), math.max(0, -t.py)
                local dx, dy = math.max(0, t.px), math.max(0, t.py)
                local cw, ch = math.min(TS - sx, w - dx), math.min(TS - sy, h - dy)
                if cw > 0 and ch > 0 then
                    bb:blitFrom(t.bb, x + dx, y + dy, sx, sy, cw, ch)
                    if t.rb then pcall(function() bb:alphablitFrom(t.rb, x + dx, y + dy, sx, sy, cw, ch) end) end
                end
            end
        end
        K.ring(bb, x + w / 2, y + h / 2, 16, K.C.red, 5)
        K.fill(bb, x + w / 2 - 2, y + h / 2 - 30, 4, 60, K.C.red)
        K.fill(bb, x + w / 2 - 30, y + h / 2 - 2, 60, 4, K.C.red)
        K.drawTextL(bb, "© OpenStreetMap contributors" .. (radar and " · radar RainViewer" or ""), 18, x + 8, y + h - 28, K.DARK)
    end
    local function pan(dx, dy)
        local cx, cy = lon2x(view.lon, view.z) + dx * (W / 2) / TS, lat2y(view.lat, view.z) + dy * (H / 2) / TS
        view.lon, view.lat = x2lon(cx, view.z), y2lat(cy, view.z)
        load()
    end
    local function tap(tx, ty)
        local cx, cy = lon2x(view.lon, view.z) + (tx - W / 2) / TS, lat2y(view.lat, view.z) + (ty - H / 2) / TS
        view.lon, view.lat = x2lon(cx, view.z), y2lat(cy, view.z)
        view.z = math.min(18, view.z + 1)
        load()
    end
    G = K.game{ title = "Maps", color = K.C.green, paint = paint, tap = tap, on_close = on_close, on_exit = freeTiles,
        on_swipe = function(d) if d == "west" then pan(1, 0) elseif d == "east" then pan(-1, 0) elseif d == "north" then pan(0, 1) elseif d == "south" then pan(0, -1) end end,
        rows = {
            { { text = "◀", callback = function() pan(-1, 0) end }, { text = "▲", callback = function() pan(0, -1) end }, { text = "▼", callback = function() pan(0, 1) end },
              { text = "▶", callback = function() pan(1, 0) end }, { text = "−", callback = function() view.z = math.max(2, view.z - 1); load() end },
              { text = "+", callback = function() view.z = math.min(18, view.z + 1); load() end } },
            { { text = "Find place…", callback = function() K.location("maps", function(l) view = { lat = l.lat, lon = l.lon, z = 13, name = l.name }; load() end, true) end },
              { text = "Rain radar", callback = function() radar = not radar; if radar and view.z > 7 then view.z = 7 end load() end },
              { text = "World", callback = function() view = { lat = 30, lon = 0, z = 2, name = "World" }; load() end } } } }
    G.set("Tap the map to zoom in there; swipe or arrows to pan"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_maps", is_doc_only = false }
