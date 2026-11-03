-- Wikipedia Nearby: Wikipedia articles about places near you, by distance
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wikinearby = function(on_close)
    local K = require("ktkit")
    local function list(l)
        K.work("Searching nearby…", function()
            return K.getJSON(string.format("https://en.wikipedia.org/w/api.php?action=query&list=geosearch&gscoord=%.5f|%.5f&gsradius=10000&gslimit=50&format=json", l.lat, l.lon))
        end, function(d)
            local items = {}
            for _, p in ipairs(d and d.query and d.query.geosearch or {}) do
                local dist = tonumber(p.dist) or 0
                items[#items + 1] = { text = p.title, mandatory = dist < 1000 and (math.floor(dist) .. " m") or (K.fmt(dist / 1000, 1) .. " km"), callback = function()
                    K.work("Loading…", function() return K.getJSON("https://en.wikipedia.org/api/rest_v1/page/summary/" .. K.urlencode(p.title:gsub(" ", "_"))) end, function(s)
                        K.viewer(p.title, (s and s.extract or "No summary") .. "\n\n" .. string.format("%.4f, %.4f", p.lat, p.lon), { font_size = 28,
                            buttons = {{ { text = "Full article", callback = function() K.web("https://en.m.wikipedia.org/wiki/" .. K.urlencode(p.title:gsub(" ", "_"))) end } }} })
                    end)
                end }
            end
            if #items == 0 then items[1] = { text = "Nothing found nearby" } end
            K.menu{ title = "Near " .. l.name, items = items }
        end)
    end
    K.menu{ title = "Wikipedia Nearby", on_close = on_close, items = {
        { text = "Near my saved place", callback = function() K.location("wikinearby", list) end },
        { text = "Near another place…", callback = function() K.location("wikinearby", list, true) end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wikinearby", is_doc_only = false }
