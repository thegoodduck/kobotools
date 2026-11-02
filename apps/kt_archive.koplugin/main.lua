-- Internet Archive: Search books and texts on archive.org and read them in Lite Web
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.archive = function(on_close)
    local K = require("ktkit")
    local function search(q, mediatype)
        K.work("Searching archive.org…", function()
            return K.getJSON("https://archive.org/advancedsearch.php?q=" .. K.urlencode(q .. (mediatype and (" AND mediatype:" .. mediatype) or "")) ..
                "&fl%5B%5D=identifier&fl%5B%5D=title&fl%5B%5D=creator&fl%5B%5D=year&fl%5B%5D=downloads&sort%5B%5D=downloads+desc&rows=50&output=json")
        end, function(d)
            local docs = d and d.response and d.response.docs
            if not docs or #docs == 0 then K.info("Nothing found") return end
            local its = {}
            for _, x in ipairs(docs) do
                local cr = type(x.creator) == "table" and x.creator[1] or x.creator
                its[#its + 1] = { text = (type(x.title) == "table" and x.title[1] or x.title or x.identifier) .. (cr and (" — " .. cr) or ""), mandatory = x.year and tostring(x.year) or nil, callback = function()
                    K.choose(x.identifier, { "Item page (Lite Web)", "Full text (if available)" }, function(i)
                        if i == 1 then K.web("https://archive.org/details/" .. x.identifier)
                        else K.web("https://archive.org/stream/" .. x.identifier .. "/" .. x.identifier .. "_djvu.txt") end
                    end)
                end }
            end
            K.menu{ title = "archive.org: " .. q, items = its, multiline = true, max_lines = 2 }
        end)
    end
    K.menu{ title = "Internet Archive", on_close = on_close, items = {
        { text = "Search texts & books…", callback = function() K.input("Search", "title, author, subject", function(t) search(t, "texts") end) end },
        { text = "Search everything…", callback = function() K.input("Search", "", function(t) search(t) end) end },
        { text = "Most downloaded classics", callback = function() search("collection:gutenberg", "texts") end },
        { text = "Old-time radio scripts", callback = function() search("subject:\"radio scripts\"", "texts") end },
        { text = "Pulp magazines", callback = function() search("collection:pulpmagazinearchive", "texts") end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_archive", is_doc_only = false }
