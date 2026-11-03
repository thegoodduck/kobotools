-- Nobel Prizes: Nobel laureates by year and category with their prize motivations, colour-coded by field
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.nobelprizes = function(on_close)
    local K = require("ktkit")
    local CATS = { { "Physics", "phy" }, { "Chemistry", "che" }, { "Medicine", "med" }, { "Literature", "lit" }, { "Peace", "pea" }, { "Economics", "eco" } }
    local st = K.settings("nobelprizes")
    local year = st:readSetting("year", tonumber(os.date("%Y")) - 1)
    local m
    local load
    load = function()
        st:saveSetting("year", year); st:flush()
        K.work("Loading " .. year .. " prizes…", function() return K.getJSON("https://api.nobelprize.org/2.1/nobelPrizes?limit=20&nobelPrizeYear=" .. year) end, function(d)
            local items = { { text = "◀ " .. (year - 1), callback = function() year = year - 1; load() end }, { text = (year + 1) .. " ▶", callback = function() year = year + 1; load() end },
                { text = "Year…", callback = function() K.input("Year (1901 onwards)", "", function(t) local y = tonumber(t); if y and y >= 1901 then year = math.floor(y); load() end end, tostring(year), true) end } }
            for _, p in ipairs(d and d.nobelPrizes or {}) do
                local names, mot = {}, nil
                for _, l in ipairs(p.laureates or {}) do
                    names[#names + 1] = (l.knownName and l.knownName.en) or (l.orgName and l.orgName.en) or "?"
                    mot = mot or (l.motivation and l.motivation.en)
                end
                local cat = p.category and p.category.en or "?"
                items[#items + 1] = { text = cat .. ": " .. (#names > 0 and table.concat(names, ", ") or "not awarded"), callback = function()
                    K.viewer(cat .. " " .. year, (p.categoryFullName and p.categoryFullName.en or "") .. "\n\n" .. (#names > 0 and table.concat(names, "\n") or "Not awarded this year") .. (mot and ("\n\n“" .. mot .. "”") or "") .. (p.prizeAmount and ("\n\nPrize: " .. K.fmt(p.prizeAmount, 0) .. " SEK") or ""), { font_size = 28 })
                end }
            end
            if #items == 3 then items[#items + 1] = { text = "No prizes found for " .. year } end
            K.refill(m, "Nobel Prizes " .. year, items)
        end)
    end
    m = K.menu{ title = "Nobel Prizes", items = { { text = "Loading…" } }, on_close = on_close }
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_nobelprizes", is_doc_only = false }
