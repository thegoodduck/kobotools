-- NASA Images: Search NASA's image library — planets, nebulae, astronauts, Earth — and view in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.nasaimages = function(on_close)
    local K = require("ktkit")
    local function search(q)
        K.work("Searching NASA images…", function() return K.getJSON("https://images-api.nasa.gov/search?media_type=image&q=" .. K.urlencode(q)) end, function(d)
            local items = d and d.collection and d.collection.items or {}
            local sources = {}
            for i, it in ipairs(items) do
                if #sources >= 30 then break end
                local meta = it.data and it.data[1] or {}
                local link = it.links and it.links[1] and it.links[1].href
                if link then
                    local manifest = it.href
                    sources[#sources + 1] = { (meta.title or "Image"):sub(1, 50), get = function()
                        -- pick the best size this item actually has: medium > small > large > orig > thumb
                        local url = link
                        local list = manifest and K.getJSON(manifest)
                        if list then
                            local rank = { ["~medium"] = 5, ["~small"] = 4, ["~large"] = 3, ["~orig"] = 2, ["~thumb"] = 1 }
                            local best = 0
                            for _, u in ipairs(list) do
                                local tag = u:match("(~%a+)%.jpe?g$")
                                if tag and (rank[tag] or 0) > best then best, url = rank[tag], u end
                            end
                        end
                        return (url:gsub("^http:", "https:")), (meta.title or "") .. " — " .. ((meta.date_created or ""):sub(1, 10)) .. ". " .. K.strip(meta.description or ""):sub(1, 300)
                    end }
                end
            end
            if #sources == 0 then K.info("No images found for " .. q) return end
            K.imageViewer{ title = "NASA: " .. q, color = K.C.navy, on_close = function() end, sources = sources }
        end)
    end
    local items = {}
    for _, q in ipairs({ "Saturn", "Jupiter", "Mars surface", "Nebula", "Galaxy", "Earth from space", "Astronaut spacewalk", "Moon", "Aurora", "Hubble", "James Webb", "Rocket launch" }) do
        items[#items + 1] = { text = q, callback = function() search(q) end }
    end
    table.insert(items, 1, { text = "Search…", callback = function() K.input("Search NASA images", "e.g. comet", function(t) if t ~= "" then search(t) end end) end })
    K.menu{ title = "NASA Images", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_nasaimages", is_doc_only = false }
