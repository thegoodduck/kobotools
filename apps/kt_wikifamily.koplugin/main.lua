-- Wiki Sister Sites: Wikivoyage travel guides, Wikibooks, Wikiquote, Wikisource texts and Wiktionary — search and read in Lite Web
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wikifamily = function(on_close)
    local K = require("ktkit")
    local SITES = {
        { "Wikivoyage", "en.m.wikivoyage.org", "Free travel guides", { "Paris", "Kyoto", "Iceland", "Lisbon", "New York City", "Banff National Park", "Istanbul", "Mexico City" } },
        { "Wikibooks", "en.m.wikibooks.org", "Free textbooks and the Cookbook", { "Cookbook:Recipes", "Cookbook:Pancake", "Python Programming", "Chess", "Knots", "Calculus", "Gardening", "LaTeX" } },
        { "Wikiquote", "en.m.wikiquote.org", "Quotations by person and topic", { "Albert Einstein", "Maya Angelou", "Mark Twain", "Marcus Aurelius", "Friendship", "Courage", "Books", "Ursula K. Le Guin" } },
        { "Wikisource", "en.m.wikisource.org", "Public-domain texts and documents", { "The Raven (Poe)", "Declaration of Independence", "Sonnets (Shakespeare)", "Meditations", "The Art of War (Giles)", "Main Page" } },
        { "Wiktionary", "en.m.wiktionary.org", "Dictionary in every language", { "serendipity", "hygge", "saudade", "petrichor", "wanderlust", "ubuntu" } },
        { "Wikispecies", "species.m.wikimedia.org", "The directory of life", { "Panthera tigris", "Quercus robur", "Apis mellifera", "Homo sapiens" } },
        { "Wikinews", "en.m.wikinews.org", "Citizen journalism", { "Main Page" } },
    }
    local function open(site, page)
        K.web("https://" .. site[2] .. "/wiki/" .. K.urlencode(page:gsub(" ", "_")):gsub("%%3A", ":"):gsub("%%28", "("):gsub("%%29", ")"))
    end
    local function siteMenu(site)
        local items = { { text = "⌕ Search " .. site[1] .. "…", callback = function() K.input("Search " .. site[1], "", function(t) if t ~= "" then K.web("https://" .. site[2] .. "/w/index.php?search=" .. K.urlencode(t)) end end) end },
            { text = "↻ Random page", callback = function() K.web("https://" .. site[2] .. "/wiki/Special:Random") end } }
        for _, p in ipairs(site[4]) do items[#items + 1] = { text = p, callback = function() open(site, p) end } end
        K.menu{ title = site[1], items = items }
    end
    local items = {}
    for _, s in ipairs(SITES) do items[#items + 1] = { text = s[1], mandatory = s[3], callback = function() siteMenu(s) end } end
    K.menu{ title = "Wiki Sister Sites", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wikifamily", is_doc_only = false }
