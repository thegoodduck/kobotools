-- Museum Art: Open-access masterpieces from the Cleveland Museum of Art, shown in colour
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.museumart = function(on_close)
    local K = require("ktkit")
    K.seed()
    local Blitbuffer = require("ffi/blitbuffer")
    local RenderImage = require("ui/renderimage")
    local G, img, art
    local L = K.layout(1)
    local IW, IH = L.bw, L.avail - 220
    local function free() if img then img:free(); img = nil end end
    local function load(query)
        K.work("Fetching artwork…", function()
            local url = "https://openaccess-api.clevelandart.org/api/artworks/?has_image=1&cc0=1&limit=20&type=Painting&skip=" .. math.random(0, 2000)
            if query then url = "https://openaccess-api.clevelandart.org/api/artworks/?has_image=1&cc0=1&limit=20&q=" .. K.urlencode(query) end
            local d = K.getJSON(url)
            local list = {}
            for _, a in ipairs(d and d.data or {}) do if a.images and a.images.web and a.images.web.url then list[#list + 1] = a end end
            if #list == 0 then return nil end
            local a = list[math.random(#list)]
            a.artist_display = a.creators and a.creators[1] and a.creators[1].description or ""
            a.date_display = a.creation_date or ""
            a.medium_display = a.technique or ""
            a.place_of_origin = type(a.culture) == "table" and table.concat(a.culture, ", ") or ""
            local data = K.fetch(a.images.web.url)
            return a, data
        end, function(a, data)
            if not a or not data then K.info("Could not load an artwork (offline?)") return end
            art = a
            free()
            local ok, bb = pcall(function() return RenderImage:renderImageData(data, #data, false) end)
            if ok and bb then img = bb end
            G.set((a.title or "?"):sub(1, 60))
            G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if img then
            local iw, ih = img:getWidth(), img:getHeight()
            local sc = math.min(IW / iw, IH / ih, 1)
            if sc < 1 then
                local scaled = RenderImage:scaleBlitBuffer(img, math.floor(iw * sc), math.floor(ih * sc))
                free(); img = scaled; iw, ih = img:getWidth(), img:getHeight()
            end
            bb:blitFrom(img, x + math.floor((w - iw) / 2), y + math.floor((IH - ih) / 2), 0, 0, iw, ih)
        else K.drawText(bb, "Tap New artwork", 36, x, y, w, IH, K.GRAY) end
        if art then
            K.drawWrapped(bb, art.title or "", 32, x + 10, y + IH + 10, w - 20, K.BLACK, true, 1.2)
            K.drawWrapped(bb, (art.artist_display or ""):gsub("\n", ", ") .. "  ·  " .. (art.date_display or ""), 24, x + 10, y + IH + 100, w - 20, K.DARK, false, 1.2)
        end
    end
    G = K.game{ title = "Museum Art", color = K.C.brown, paint = paint, on_close = on_close, on_exit = free, rows = {
        { { text = "New artwork", bg = K.C.lbrown, callback = function() load() end },
          { text = "Search…", callback = function() K.input("Search artworks", "e.g. Monet, cats, Japan", function(t) load(t) end) end },
          { text = "Details", callback = function() if art then K.viewer(art.title or "", string.format("%s\n\n%s\n%s\n%s", art.artist_display or "", art.date_display or "", art.medium_display or "", art.place_of_origin or ""), { font_size = 28 }) end end } } } }
    G.set("Cleveland Museum of Art · CC0 open access"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_museumart", is_doc_only = false }
