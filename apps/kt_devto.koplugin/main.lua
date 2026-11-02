-- DEV Community: Top programming articles from dev.to by tag
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.devto = function(on_close)
    local K = require("ktkit")
    local TAGS = { "top this week", "programming", "javascript", "python", "rust", "linux", "webdev", "ai", "career", "opensource" }
    local items = {}
    for _, t in ipairs(TAGS) do
        items[#items + 1] = { text = t, callback = function()
            local url = t == "top this week" and "https://dev.to/api/articles?per_page=30&top=7" or ("https://dev.to/api/articles?per_page=30&tag=" .. t)
            K.work("Loading…", function() return K.getJSON(url) end, function(data, err)
                if not data then K.info("Could not load: " .. tostring(err)) return end
                local list = {}
                for _, a in ipairs(data) do
                    list[#list + 1] = { text = a.title or "?", mandatory = "♥" .. (a.public_reactions_count or 0), callback = function()
                        K.viewer(a.title, string.format("by %s · %s · %d min read\n\n%s\n\n%s", a.user and a.user.name or "?", (a.readable_publish_date or ""), a.reading_time_minutes or 0, a.description or "", a.url or ""),
                            { buttons = {{ { text = "Read article", callback = function() K.web(a.url) end } }} })
                    end }
                end
                K.menu{ title = "dev.to · " .. t, items = list, multiline = true, max_lines = 2 }
            end)
        end }
    end
    K.menu{ title = "DEV Community", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_devto", is_doc_only = false }
