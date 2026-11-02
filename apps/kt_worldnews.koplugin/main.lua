-- World News: Headlines from BBC, Al Jazeera, NPR, Guardian, DW and France 24
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.worldnews = function(on_close)
    local K = require("ktkit")
    K.feedApp("World News", {
        { "BBC World", "https://feeds.bbci.co.uk/news/world/rss.xml" },
        { "Al Jazeera", "https://www.aljazeera.com/xml/rss/all.xml" },
        { "NPR News", "https://feeds.npr.org/1001/rss.xml" },
        { "The Guardian World", "https://www.theguardian.com/world/rss" },
        { "DW", "https://rss.dw.com/rdf/rss-en-all" },
        { "France 24", "https://www.france24.com/en/rss" },
        { "UN News", "https://news.un.org/feed/subscribe/en/news/all/rss.xml" },
    }, on_close)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_worldnews", is_doc_only = false }
