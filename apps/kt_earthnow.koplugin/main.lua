-- Earth Now: Today's colour images of the whole Earth from NASA EPIC and NOAA GOES satellites
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.earthnow = function(on_close)
    local K = require("ktkit")
    local function goes(sat, name)
        return { name, get = function() return "https://cdn.star.nesdis.noaa.gov/" .. sat .. "/ABI/FD/GEOCOLOR/678x678.jpg", name .. " full disk, GeoColor, updated every 10 minutes (NOAA/NESDIS)." end }
    end
    K.imageViewer{ title = "Earth Now", color = K.C.blue, on_close = on_close, sources = {
        { "NASA EPIC (DSCOVR)", get = function()
            local d = K.getJSON("https://epic.gsfc.nasa.gov/api/natural")
            if not d or #d == 0 then return nil, "EPIC unavailable" end
            local e = d[math.max(1, math.floor(#d / 2))]
            local y, m, dd = e.date:match("(%d+)-(%d+)-(%d+)")
            return string.format("https://epic.gsfc.nasa.gov/archive/natural/%s/%s/%s/jpg/%s.jpg", y, m, dd, e.image),
                "EPIC camera on DSCOVR, 1.5 million km away, " .. e.date .. ". Centre: " .. string.format("%.1f°, %.1f°", e.centroid_coordinates.lat, e.centroid_coordinates.lon)
        end },
        goes("GOES16", "GOES-East (Americas)"),
        goes("GOES18", "GOES-West (Pacific)"),
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_earthnow", is_doc_only = false }
