-- Countries: Every country: capital, region, area, languages, currency, borders (offline after first load)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.countries = function(on_close)
    local K = require("ktkit")
    local lfs = require("libs/libkoreader-lfs")
    local cachef = K.dataDir("countries") .. "/countries.json"
    local cache
    local top = K.menu{ title = "Countries", items = { { text = "Loading…" } }, on_close = on_close }
    local byCode = {}
    local function show(list, title)
        local items = {}
        for _, c in ipairs(list) do
            items[#items + 1] = { text = c.name.common, mandatory = c.region, callback = function()
                local langs, curs, bord = {}, {}, {}
                for _, l in pairs(c.languages or {}) do langs[#langs + 1] = l end
                for code, cu in pairs(c.currencies or {}) do curs[#curs + 1] = (cu.name or code) .. " (" .. (cu.symbol or code) .. ")" end
                for _, b in ipairs(c.borders or {}) do bord[#bord + 1] = byCode[b] or b end
                K.viewer(c.name.common, string.format("Official: %s\nCapital: %s\nRegion: %s / %s\nArea: %s km²\nLanguages: %s\nCurrency: %s\nCalling code: %s%s\nTop-level domain: %s\nLandlocked: %s\nBorders: %s\nPeople: %s",
                    c.name.official or "", table.concat(c.capital or {}, ", "), c.region or "", c.subregion or "", K.fmt(tonumber(c.area) or 0, 0),
                    table.concat(langs, ", "), table.concat(curs, ", "), c.idd and c.idd.root or "", c.idd and c.idd.suffixes and #c.idd.suffixes == 1 and c.idd.suffixes[1] or "",
                    table.concat(c.tld or {}, " "), c.landlocked and "yes" or "no", #bord > 0 and table.concat(bord, ", ") or "none",
                    c.demonyms and c.demonyms.eng and c.demonyms.eng.m or ""), { font_size = 28 })
            end }
        end
        K.menu{ title = title, items = items }
    end
    local function ready(data)
        table.sort(data, function(a, b) return a.name.common < b.name.common end)
        cache = data
        local regions = {}
        for _, c in ipairs(data) do regions[c.region or "?"] = true; byCode[c.cca3 or ""] = c.name.common end
        local items = { { text = "All countries (" .. #data .. ")", callback = function() show(cache, "All countries") end },
            { text = "Biggest by area", callback = function() local t = K.copy(cache); table.sort(t, function(a, b) return (tonumber(a.area) or 0) > (tonumber(b.area) or 0) end) show(t, "By area") end },
            { text = "Search…", callback = function() K.input("Country", "", function(q) local t = {} for _, c in ipairs(cache) do if c.name.common:lower():find(q:lower(), 1, true) then t[#t + 1] = c end end show(t, "Search: " .. q) end) end } }
        local rl = {} for r in pairs(regions) do rl[#rl + 1] = r end
        table.sort(rl)
        for _, r in ipairs(rl) do items[#items + 1] = { text = r, callback = function() local t = {} for _, c in ipairs(cache) do if c.region == r then t[#t + 1] = c end end show(t, r) end } end
        K.refill(top, "Countries", items)
    end
    local function decode(body)
        local ok, d = pcall(function() return require("json").decode(body) end)
        if ok and type(d) == "table" and #d > 100 then return d end
    end
    local f = io.open(cachef, "rb")
    local body = f and f:read("*a")
    if f then f:close() end
    local data = body and decode(body)
    if data then ready(data) else
        local function load()
            K.work("Downloading country data (1.4 MB, once)…", function()
                local b, err = K.fetch("https://raw.githubusercontent.com/mledoze/countries/master/countries.json")
                if not b then return nil, err end
                local d = decode(b)
                if d then local o = io.open(cachef, "wb"); if o then o:write(b); o:close() end end
                return d, "bad data"
            end, function(d, err)
                if d then ready(d) else K.info("Could not load: " .. tostring(err)); K.refill(top, "Countries", { { text = "Retry", callback = load } }) end
            end)
        end
        load()
    end
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_countries", is_doc_only = false }
