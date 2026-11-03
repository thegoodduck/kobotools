-- Random Facts: Surprising random facts, today's fact, and cat facts
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.facts = function(on_close)
    local K = require("ktkit")
    local G
    local fact, src = "Tap a button for a fact.", ""
    local function get(kind)
        K.work("Fetching a fact…", function()
            if kind == "today" then local d = K.getJSON("https://uselessfacts.jsph.pl/api/v2/facts/today?language=en"); return d and d.text, "Fact of the day" end
            if kind == "cat" then local d = K.getJSON("https://catfact.ninja/fact"); return d and d.fact, "Cat fact" end
            local d = K.getJSON("https://uselessfacts.jsph.pl/api/v2/facts/random?language=en")
            return d and d.text, "Random fact"
        end, function(t, s) fact = t or "Could not fetch (offline?)"; src = s or ""; G.redraw(true) end)
    end
    G = K.game{ title = "Random Facts", color = K.C.teal, on_close = on_close, paint = function(bb, x, y, w, h)
        K.rbox(bb, x, y + 20, w, h - 40, K.C.lteal, K.C.teal, 4, 30)
        K.drawText(bb, src, 34, x, y + 40, w, 50, K.C.teal, true)
        K.drawWrapped(bb, fact, 44, x + 40, y + 130, w - 80, K.BLACK, false, 1.35)
    end, rows = { { { text = "Random", callback = function() get("random") end }, { text = "Today", callback = function() get("today") end }, { text = "Cat fact", callback = function() get("cat") end } } } }
    G.set("uselessfacts.jsph.pl · catfact.ninja"); G.show()
    get("random")
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_facts", is_doc_only = false }
