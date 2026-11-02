-- HN Search: Search all of Hacker News: stories and comments (Algolia)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.hnsearch = function(on_close)
    local K = require("ktkit")
    local function run(q, tags, sort)
        K.work("Searching…", function()
            return K.getJSON("https://hn.algolia.com/api/v1/" .. (sort or "search") .. "?hitsPerPage=40&tags=" .. tags .. "&query=" .. K.urlencode(q))
        end, function(d)
            if not d or not d.hits or #d.hits == 0 then K.info("Nothing found") return end
            local its = {}
            for _, h in ipairs(d.hits) do
                local title = h.title or h.story_title or "(comment)"
                its[#its + 1] = { text = title, mandatory = (h.points and (h.points .. "▲ ") or "") .. (h.created_at or ""):sub(1, 10), callback = function()
                    local body = h.comment_text and K.strip(h.comment_text) or (h.story_text and K.strip(h.story_text) or "")
                    K.viewer(title, string.format("by %s · %s · %s comments\n\n%s\n\n%s", h.author or "?", (h.created_at or ""):sub(1, 10), tostring(h.num_comments or 0), body, h.url or ""),
                        { buttons = {{ { text = "Open link", callback = function() K.web(h.url or ("https://news.ycombinator.com/item?id=" .. (h.objectID or ""))) end },
                            { text = "Discussion", callback = function() K.web("https://news.ycombinator.com/item?id=" .. (h.story_id or h.objectID or "")) end } }} })
                end }
            end
            K.menu{ title = "HN: " .. q, items = its, multiline = true, max_lines = 2 }
        end)
    end
    K.menu{ title = "HN Search", on_close = on_close, items = {
        { text = "Search stories (by relevance)…", callback = function() K.input("Search stories", "", function(t) run(t, "story") end) end },
        { text = "Search stories (newest first)…", callback = function() K.input("Search stories", "", function(t) run(t, "story", "search_by_date") end) end },
        { text = "Search comments…", callback = function() K.input("Search comments", "", function(t) run(t, "comment") end) end },
        { text = "Ask HN (latest)", callback = function() run("", "ask_hn", "search_by_date") end },
        { text = "Show HN (latest)", callback = function() run("", "show_hn", "search_by_date") end },
        { text = "Front page now", callback = function() run("", "front_page") end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_hnsearch", is_doc_only = false }
