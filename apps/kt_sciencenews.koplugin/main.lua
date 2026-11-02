-- Science News: ScienceDaily, Phys.org, NASA, Quanta and New Scientist headlines
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sciencenews = function(on_close)
    local K = require("ktkit")
    K.feedApp("Science News", {
        { "ScienceDaily", "https://www.sciencedaily.com/rss/all.xml" },
        { "Phys.org", "https://phys.org/rss-feed/" },
        { "NASA", "https://www.nasa.gov/news-release/feed/" },
        { "Quanta Magazine", "https://www.quantamagazine.org/feed/" },
        { "New Scientist", "https://www.newscientist.com/feed/home/" },
        { "Nature News", "https://www.nature.com/nature.rss" },
    }, on_close)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sciencenews", is_doc_only = false }
