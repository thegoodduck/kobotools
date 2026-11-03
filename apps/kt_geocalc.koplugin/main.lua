-- Coordinates: Distance, bearing and midpoint between two places; decimal ↔ degrees-minutes-seconds
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.geocalc = function(on_close)
    local K = require("ktkit")
    local function parseCoord(s)
        s = (s or ""):upper()
        local vals = {}
        for part in s:gmatch("[^,;]+") do
            local nums = {}
            for n in part:gmatch("%-?[%d%.]+") do nums[#nums + 1] = tonumber(n) end
            if #nums == 0 then error("Could not read: " .. part) end
            local v = math.abs(nums[1]) + (nums[2] or 0) / 60 + (nums[3] or 0) / 3600
            if nums[1] < 0 or part:find("[SW]") then v = -v end
            vals[#vals + 1] = v
        end
        if #vals ~= 2 then error("Enter latitude, longitude") end
        return vals[1], vals[2]
    end
    local function dms(v, pos, neg)
        local h = v >= 0 and pos or neg
        v = math.abs(v)
        local d = math.floor(v); local m = math.floor((v - d) * 60); local s = ((v - d) * 60 - m) * 60
        return string.format("%d° %02d' %04.1f\" %s", d, m, s, h)
    end
    local COMPASS = { "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW" }
    K.calcApp{ app = "geocalc", title = "Coordinates", on_close = on_close, inputs = {
        { key = "a", label = "Point A (lat, lon)", default = "43.6532, -79.3832", hint = "decimal or 43 39 11 N, 79 22 59 W" },
        { key = "b", label = "Point B (lat, lon)", default = "51.5074, -0.1278" },
    }, compute = function(v)
        local la1, lo1 = parseCoord(v.a)
        local la2, lo2 = parseCoord(v.b)
        local R = 6371.0088
        local p1, p2, dl = math.rad(la1), math.rad(la2), math.rad(lo2 - lo1)
        local h = math.sin((p2 - p1) / 2) ^ 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ^ 2
        local d = 2 * R * math.asin(math.min(1, math.sqrt(h)))
        local brg = (math.deg(math.atan2(math.sin(dl) * math.cos(p2), math.cos(p1) * math.sin(p2) - math.sin(p1) * math.cos(p2) * math.cos(dl))) + 360) % 360
        local bx, by = math.cos(p2) * math.cos(dl), math.cos(p2) * math.sin(dl)
        local pm = math.atan2(math.sin(p1) + math.sin(p2), math.sqrt((math.cos(p1) + bx) ^ 2 + by ^ 2))
        local lm = math.rad(lo1) + math.atan2(by, math.cos(p1) + bx)
        return {
            { "Distance", string.format("%s km · %s mi · %s nmi", K.fmt(d, 1), K.fmt(d / 1.609344, 1), K.fmt(d / 1.852, 1)) },
            { "Initial bearing", K.fmt(brg, 1) .. "° " .. COMPASS[math.floor((brg + 11.25) / 22.5) % 16 + 1] },
            { "Midpoint", K.fmt(math.deg(pm), 4) .. ", " .. K.fmt(((math.deg(lm) + 540) % 360) - 180, 4) },
            { "Flight time (~850 km/h)", string.format("%d h %02d min", math.floor(d / 850), math.floor((d / 850 % 1) * 60)) },
            { "A in DMS", dms(la1, "N", "S") .. ", " .. dms(lo1, "E", "W") },
            { "B in DMS", dms(la2, "N", "S") .. ", " .. dms(lo2, "E", "W") },
            { "Time-zone offset (solar)", K.fmt((lo2 - lo1) / 15, 1) .. " h" },
        }
    end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_geocalc", is_doc_only = false }
