-- Day & Night Map: World map in colour showing where it is day and night right now, with the sun's position
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.daynight = function(on_close)
    local K = require("ktkit")
    local RenderImage = require("ui/renderimage")
    local Blitbuffer = require("ffi/blitbuffer")
    local L = K.layout(1)
    local S = math.min(L.bw, L.avail - 40)
    local world, G
    local cache = K.dataDir("maps") .. "/tiles"
    require("libs/libkoreader-lfs").mkdir(cache)
    local function tile(x, y)
        local f = cache .. "/1_" .. x .. "_" .. y .. ".png"
        local fh = io.open(f, "rb")
        local data
        if fh then data = fh:read("*a"); fh:close() end
        if not data or #data < 100 then
            data = K.fetch("https://tile.openstreetmap.org/1/" .. x .. "/" .. y .. ".png", { ["User-Agent"] = "kobotools/2.0 (KOReader map viewer on a Kobo e-reader)" })
            if data then local o = io.open(f, "wb"); if o then o:write(data); o:close() end end
        end
        return data
    end
    local function build()
        K.work("Loading world map…", function()
            local bb = Blitbuffer.new(512, 512, Blitbuffer.TYPE_BBRGB32)
            for ty = 0, 1 do for tx = 0, 1 do
                local data = tile(tx, ty)
                if data then local ok, t = pcall(function() return RenderImage:renderImageData(data, #data, false) end); if ok and t then bb:blitFrom(t, tx * 256, ty * 256, 0, 0, 256, 256); t:free() end end
            end end
            return RenderImage:scaleBlitBuffer(bb, S, S, true)
        end, function(b) if world then world:free() end world = b; G.redraw(true) end)
    end
    local function paint(bb, x, y, w, h)
        local ox = x + math.floor((w - S) / 2)
        if world then bb:blitFrom(world, ox, y, 0, 0, S, S) else K.fill(bb, ox, y, S, S, K.C.lblue) end
        local t = os.date("!*t")
        local doy = tonumber(os.date("!%j"))
        local dec = 23.44 * math.sin(2 * math.pi * (doy - 81) / 365)
        local sublon = (12 - (t.hour + t.min / 60)) * 15
        local step = 8
        for py = 0, S - 1, step do
            local my = math.pi * (1 - 2 * (py + step / 2) / S)
            local lat = math.deg(math.atan(math.sinh(my)))
            for px = 0, S - 1, step do
                local lon = (px + step / 2) / S * 360 - 180
                local c = math.sin(math.rad(lat)) * math.sin(math.rad(dec)) + math.cos(math.rad(lat)) * math.cos(math.rad(dec)) * math.cos(math.rad(lon - sublon))
                if c < 0 then bb:darkenRect(ox + px, y + py, step, step, c < -0.1 and 0.55 or 0.3) end
            end
        end
        local sx = ox + (sublon + 180) / 360 * S
        local my = math.log(math.tan(math.pi / 4 + math.rad(dec) / 2))
        local sy = y + (1 - my / math.pi) / 2 * S
        K.disc(bb, sx, sy, 18, K.C.yellow, K.C.orange, 4)
        K.drawTextL(bb, "© OpenStreetMap contributors", 18, ox + 6, y + S - 26, K.DARK)
    end
    G = K.game{ title = "Day & Night Map", color = K.C.navy, paint = paint, on_close = on_close, on_exit = function() if world then world:free(); world = nil end end, rows = {
        { { text = "Refresh", callback = function() G.set("UTC " .. os.date("!%H:%M") .. " — shaded = night"); G.redraw(true) end } } } }
    G.set("UTC " .. os.date("!%H:%M") .. " — shaded = night, ☀ = sun overhead"); G.show()
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_daynight", is_doc_only = false }
