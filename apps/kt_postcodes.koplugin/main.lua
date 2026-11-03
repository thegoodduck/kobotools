-- Postcodes: Look up places by postal or ZIP code in 60 countries, or find a town's codes (Zippopotam)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.postcodes = function(on_close)
    local K = require("ktkit")
    local st = K.settings("postcodes")
    local COUNTRIES = { { "United States", "us" }, { "Canada", "ca" }, { "United Kingdom", "gb" }, { "Germany", "de" }, { "France", "fr" }, { "Spain", "es" }, { "Italy", "it" },
        { "Netherlands", "nl" }, { "Belgium", "be" }, { "Switzerland", "ch" }, { "Austria", "at" }, { "Poland", "pl" }, { "Sweden", "se" }, { "Denmark", "dk" }, { "Norway", "no" },
        { "Finland", "fi" }, { "Portugal", "pt" }, { "Australia", "au" }, { "New Zealand", "nz" }, { "Japan", "jp" }, { "India", "in" }, { "Mexico", "mx" }, { "Brazil", "br" }, { "Argentina", "ar" }, { "South Africa", "za" } }
    local cc = st:readSetting("cc", 1)
    local m
    local hist = st:readSetting("hist") or {}
    local build
    local function show(title, d)
        if not d or not d.places then K.info("Nothing found.") return end
        local lines = {}
        for _, p in ipairs(d.places) do
            lines[#lines + 1] = string.format("%s%s\n   %s %s · %s, %s", p["place name"] or "", p["post code"] and (" — " .. p["post code"]) or "", p.state or "", p["state abbreviation"] and ("(" .. p["state abbreviation"] .. ")") or "", p.latitude or "", p.longitude or "")
        end
        K.viewer(title, (d.country or "") .. "\n\n" .. table.concat(lines, "\n\n"), { font_size = 26 })
    end
    local function lookup(code)
        local c = COUNTRIES[cc]
        K.work("Looking up " .. code .. "…", function() return K.getJSON("https://api.zippopotam.us/" .. c[2] .. "/" .. K.urlencode(code)) end, function(d)
            if d then table.insert(hist, 1, c[2]:upper() .. " " .. code); while #hist > 15 do table.remove(hist) end st:saveSetting("hist", hist); st:flush(); build() end
            show(c[1] .. " " .. code, d)
        end)
    end
    build = function()
        local c = COUNTRIES[cc]
        local items = {
            { text = "Country: " .. c[1], callback = function() local o = {} for i, x in ipairs(COUNTRIES) do o[i] = x[1] end K.choose("Country", o, function(i) cc = i; st:saveSetting("cc", i); st:flush(); build() end) end },
            { text = "⌕ Look up a postal code…", callback = function() K.input("Postal code in " .. c[1], c[2] == "gb" and "outward code, e.g. SW1A" or (c[2] == "ca" and "first 3, e.g. M5V" or "e.g. 90210"), function(t) if t ~= "" then lookup(t:gsub("%s+$", "")) end end) end },
            { text = "⌕ Find codes for a town (US: state + town)…", callback = function()
                K.form("Town search", { { "State / region code", c[2] == "us" and "ca" or "" }, { "Town", "" } }, function(v)
                    if v[2] == "" then return end
                    K.work("Searching…", function() return K.getJSON("https://api.zippopotam.us/" .. c[2] .. "/" .. K.urlencode(v[1]:lower()) .. "/" .. K.urlencode(v[2]:lower())) end, function(d) show(v[2], d) end)
                end)
            end },
        }
        for _, hh in ipairs(hist) do items[#items + 1] = { text = "↺ " .. hh, callback = function()
            local ccode, code = hh:match("^(%a+) (.+)$")
            for i, x in ipairs(COUNTRIES) do if x[2] == ccode:lower() then cc = i end end
            lookup(code)
        end } end
        if m then K.refill(m, "Postcodes", items) else m = K.menu{ title = "Postcodes", items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_postcodes", is_doc_only = false }
