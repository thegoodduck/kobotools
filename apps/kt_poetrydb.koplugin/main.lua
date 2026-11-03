-- PoetryDB: Thousands of classic poems online: random, by author or by title
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.poetrydb = function(on_close)
    local K = require("ktkit")
    local function showPoem(p) K.viewer(p.title or "Poem", (p.author and ("by " .. p.author .. "\n\n") or "") .. table.concat(p.lines or {}, "\n"), { font_size = 28 }) end
    local function list(url, title)
        K.work("Loading…", function() return K.getJSON(url) end, function(d)
            if not d or #d == 0 then K.info("Nothing found") return end
            if #d == 1 and d[1].lines then showPoem(d[1]) return end
            local its = {}
            for _, p in ipairs(d) do its[#its + 1] = { text = p.title or "?", mandatory = p.author, callback = function()
                if p.lines then showPoem(p) else list("https://poetrydb.org/title/" .. K.urlencode(p.title) .. ":abs", p.title) end end } end
            K.menu{ title = title, items = its }
        end)
    end
    K.menu{ title = "PoetryDB", on_close = on_close, items = {
        { text = "Random poem", callback = function() list("https://poetrydb.org/random/1", "Random") end },
        { text = "Five random poems", callback = function() list("https://poetrydb.org/random/5", "Random poems") end },
        { text = "By author…", callback = function() K.input("Poet", "e.g. Emily Dickinson", function(t) list("https://poetrydb.org/author/" .. K.urlencode(t) .. "/title,author", "Poems by " .. t) end) end },
        { text = "Search titles…", callback = function() K.input("Title words", "e.g. night", function(t) list("https://poetrydb.org/title/" .. K.urlencode(t) .. "/title,author", "Titles: " .. t) end) end },
        { text = "Browse poets", callback = function()
            K.work("Loading poets…", function() return K.getJSON("https://poetrydb.org/author") end, function(d)
                local its = {}
                for _, a in ipairs(d and d.authors or {}) do its[#its + 1] = { text = a, callback = function() list("https://poetrydb.org/author/" .. K.urlencode(a) .. "/title,author", a) end } end
                K.menu{ title = "Poets", items = its }
            end) end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_poetrydb", is_doc_only = false }
