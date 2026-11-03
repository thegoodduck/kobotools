-- US Weather Alerts: Active National Weather Service warnings and watches by state
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.nwsalerts = function(on_close)
    local K = require("ktkit")
    local st = K.settings("nwsalerts")
    local state = st:readSetting("state", "CA")
    local STATES = { "AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "FL", "GA", "HI", "ID", "IL", "IN", "IA", "KS", "KY", "LA", "ME", "MD", "MA", "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY", "NC", "ND", "OH", "OK", "OR", "PA", "RI", "SC", "SD", "TN", "TX", "UT", "VT", "VA", "WA", "WV", "WI", "WY", "DC", "PR" }
    local m = K.menu{ title = "US Weather Alerts", items = { { text = "Loading…" } }, on_close = on_close }
    local load
    load = function()
        K.work("Loading alerts for " .. state .. "…", function() return K.getJSON("https://api.weather.gov/alerts/active?area=" .. state, { ["User-Agent"] = "kobotools/2.0 (KOReader e-reader app)", Accept = "application/geo+json" }) end, function(d)
            local items = { { text = "State: " .. state .. " (change)", callback = function() K.choose("State", STATES, function(_, s) state = s; st:saveSetting("state", s); st:flush(); load() end) end } }
            local feats = d and d.features or {}
            for _, f in ipairs(feats) do
                local p = f.properties or {}
                local sev = p.severity or ""
                items[#items + 1] = { text = ((sev == "Extreme" or sev == "Severe") and "⚠ " or "") .. (p.event or "Alert"), mandatory = (p.areaDesc or ""):sub(1, 30), callback = function()
                    K.viewer(p.event or "Alert", string.format("%s\nSeverity: %s · Urgency: %s\nFrom %s until %s\n\n%s\n\n%s", p.areaDesc or "", sev, p.urgency or "", (p.effective or ""):sub(1, 16), (p.expires or ""):sub(1, 16), p.headline or "", p.description or ""), { font_size = 24 })
                end }
            end
            if #feats == 0 then items[#items + 1] = { text = d and "No active alerts — all clear" or "Could not load alerts" } end
            K.refill(m, "Alerts · " .. state .. " (" .. #feats .. ")", items)
        end)
    end
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_nwsalerts", is_doc_only = false }
