-- Openverse Images: Search millions of openly licensed photos and artworks and view them in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.openverse = function(on_close)
    local K = require("ktkit")
    local st = K.settings("openverse")
    local function search(q)
        st:saveSetting("q", q); st:flush()
        K.work("Searching Openverse…", function() return K.getJSON("https://api.openverse.org/v1/images/?page_size=30&q=" .. K.urlencode(q)) end, function(d)
            local res = d and d.results or {}
            if #res == 0 then K.info("No images found for " .. q) return end
            local sources = {}
            for _, r in ipairs(res) do
                sources[#sources + 1] = { (r.title or "Untitled"):sub(1, 50), get = function()
                    local u = r.url
                    if (tonumber(r.width) or 0) > 3200 or (tonumber(r.filesize) or 0) > 4e6 or not u then u = r.thumbnail or ("https://api.openverse.org/v1/images/" .. r.id .. "/thumb/") end
                    return u, string.format("%s — %s · %s %s", r.title or "Untitled", r.creator or "unknown", (r.license or ""):upper(), r.license_version or "")
                end }
            end
            K.imageViewer{ title = "Openverse: " .. q, color = K.C.purple, bg = K.WHITE, on_close = function() end, sources = sources }
        end)
    end
    local items = { { text = "⌕ Search…", callback = function() K.input("Search openly licensed images", "e.g. lighthouse, tulips, aurora", function(t) if t ~= "" then search(t) end end, st:readSetting("q", "")) end } }
    for _, q in ipairs({ "Lighthouse", "Tulips", "Mountains", "Owl", "Northern lights", "Paris", "Vintage poster", "Watercolor", "Coral reef", "Autumn forest", "Hummingbird", "Old maps" }) do
        items[#items + 1] = { text = q, callback = function() search(q) end }
    end
    K.menu{ title = "Openverse Images", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_openverse", is_doc_only = false }
