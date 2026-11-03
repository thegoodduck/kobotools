-- Breweries: Find breweries, brewpubs and taprooms in any city worldwide (Open Brewery DB)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.breweries = function(on_close)
    local K = require("ktkit")
    local st = K.settings("breweries")
    local m = K.menu{ title = "Breweries", items = { { text = "Loading…" } }, on_close = on_close }
    local search
    local TYPE = { micro = "Microbrewery", nano = "Nanobrewery", regional = "Regional brewery", brewpub = "Brewpub", large = "Large brewery", planning = "In planning", contract = "Contract brewer", proprietor = "Proprietor", closed = "Closed", taproom = "Taproom", bar = "Bar", location = "Location" }
    search = function(city)
        st:saveSetting("city", city); st:flush()
        K.work("Searching " .. city .. "…", function() return K.getJSON("https://api.openbrewerydb.org/v1/breweries?per_page=50&by_city=" .. K.urlencode(city)) end, function(d)
            local items = { { text = "⌕ Search another city…", callback = function() K.input("City", "e.g. Portland, Dublin, Toronto", function(t) if t ~= "" then search(t) end end, city) end } }
            for _, b in ipairs(d or {}) do
                items[#items + 1] = { text = b.name or "?", mandatory = TYPE[b.brewery_type] or b.brewery_type, callback = function()
                    local lines = { b.name or "" , "", TYPE[b.brewery_type] or (b.brewery_type or "") }
                    local addr = table.concat({ b.address_1 or b.street or "", b.city or "", b.state_province or b.state or "", b.postal_code or "", b.country or "" }, ", "):gsub("^[, ]+", ""):gsub(", ,", ",")
                    lines[#lines + 1] = addr
                    if b.phone then lines[#lines + 1] = "Phone: " .. b.phone end
                    if b.website_url then lines[#lines + 1] = "Web: " .. b.website_url end
                    if b.latitude then lines[#lines + 1] = string.format("Location: %.4f, %.4f", tonumber(b.latitude) or 0, tonumber(b.longitude) or 0) end
                    K.viewer(b.name or "Brewery", table.concat(lines, "\n"), { font_size = 28 })
                end }
            end
            if #items == 1 then items[#items + 1] = { text = "No breweries found in " .. city } end
            K.refill(m, "Breweries · " .. city .. " (" .. (#items - 1) .. ")", items)
        end)
    end
    search(st:readSetting("city", "Portland"))
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_breweries", is_doc_only = false }
