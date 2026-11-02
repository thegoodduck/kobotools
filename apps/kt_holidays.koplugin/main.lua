-- Public Holidays: Public holidays for 100+ countries and any year (Nager.Date)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.holidays = function(on_close)
    local K = require("ktkit")
    local st = K.settings("holidays")
    local cc = st:readSetting("cc", "US")
    local year = tonumber(os.date("%Y"))
    local m = K.menu{ title = "Public Holidays", items = { { text = "Loading…" } }, on_close = on_close }
    local load
    load = function()
        K.work("Loading holidays…", function() return K.getJSON(string.format("https://date.nager.at/api/v3/PublicHolidays/%d/%s", year, cc)) end, function(data, err)
            local items = {
                { text = "Country: " .. cc .. "   Year: " .. year, callback = function()
                    K.work("Loading countries…", function() return K.getJSON("https://date.nager.at/api/v3/AvailableCountries") end, function(list)
                        if not list then return end
                        local its = {}
                        for _, c in ipairs(list) do its[#its + 1] = { text = c.name, mandatory = c.countryCode, callback = function() cc = c.countryCode; st:saveSetting("cc", cc); st:flush(); load() end } end
                        K.menu{ title = "Choose country", items = its }
                    end) end },
                { text = "◀ " .. (year - 1) .. "      " .. (year + 1) .. " ▶", callback = function() K.choose("Year", { tostring(year - 1), tostring(year + 1) }, function(i) year = year + (i == 1 and -1 or 1); load() end) end },
            }
            if not data then items[#items + 1] = { text = "Could not load: " .. tostring(err) .. " (tap to retry)", callback = load }
            else
                local today = K.dayNum(K.today())
                for _, h in ipairs(data) do
                    local d = K.dayNum(h.date) - today
                    items[#items + 1] = { text = h.localName .. (h.localName ~= h.name and (" (" .. h.name .. ")") or ""), mandatory = os.date("%a %d %b", K.dayNum(h.date) * 86400 + 43200) .. (d >= 0 and d < 60 and ("  in " .. d .. "d") or "") }
                end
            end
            K.refill(m, "Holidays " .. cc .. " " .. year, items)
        end)
    end
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_holidays", is_doc_only = false }
