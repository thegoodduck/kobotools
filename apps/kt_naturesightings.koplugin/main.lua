-- Nature Sightings: The latest research-grade wildlife and plant sightings worldwide from iNaturalist, as colour photos
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.naturesightings = function(on_close)
    local K = require("ktkit")
    local GROUPS = { { "Everything", "" }, { "Birds", "&iconic_taxa=Aves" }, { "Plants", "&iconic_taxa=Plantae" }, { "Insects", "&iconic_taxa=Insecta" }, { "Mammals", "&iconic_taxa=Mammalia" },
        { "Fungi", "&iconic_taxa=Fungi" }, { "Reptiles", "&iconic_taxa=Reptilia" }, { "Amphibians", "&iconic_taxa=Amphibia" }, { "Fish", "&iconic_taxa=Actinopterygii" } }
    local function show(g)
        K.work("Loading sightings…", function() return K.getJSON("https://api.inaturalist.org/v1/observations?per_page=40&photos=true&quality_grade=research&order_by=created_at" .. g[2]) end, function(d)
            local sources = {}
            for _, r in ipairs(d and d.results or {}) do
                local ph = r.photos and r.photos[1] and r.photos[1].url
                if ph and r.taxon then
                    local name = r.taxon.preferred_common_name or r.taxon.name
                    sources[#sources + 1] = { name:sub(1, 40), get = function()
                        return ph:gsub("square", "medium"), string.format("%s (%s) · %s · %s", name, r.taxon.name or "", r.place_guess or "somewhere", (r.observed_on or ""))
                    end }
                end
            end
            if #sources == 0 then K.info("Could not reach iNaturalist.") return end
            K.imageViewer{ title = g[1], color = K.C.green, bg = K.WHITE, on_close = function() end, sources = sources }
        end)
    end
    local items = {}
    for _, g in ipairs(GROUPS) do items[#items + 1] = { text = g[1], callback = function() show(g) end } end
    K.menu{ title = "Nature Sightings", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_naturesightings", is_doc_only = false }
