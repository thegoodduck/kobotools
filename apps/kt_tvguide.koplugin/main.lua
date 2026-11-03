-- TV Guide: Tonight's TV schedule by country and show search with summaries (TVmaze)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.tvguide = function(on_close)
    local K = require("ktkit")
    local st = K.settings("tvguide")
    local cc = st:readSetting("cc", "US")
    local function show(s)
        K.viewer(s.name or "?", string.format("%s\n%s · %s · rating %s\nPremiered %s\n\n%s", table.concat(s.genres or {}, ", "), s.network and s.network.name or (s.webChannel and s.webChannel.name or ""),
            s.status or "", s.rating and s.rating.average and tostring(s.rating.average) or "—", s.premiered or "?", K.strip(s.summary or "")), { font_size = 26 })
    end
    local function schedule()
        K.work("Loading schedule…", function() return K.getJSON("https://api.tvmaze.com/schedule?country=" .. cc .. "&date=" .. K.today()) end, function(d)
            if not d then K.info("Could not load") return end
            table.sort(d, function(a, b) return (a.airtime or "") < (b.airtime or "") end)
            local its = {}
            for _, e in ipairs(d) do
                local s = e.show or {}
                if (e.airtime or "") >= "17:00" then
                    its[#its + 1] = { text = (e.airtime or "") .. "  " .. (s.name or "?"), mandatory = s.network and s.network.name or "", callback = function() show(s) end }
                end
            end
            if #its == 0 then its[1] = { text = "No evening listings" } end
            K.menu{ title = "Tonight on TV (" .. cc .. ")", items = its }
        end)
    end
    K.menu{ title = "TV Guide", on_close = on_close, items = {
        { text = "Tonight's schedule", callback = schedule },
        { text = "Country: " .. cc .. " (change)", callback = function() K.choose("Country", { "US", "GB", "CA", "AU", "DE", "FR", "NL", "SE", "NO", "DK", "FI", "IE", "NZ", "JP" }, function(_, c) cc = c; st:saveSetting("cc", c); st:flush(); schedule() end) end },
        { text = "Search shows…", callback = function() K.input("Show title", "", function(q)
            K.work("Searching…", function() return K.getJSON("https://api.tvmaze.com/search/shows?q=" .. K.urlencode(q)) end, function(d)
                local its = {}
                for _, r in ipairs(d or {}) do local s = r.show; its[#its + 1] = { text = s.name, mandatory = s.premiered and s.premiered:sub(1, 4) or "", callback = function() show(s) end } end
                if #its == 0 then its[1] = { text = "Nothing found" } end
                K.menu{ title = "Shows: " .. q, items = its }
            end) end) end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_tvguide", is_doc_only = false }
