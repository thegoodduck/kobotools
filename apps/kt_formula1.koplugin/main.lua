-- Formula 1: Latest race results, driver and constructor standings and the season calendar
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.formula1 = function(on_close)
    local K = require("ktkit")
    local API = "https://api.jolpi.ca/ergast/f1/current"
    local function standings(kind)
        K.work("Loading…", function() return K.getJSON(API .. "/" .. kind .. "Standings.json") end, function(d)
            local tbl = d and d.MRData and d.MRData.StandingsTable and d.MRData.StandingsTable.StandingsLists and d.MRData.StandingsTable.StandingsLists[1]
            if not tbl then K.info("Could not load") return end
            local its = {}
            for _, s in ipairs(tbl.DriverStandings or tbl.ConstructorStandings or {}) do
                local name = s.Driver and (s.Driver.givenName .. " " .. s.Driver.familyName) or (s.Constructor and s.Constructor.name or "?")
                local team = s.Constructors and s.Constructors[1] and s.Constructors[1].name or ""
                its[#its + 1] = { text = s.position .. ". " .. name .. (team ~= "" and ("  (" .. team .. ")") or ""), mandatory = s.points .. " pts · " .. s.wins .. " wins" }
            end
            K.menu{ title = (kind == "driver" and "Drivers " or "Constructors ") .. (tbl.season or "") .. " after round " .. (tbl.round or "?"), items = its }
        end)
    end
    K.menu{ title = "Formula 1", on_close = on_close, items = {
        { text = "Last race results", callback = function()
            K.work("Loading…", function() return K.getJSON(API .. "/last/results.json") end, function(d)
                local race = d and d.MRData and d.MRData.RaceTable and d.MRData.RaceTable.Races and d.MRData.RaceTable.Races[1]
                if not race then K.info("Could not load") return end
                local its = {}
                for _, r in ipairs(race.Results or {}) do its[#its + 1] = { text = r.position .. ". " .. r.Driver.givenName .. " " .. r.Driver.familyName .. "  (" .. r.Constructor.name .. ")", mandatory = (r.Time and r.Time.time or r.status or "") .. "  +" .. r.points } end
                K.menu{ title = race.raceName .. " " .. race.date, items = its }
            end) end },
        { text = "Driver standings", callback = function() standings("driver") end },
        { text = "Constructor standings", callback = function() standings("constructor") end },
        { text = "Season calendar", callback = function()
            K.work("Loading…", function() return K.getJSON(API .. ".json") end, function(d)
                local races = d and d.MRData and d.MRData.RaceTable and d.MRData.RaceTable.Races or {}
                local its = {}
                for _, r in ipairs(races) do its[#its + 1] = { text = r.round .. ". " .. r.raceName, mandatory = r.date .. ((r.date < K.today()) and " ✓" or "") } end
                K.menu{ title = "Calendar", items = its }
            end) end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_formula1", is_doc_only = false }
