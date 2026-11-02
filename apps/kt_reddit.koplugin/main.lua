-- Reddit Reader: Read subreddits via RSS; add your own
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.reddit = function(on_close)
    local K = require("ktkit")
    local st = K.settings("reddit")
    local subs = st:readSetting("subs") or { "worldnews", "books", "kobo", "ereader", "science", "AskHistorians", "todayilearned" }
    local m
    local build
    build = function()
        local items = {}
        for i, s in ipairs(subs) do
            items[#items + 1] = { text = "r/" .. s, callback = function()
                K.work("Loading r/" .. s .. "…", function()
                    local body, err = K.fetch("https://www.reddit.com/r/" .. s .. "/.rss", { ["User-Agent"] = "kobotools:reader:2.0 (by e-reader)" })
                    if not body then return nil, err end
                    return K.parseFeed(body)
                end, function(list, err)
                    if not list then K.info("Could not load: " .. tostring(err)) return end
                    local its = {}
                    for _, it in ipairs(list) do its[#its + 1] = { text = it.title, callback = function()
                        K.viewer(it.title, (it.desc ~= "" and it.desc or "") .. "\n\n" .. it.link, { buttons = {{ { text = "Open in Lite Web", callback = function() K.web(it.link:gsub("www%.reddit", "old.reddit")) end } }} })
                    end } end
                    K.menu{ title = "r/" .. s, items = its, multiline = true, max_lines = 3 }
                end)
            end, hold_callback = function() K.confirm("Remove r/" .. s .. "?", function() table.remove(subs, i); st:saveSetting("subs", subs); st:flush(); build() end) end }
        end
        items[#items + 1] = { text = "＋ Add subreddit", callback = function() K.input("Subreddit name", "e.g. history", function(t)
            t = t:gsub("^/?r/", ""):gsub("%s", ""); if t ~= "" then subs[#subs + 1] = t; st:saveSetting("subs", subs); st:flush(); build() end end) end }
        if m then K.refill(m, "Reddit (hold = remove)", items) else m = K.menu{ title = "Reddit (hold = remove)", items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_reddit", is_doc_only = false }
