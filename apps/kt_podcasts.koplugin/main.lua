-- Podcast Notes: Read episode show notes of popular podcasts (text only)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.podcasts = function(on_close)
    local K = require("ktkit")
    local st = K.settings("podcasts")
    local feeds = st:readSetting("feeds") or {
        { "99% Invisible", "https://feeds.simplecast.com/BqbsxVfO" }, { "Radiolab", "https://feeds.simplecast.com/EmVW7VGp" },
        { "In Our Time (BBC)", "https://podcasts.files.bbci.co.uk/b006qykl.rss" }, { "The Daily (NYT)", "https://feeds.simplecast.com/54nAGcIl" },
        { "Hidden Brain", "https://feeds.simplecast.com/kwWc0lhf" }, { "Planet Money", "https://feeds.npr.org/510289/podcast.xml" },
    }
    K.feedApp("Podcast Notes", feeds, on_close)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_podcasts", is_doc_only = false }
