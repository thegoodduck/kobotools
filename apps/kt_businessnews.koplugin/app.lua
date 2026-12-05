-- Business News: Markets and economy headlines from BBC, CNBC, Guardian
return function(on_close)
    local K = require("ktkit")
    K.feedApp("Business News", {
        { "BBC Business", "https://feeds.bbci.co.uk/news/business/rss.xml" },
        { "CNBC Top News", "https://www.cnbc.com/id/100003114/device/rss/rss.html" },
        { "Guardian Business", "https://www.theguardian.com/uk/business/rss" },
        { "MarketWatch", "https://feeds.content.dowjones.io/public/rss/mw_topstories" },
        { "Economist Finance", "https://www.economist.com/finance-and-economics/rss.xml" },
    }, on_close)
end
