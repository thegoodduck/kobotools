-- Met Museum: Browse public-domain masterpieces from The Metropolitan Museum of Art in full colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.metmuseum = function(on_close)
    local K = require("ktkit")
    local st = K.settings("metmuseum")
    local function search(q)
        st:saveSetting("q", q); st:flush()
        K.work("Searching the Met…", function() return K.getJSON("https://collectionapi.metmuseum.org/public/collection/v1.1/search?hasImages=true&limit=40&q=" .. K.urlencode(q)) end, function(d)
            local ids = d and d.objectIDs or {}
            if #ids == 0 then K.info("Nothing found for " .. q) return end
            local sources = {}
            for _, id in ipairs(ids) do
                sources[#sources + 1] = { "Object " .. id, get = function()
                    local o = K.getJSON("https://collectionapi.metmuseum.org/public/collection/v1/objects/" .. id)
                    if not o then return nil, "the Met didn't answer — check Wi-Fi and tap Refresh" end
                    if not o.primaryImageSmall or o.primaryImageSmall == "" then return nil, "this object has no public image — tap ▶ for the next one" end
                    return o.primaryImageSmall, string.format("%s — %s%s · %s", o.title or "Untitled", o.artistDisplayName ~= "" and o.artistDisplayName or "Unknown artist", (o.objectDate or "") ~= "" and (", " .. o.objectDate) or "", o.department or "")
                end }
            end
            K.imageViewer{ title = "Met: " .. q, color = K.C.red, bg = K.WHITE, on_close = function() end, sources = sources }
        end)
    end
    local items = { { text = "⌕ Search the collection…", callback = function() K.input("Search the Met", "e.g. Monet, armor, Egypt, tea", function(t) if t ~= "" then search(t) end end, st:readSetting("q", "")) end } }
    for _, q in ipairs({ "Van Gogh", "Monet", "Hokusai", "Vermeer", "Egyptian", "Armor", "Tiffany", "Rembrandt", "Ukiyo-e", "Impressionism", "Flowers", "Cats" }) do items[#items + 1] = { text = q, callback = function() search(q) end } end
    K.menu{ title = "Met Museum", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_metmuseum", is_doc_only = false }
