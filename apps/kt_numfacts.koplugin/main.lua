-- Number Facts: Trivia, math and date facts about any number (numbersapi)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.numfacts = function(on_close)
    local K = require("ktkit")
    local G
    local fact = "Pick a kind of fact."
    local function get(path)
        K.work("Fetching…", function() return K.fetch("http://numbersapi.com/" .. path) end, function(t, err) fact = t or ("Could not fetch: " .. tostring(err)); G.redraw(true) end)
    end
    G = K.game{ title = "Number Facts", color = K.C.teal, on_close = on_close, paint = function(bb, x, y, w, h)
        K.rbox(bb, x, y + 20, w, h - 40, K.C.lteal, K.C.teal, 4, 30)
        K.drawWrapped(bb, fact, 46, x + 40, y + 80, w - 80, K.BLACK, false, 1.35)
    end, rows = { { { text = "Random trivia", callback = function() get("random/trivia") end }, { text = "Math", callback = function() get("random/math") end },
        { text = "Today", callback = function() get(os.date("%m/%d") .. "/date") end },
        { text = "Number…", callback = function() K.input("Number", "", function(t) if tonumber(t) then get(math.floor(tonumber(t)) .. "/trivia") end end, "", true) end } } } }
    G.set("numbersapi.com"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_numfacts", is_doc_only = false }
