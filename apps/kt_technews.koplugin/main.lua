-- Tech News: Ars Technica, The Verge, Slashdot, The Register, Wired and more
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.technews = function(on_close)
    local K = require("ktkit")
    K.feedApp("Tech News", {
        { "Ars Technica", "https://feeds.arstechnica.com/arstechnica/index" },
        { "The Verge", "https://www.theverge.com/rss/index.xml" },
        { "Slashdot", "https://rss.slashdot.org/Slashdot/slashdotMain" },
        { "The Register", "https://www.theregister.com/headlines.atom" },
        { "Wired", "https://www.wired.com/feed/rss" },
        { "TechCrunch", "https://techcrunch.com/feed/" },
        { "LWN.net", "https://lwn.net/headlines/rss" },
    }, on_close)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_technews", is_doc_only = false }
