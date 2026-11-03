-- People in Space: Who is in space right now, and on which spacecraft
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.astronauts = function(on_close)
    local K = require("ktkit")
    local m = K.menu{ title = "People in Space", items = { { text = "Loading…" } }, on_close = on_close }
    local function load()
        K.work("Asking Open Notify…", function() return K.getJSON("http://api.open-notify.org/astros.json") end, function(d)
            local items = {}
            if not d or not d.people then items[1] = { text = "Could not load (tap to retry)", callback = load }
            else
                local by = {}
                for _, p in ipairs(d.people) do by[p.craft] = by[p.craft] or {}; table.insert(by[p.craft], p.name) end
                items[1] = { text = (d.number or #d.people) .. " people are in space right now" }
                for craft, names in pairs(by) do
                    items[#items + 1] = { text = "— " .. craft .. " (" .. #names .. ")" }
                    for _, n in ipairs(names) do items[#items + 1] = { text = "   " .. n, callback = function() K.web("https://en.m.wikipedia.org/wiki/Special:Search?search=" .. K.urlencode(n)) end } end
                end
            end
            K.refill(m, "People in Space", items)
        end)
    end
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_astronauts", is_doc_only = false }
