-- Flights Overhead: Live aircraft near a place from the OpenSky Network: callsign, altitude, speed
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.flights = function(on_close)
    local K = require("ktkit")
    local function show(l)
        K.work("Asking OpenSky…", function()
            local d = 1.0
            return K.getJSON(string.format("https://opensky-network.org/api/states/all?lamin=%.3f&lomin=%.3f&lamax=%.3f&lomax=%.3f", l.lat - d, l.lon - d * 1.5, l.lat + d, l.lon + d * 1.5))
        end, function(d)
            local items = {}
            local list = {}
            for _, s in ipairs(d and d.states or {}) do
                local lat, lon = tonumber(s[7]), tonumber(s[6])
                if lat and lon then
                    local dist = math.sqrt(((lat - l.lat) * 111) ^ 2 + ((lon - l.lon) * 111 * math.cos(math.rad(l.lat))) ^ 2)
                    list[#list + 1] = { cs = (s[2] or "?"):gsub("%s+$", ""), country = s[3] or "", alt = tonumber(s[8]) or 0, vel = tonumber(s[10]) or 0, hdg = tonumber(s[11]) or 0, ground = s[9] == true, dist = dist }
                end
            end
            table.sort(list, function(a, b) return a.dist < b.dist end)
            for _, f in ipairs(list) do
                items[#items + 1] = { text = (f.cs ~= "" and f.cs or "(no callsign)") .. "  · " .. f.country, mandatory = f.ground and "on ground" or string.format("%d m · %d km/h · %d km", f.alt, f.vel * 3.6, f.dist),
                    callback = function() K.viewer(f.cs, string.format("Origin country: %s\nAltitude: %d m (%d ft)\nSpeed: %d km/h\nHeading: %d°\nDistance from %s: %.1f km", f.country, f.alt, f.alt * 3.28, f.vel * 3.6, f.hdg, l.name, f.dist), { font_size = 30 }) end }
            end
            if #items == 0 then items[1] = { text = "No aircraft found (or OpenSky is rate-limiting — try again later)" } end
            K.menu{ title = #list .. " aircraft near " .. l.name, items = items }
        end)
    end
    K.menu{ title = "Flights Overhead", on_close = on_close, items = {
        { text = "Near my saved place", callback = function() K.location("flights", show) end },
        { text = "Near another place…", callback = function() K.location("flights", show, true) end },
        { text = "About", callback = function() K.viewer("About", "Live positions from the OpenSky Network (anonymous access, updated every ~10 s, rate-limited). Shows aircraft within about 100 km.") end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_flights", is_doc_only = false }
