-- Natural Events: Live wildfires, storms, volcanoes and icebergs tracked by NASA EONET
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.eonet = function(on_close)
    local K = require("ktkit")
    local m = K.menu{ title = "Natural Events", items = { { text = "Loading…" } }, on_close = on_close }
    local function load()
        K.work("Loading NASA EONET…", function() return K.getJSON("https://eonet.gsfc.nasa.gov/api/v3/events?status=open&limit=80&days=60") end, function(d, err)
            local items = {}
            if not d or not d.events then items[1] = { text = "Could not load: " .. tostring(err) .. " (retry)", callback = load }
            else
                local byCat = {}
                for _, e in ipairs(d.events) do
                    local c = e.categories and e.categories[1] and e.categories[1].title or "Other"
                    byCat[c] = byCat[c] or {}
                    table.insert(byCat[c], e)
                end
                for c, list in pairs(byCat) do
                    items[#items + 1] = { text = c, mandatory = tostring(#list), callback = function()
                        local its = {}
                        for _, e in ipairs(list) do
                            local g = e.geometry and e.geometry[#e.geometry]
                            its[#its + 1] = { text = e.title, mandatory = g and (g.date or ""):sub(1, 10) or nil, callback = function()
                                local co = g and g.coordinates
                                K.viewer(e.title, string.format("Category: %s\nLast update: %s\nPosition: %s\nObservations: %d\n\nSources:\n%s", c, g and g.date or "?",
                                    (co and type(co[1]) == "number") and string.format("%.2f, %.2f (lat, lon)", co[2], co[1]) or "area", e.geometry and #e.geometry or 0,
                                    (function() local t = {} for _, s in ipairs(e.sources or {}) do t[#t + 1] = s.id .. ": " .. (s.url or "") end return table.concat(t, "\n") end)()), { font_size = 26 })
                            end }
                        end
                        K.menu{ title = c, items = its }
                    end }
                end
            end
            K.refill(m, "Natural events (last 60 days)", items)
        end)
    end
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_eonet", is_doc_only = false }
