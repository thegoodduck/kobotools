-- Tech News: Ars Technica, The Verge, Slashdot, The Register, Wired and more
return function(on_close)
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
