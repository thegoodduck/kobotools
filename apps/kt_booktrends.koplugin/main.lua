-- Trending Books: What the world is reading on Open Library today, this week and this month — with colour covers
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.booktrends = function(on_close)
    local K = require("ktkit")
    local function show(period)
        K.work("Loading trending books…", function() return K.getJSON("https://openlibrary.org/trending/" .. period .. ".json?limit=40") end, function(d)
            local works = d and d.works or {}
            local sources = {}
            for i, wk in ipairs(works) do
                if wk.cover_i then
                    sources[#sources + 1] = { i .. ". " .. (wk.title or "?"):sub(1, 40), get = function()
                        return "https://covers.openlibrary.org/b/id/" .. wk.cover_i .. "-L.jpg", string.format("#%d %s — %s%s", i, wk.title or "?", wk.author_name and wk.author_name[1] or "unknown", wk.first_publish_year and (" (" .. wk.first_publish_year .. ")") or "")
                    end }
                end
            end
            if #sources == 0 then K.info("Could not load trending books.") return end
            K.imageViewer{ title = "Trending " .. period, color = K.C.brown, bg = K.WHITE, on_close = function() end, sources = sources }
        end)
    end
    K.menu{ title = "Trending Books", on_close = on_close, items = {
        { text = "Today", callback = function() show("daily") end }, { text = "This week", callback = function() show("weekly") end },
        { text = "This month", callback = function() show("monthly") end }, { text = "This year", callback = function() show("yearly") end },
        { text = "All time", callback = function() show("forever") end } } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_booktrends", is_doc_only = false }
