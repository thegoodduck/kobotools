-- Space Launches: Upcoming rocket launches worldwide with countdown (Launch Library 2)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.launches = function(on_close)
    local K = require("ktkit")
    local m = K.menu{ title = "Space Launches", items = { { text = "Loading…" } }, on_close = on_close }
    local function load()
        K.work("Loading launches…", function() return K.getJSON("https://ll.thespacedevs.com/2.2.0/launch/upcoming/?limit=30&mode=list") end, function(data, err)
            local items = {}
            if not data or not data.results then items[1] = { text = "Could not load: " .. tostring(err) .. " (tap to retry)", callback = load }
            else
                for _, l in ipairs(data.results) do
                    local y, mo, d, hh, mi = (l.net or ""):match("(%d+)-(%d+)-(%d+)T(%d+):(%d+)")
                    local when = y and string.format("%s-%s-%s %s:%s UTC", y, mo, d, hh, mi) or "TBD"
                    local days = y and math.floor((os.time{ year = y, month = mo, day = d, hour = hh, min = mi } - os.time()) / 86400) or nil
                    items[#items + 1] = { text = l.name or "?", mandatory = days and (days >= 0 and ("T−" .. days .. "d") or "now") or "TBD", callback = function()
                        K.viewer(l.name, string.format("When: %s\nStatus: %s\nProvider: %s\nPad: %s\nLocation: %s\nMission: %s\nOrbit: %s",
                            when, l.status and l.status.name or "?", l.lsp_name or "?", l.pad or "?", l.location or "?", l.mission or "?", l.orbit or "?"), { font_size = 28 })
                    end }
                end
            end
            K.refill(m, "Upcoming launches", items)
        end)
    end
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_launches", is_doc_only = false }
