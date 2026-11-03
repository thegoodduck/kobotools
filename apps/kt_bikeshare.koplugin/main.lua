-- Bike Share: Live bikes and free docks at nearby bike-share stations worldwide (CityBikes)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bikeshare = function(on_close)
    local K = require("ktkit")
    local st = K.settings("bikeshare")
    local function stations(net)
        K.work("Loading stations…", function() return K.getJSON("https://api.citybik.es/v2/networks/" .. net.id) end, function(d)
            local list = d and d.network and d.network.stations or {}
            local loc = K.settings("bikeshare"):readSetting("location")
            if loc then
                for _, s in ipairs(list) do s.dist = math.sqrt(((s.latitude - loc.lat) * 111) ^ 2 + ((s.longitude - loc.lon) * 111 * math.cos(math.rad(loc.lat))) ^ 2) end
                table.sort(list, function(a, b) return (a.dist or 0) < (b.dist or 0) end)
            end
            local its = {}
            for i, s in ipairs(list) do
                if i > 80 then break end
                its[#its + 1] = { text = s.name, mandatory = string.format("%d bikes · %d docks%s", s.free_bikes or 0, s.empty_slots or 0, s.dist and string.format(" · %.1f km", s.dist) or "") }
            end
            if #its == 0 then its[1] = { text = "No stations" } end
            K.menu{ title = net.name .. " — nearest first", items = its }
        end)
    end
    local function pickNetwork(loc)
        K.work("Finding bike-share systems…", function() return K.getJSON("https://api.citybik.es/v2/networks?fields=id,name,location") end, function(d)
            local nets = d and d.networks or {}
            for _, n in ipairs(nets) do n.dist = math.sqrt(((n.location.latitude - loc.lat) * 111) ^ 2 + ((n.location.longitude - loc.lon) * 111 * math.cos(math.rad(loc.lat))) ^ 2) end
            table.sort(nets, function(a, b) return a.dist < b.dist end)
            local its = {}
            for i = 1, math.min(12, #nets) do local n = nets[i]; its[#its + 1] = { text = n.name, mandatory = string.format("%s · %d km", n.location.city or "", n.dist), callback = function() st:saveSetting("net", { id = n.id, name = n.name }); st:flush(); stations(n) end } end
            K.menu{ title = "Bike share near " .. loc.name, items = its }
        end)
    end
    K.menu{ title = "Bike Share", on_close = on_close, items = {
        { text = "My stations", callback = function() local n = st:readSetting("net"); if n then stations(n) else K.location("bikeshare", pickNetwork) end end },
        { text = "Choose system near me", callback = function() K.location("bikeshare", pickNetwork) end },
        { text = "Change my place", callback = function() K.location("bikeshare", pickNetwork, true) end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bikeshare", is_doc_only = false }
