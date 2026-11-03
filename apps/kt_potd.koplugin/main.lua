-- Picture of the Day: Wikimedia Commons picture of the day in colour, with today's and past days
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.potd = function(on_close)
    local K = require("ktkit")
    local offset = 0
    local function src(days)
        return { days == 0 and "Today" or (days .. " days ago"), get = function()
            local t = os.time() - days * 86400
            local d = K.getJSON("https://api.wikimedia.org/feed/v1/wikipedia/en/featured/" .. os.date("%Y/%m/%d", t))
            local im = d and d.image
            if not im then return nil, "No picture for that day" end
            local url = im.thumbnail and im.thumbnail.source or (im.image and im.image.source)
            local desc = im.description and (im.description.text or "") or ""
            return url, K.strip(desc) .. "  (" .. os.date("%d %b %Y", t) .. ", " .. ((im.artist and im.artist.text) and K.strip(im.artist.text) or "Wikimedia Commons") .. ")"
        end }
    end
    local sources = {}
    for i = 0, 6 do sources[#sources + 1] = src(i) end
    K.imageViewer{ title = "Picture of the Day", color = K.C.teal, bg = K.WHITE, on_close = on_close, sources = sources }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_potd", is_doc_only = false }
