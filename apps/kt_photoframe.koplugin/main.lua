-- Photo Frame: A colour photo frame of beautiful free photography (Lorem Picsum / Unsplash photographers)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.photoframe = function(on_close)
    local K = require("ktkit")
    K.seed()
    local list
    local sources = { { "Loading…", get = function() return nil, "still loading — try again in a moment" end } }
    local function build()
        sources = {}
        for _, p in ipairs(list) do
            sources[#sources + 1] = { "Photo by " .. (p.author or "?"), get = function()
                return "https://picsum.photos/id/" .. p.id .. "/1000/1100", "Photo by " .. (p.author or "unknown") .. " · picsum.photos #" .. p.id
            end }
        end
    end
    K.work("Finding photos…", function() return K.getJSON("https://picsum.photos/v2/list?limit=40&page=" .. math.random(1, 25)) end, function(d)
        if type(d) ~= "table" or #d == 0 then K.info("Could not reach Lorem Picsum.") on_close() return end
        list = d
        K.shuffle(list)
        build()
        K.imageViewer{ title = "Photo Frame", color = K.C.teal, bg = K.WHITE, on_close = on_close, sources = sources, auto = 300 }
    end)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_photoframe", is_doc_only = false }
