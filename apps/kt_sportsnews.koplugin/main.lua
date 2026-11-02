-- Sports News: Football, F1, tennis and more from BBC Sport and ESPN
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.sportsnews = function(on_close)
    local K = require("ktkit")
    K.feedApp("Sports News", {
        { "BBC Sport", "https://feeds.bbci.co.uk/sport/rss.xml" },
        { "BBC Football", "https://feeds.bbci.co.uk/sport/football/rss.xml" },
        { "BBC Formula 1", "https://feeds.bbci.co.uk/sport/formula1/rss.xml" },
        { "BBC Tennis", "https://feeds.bbci.co.uk/sport/tennis/rss.xml" },
        { "ESPN", "https://www.espn.com/espn/rss/news" },
        { "ESPN NBA", "https://www.espn.com/espn/rss/nba/news" },
    }, on_close)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_sportsnews", is_doc_only = false }
