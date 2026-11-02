-- Business News: Markets and economy headlines from BBC, CNBC, Guardian
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.businessnews = function(on_close)
    local K = require("ktkit")
    K.feedApp("Business News", {
        { "BBC Business", "https://feeds.bbci.co.uk/news/business/rss.xml" },
        { "CNBC Top News", "https://www.cnbc.com/id/100003114/device/rss/rss.html" },
        { "Guardian Business", "https://www.theguardian.com/uk/business/rss" },
        { "MarketWatch", "https://feeds.content.dowjones.io/public/rss/mw_topstories" },
        { "Economist Finance", "https://www.economist.com/finance-and-economics/rss.xml" },
    }, on_close)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_businessnews", is_doc_only = false }
