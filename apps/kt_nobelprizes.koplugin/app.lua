-- Nobel Prizes: Nobel laureates by year and category with their prize motivations, colour-coded by field
return function(on_close)
    local K = require("ktkit")
    -- a number the user typed, read by K.num ("12,50", "1 234,50"); whole = a count, where "1,000" means 1000.
    -- Blank gives nil; text that can't be read gives nil, true after a message naming the field.
    local function typed(t, what, whole)
        t = tostring(t or "")
        if not t:find("%S") then return nil end
        if whole and t:find("^%s*[+-]?%d%d?%d?[,.]%d%d%d%s*$") then t = t:gsub("[,.]", "") end
        local n = K.num(t)
        if n and (not whole or n == math.floor(n)) then return n end
        K.info("“" .. what .. "” must be " .. (whole and "a whole number, like 12" or "a number, like 12.50 or 12,50") .. " (not “" .. t .. "”).", 6)
        return nil, true
    end
    local CATS = { { "Physics", "phy" }, { "Chemistry", "che" }, { "Medicine", "med" }, { "Literature", "lit" }, { "Peace", "pea" }, { "Economics", "eco" } }
    local st = K.settings("nobelprizes")
    local year = st:readSetting("year", tonumber(os.date("%Y")) - 1)
    local m
    local load
    load = function()
        st:saveSetting("year", year); st:flush()
        K.work("Loading " .. year .. " prizes…", function() return K.getJSON("https://api.nobelprize.org/2.1/nobelPrizes?limit=20&nobelPrizeYear=" .. year) end, function(d)
            local items = { { text = "◀ " .. (year - 1), callback = function() year = year - 1; load() end }, { text = (year + 1) .. " ▶", callback = function() year = year + 1; load() end },
                { text = "Year…", callback = function() K.input("Year (1901 onwards)", "", function(t) local y = typed(t, "Year", true); if y and y >= 1901 then year = math.floor(y); load() end end, tostring(year), true) end } }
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
