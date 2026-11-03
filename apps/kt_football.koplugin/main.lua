-- Football Scores: Recent results and upcoming fixtures for top football leagues (TheSportsDB)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.football = function(on_close)
    local K = require("ktkit")
    local LEAGUES = { { "Premier League", 4328 }, { "La Liga", 4335 }, { "Bundesliga", 4331 }, { "Serie A", 4332 }, { "Ligue 1", 4334 }, { "Eredivisie", 4337 }, { "MLS", 4346 }, { "Champions League", 4480 } }
    local function list(id, name, kind)
        K.work("Loading " .. name .. "…", function() return K.getJSON("https://www.thesportsdb.com/api/v1/json/123/" .. kind .. "league.php?id=" .. id) end, function(d)
            local its = {}
            for _, e in ipairs(d and d.events or {}) do
                local score = (e.intHomeScore and e.intAwayScore) and (e.intHomeScore .. " – " .. e.intAwayScore) or "vs"
                its[#its + 1] = { text = (e.strHomeTeam or "?") .. "  " .. score .. "  " .. (e.strAwayTeam or "?"), mandatory = (e.dateEvent or ""):sub(6) .. " " .. (e.strTime or ""):sub(1, 5),
                    callback = function() K.viewer(e.strEvent or "", string.format("%s %s\nVenue: %s\nRound %s\n\n%s", e.dateEvent or "", e.strTime or "", e.strVenue or "?", e.intRound or "?", e.strResult or ""), { font_size = 28 }) end }
            end
            if #its == 0 then its[1] = { text = "No matches listed" } end
            K.menu{ title = name .. (kind == "eventspast" and " · results" or " · fixtures"), items = its }
        end)
    end
    local items = {}
    for _, l in ipairs(LEAGUES) do
        items[#items + 1] = { text = l[1], callback = function() K.choose(l[1], { "Latest results", "Next fixtures" }, function(i) list(l[2], l[1], i == 1 and "eventspast" or "eventsnext") end) end }
    end
    K.menu{ title = "Football Scores", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_football", is_doc_only = false }
