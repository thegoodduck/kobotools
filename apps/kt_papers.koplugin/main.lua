-- Research Papers: Search 150 million scholarly articles (Crossref) and open them by DOI in Lite Web
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.papers = function(on_close)
    local K = require("ktkit")
    local st = K.settings("papers")
    local m
    local search
    local function authors(it)
        local a = {}
        for i, p in ipairs(it.author or {}) do if i > 6 then a[#a + 1] = "et al."; break end a[#a + 1] = ((p.given or "") .. " " .. (p.family or p.name or "")):gsub("^%s+", "") end
        return table.concat(a, ", ")
    end
    local function year(it)
        local d = it.published or it["published-print"] or it["published-online"] or it.issued
        local y = d and d["date-parts"] and d["date-parts"][1] and d["date-parts"][1][1]
        return y and tostring(y) or ""
    end
    search = function(q, sort)
        st:saveSetting("q", q); st:flush()
        K.work("Searching Crossref…", function()
            return K.getJSON("https://api.crossref.org/works?rows=40&select=title,author,published,issued,container-title,DOI,type,is-referenced-by-count,abstract&query=" .. K.urlencode(q) .. (sort and ("&sort=" .. sort .. "&order=desc") or ""))
        end, function(d)
            local items = { { text = "⌕ New search…", callback = function() K.input("Search papers", "topic, title or author", function(t) if t ~= "" then search(t) end end, q) end },
                { text = "↕ Most cited first", callback = function() search(q, "is-referenced-by-count") end }, { text = "↕ Newest first", callback = function() search(q, "published") end } }
            for _, it in ipairs(d and d.message and d.message.items or {}) do
                local title = K.strip(it.title and it.title[1] or "(untitled)")
                items[#items + 1] = { text = title:sub(1, 80), mandatory = year(it), callback = function()
                    local txt = title .. "\n\n" .. authors(it) .. "\n\n" .. ((it["container-title"] and it["container-title"][1]) or "") .. " " .. year(it) ..
                        "\nCited by " .. tostring(it["is-referenced-by-count"] or 0) .. "\nDOI: " .. tostring(it.DOI) .. (it.abstract and ("\n\n" .. K.strip(it.abstract)) or "")
                    K.choose(title:sub(1, 60), { "Read details", "Open in Lite Web (doi.org)" }, function(i)
                        if i == 1 then K.viewer("Paper", txt, { font_size = 26 }) else K.web("https://doi.org/" .. tostring(it.DOI)) end
                    end)
                end }
            end
            if #items == 3 then items[#items + 1] = { text = "No results" } end
            K.refill(m, "Papers: " .. q, items)
        end)
    end
    m = K.menu{ title = "Research Papers", items = { { text = "Loading…" } }, on_close = on_close }
    search(st:readSetting("q", "e-ink display"))
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_papers", is_doc_only = false }
