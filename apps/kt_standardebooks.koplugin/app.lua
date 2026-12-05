-- Standard Ebooks: New public-domain releases from Standard Ebooks; open to download
return function(on_close)
    local K = require("ktkit")
    K.feedApp("Standard Ebooks", {
        { "New releases", "https://standardebooks.org/feeds/atom/new-releases" },
    }, on_close)
end
