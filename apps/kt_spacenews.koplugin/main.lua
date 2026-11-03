-- Space News: Latest spaceflight and astronomy news from many outlets (Spaceflight News API); read in Lite Web
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.spacenews = function(on_close)
    local K = require("ktkit")
    local m
    local load
    local offset = 0
    load = function()
        K.work("Loading space news…", function() return K.getJSON("https://api.spaceflightnewsapi.net/v4/articles/?limit=30&offset=" .. offset) end, function(d)
            local items = {}
            if offset > 0 then items[#items + 1] = { text = "◀ Newer", callback = function() offset = math.max(0, offset - 30); load() end } end
            for _, a in ipairs(d and d.results or {}) do
                items[#items + 1] = { text = a.title or "?", mandatory = (a.news_site or ""):sub(1, 18), callback = function()
                    K.choose((a.title or ""):sub(1, 60), { "Summary", "Open article in Lite Web" }, function(i)
                        if i == 1 then K.viewer(a.title or "", (a.news_site or "") .. " · " .. (a.published_at or ""):sub(1, 10) .. "\n\n" .. (a.summary or ""), { font_size = 28 }) else K.web(a.url) end
                    end)
                end }
            end
            items[#items + 1] = { text = "Older ▶", callback = function() offset = offset + 30; load() end }
            K.refill(m, "Space News", items)
        end)
    end
    m = K.menu{ title = "Space News", items = { { text = "Loading…" } }, on_close = on_close }
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_spacenews", is_doc_only = false }
