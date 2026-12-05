-- Blogs: Curated great blogs: Kottke, Daring Fireball, Seth Godin, Marginal Revolution…
return function(on_close)
    local K = require("ktkit")
    K.feedApp("Blogs", {
        { "Kottke", "https://feeds.kottke.org/main" },
        { "Daring Fireball", "https://daringfireball.net/feeds/main" },
        { "Seth Godin", "https://seths.blog/feed/" },
        { "Marginal Revolution", "https://marginalrevolution.com/feed" },
        { "Austin Kleon", "https://austinkleon.com/feed/" },
        { "Paul Graham essays", "http://www.aaronsw.com/2002/feeds/pgessays.rss" },
        { "Simon Willison", "https://simonwillison.net/atom/everything/" },
        { "XKCD what if", "https://what-if.xkcd.com/feed.atom" },
    }, on_close)
end
