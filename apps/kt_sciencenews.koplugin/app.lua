-- Science News: ScienceDaily, Phys.org, NASA, Quanta and New Scientist headlines
return function(on_close)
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
