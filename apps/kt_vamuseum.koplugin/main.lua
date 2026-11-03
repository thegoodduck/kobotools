-- V&A Collections: Design and decorative art from London's Victoria and Albert Museum: tiles, textiles, posters
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.vamuseum = function(on_close)
    local K = require("ktkit")
    local st = K.settings("vamuseum")
    local function search(q)
        st:saveSetting("q", q); st:flush()
        K.work("Searching the V&A…", function() return K.getJSON("https://api.vam.ac.uk/v2/objects/search?images_exist=1&page_size=40&q=" .. K.urlencode(q)) end, function(d)
            local recs = d and d.records or {}
            local sources = {}
            for _, r in ipairs(recs) do
                local base = r._images and r._images._iiif_image_base_url
                if base then
                    local title = (r._primaryTitle and r._primaryTitle ~= "") and r._primaryTitle or (r.objectType or "Object")
                    sources[#sources + 1] = { title:sub(1, 50), get = function()
                        return base .. "full/!1000,1100/0/default.jpg", string.format("%s · %s · %s", title, r._primaryMaker and r._primaryMaker.name or "unknown maker", r._primaryDate or "")
                    end }
                end
            end
            if #sources == 0 then K.info("Nothing with images for " .. q) return end
            K.imageViewer{ title = "V&A: " .. q, color = K.C.purple, bg = K.WHITE, on_close = function() end, sources = sources }
        end)
    end
    local items = { { text = "⌕ Search…", callback = function() K.input("Search the V&A", "e.g. William Morris, kimono, poster", function(t) if t ~= "" then search(t) end end, st:readSetting("q", "")) end } }
    for _, q in ipairs({ "William Morris", "Tiles", "Kimono", "Art Nouveau poster", "Wallpaper", "Embroidery", "Jewellery", "Ceramics", "Fashion plate", "Stained glass", "Islamic", "Toys" }) do items[#items + 1] = { text = q, callback = function() search(q) end } end
    K.menu{ title = "V&A Collections", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_vamuseum", is_doc_only = false }
