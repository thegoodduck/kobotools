-- Standard Ebooks: New public-domain releases from Standard Ebooks; open to download
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.standardebooks = function(on_close)
    local K = require("ktkit")
    K.feedApp("Standard Ebooks", {
        { "New releases", "https://standardebooks.org/feeds/atom/new-releases" },
    }, on_close)
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_standardebooks", is_doc_only = false }
