-- Jokes: Dad jokes and safe-mode programming/pun jokes from free APIs
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.jokes = function(on_close)
    local K = require("ktkit")
    local G
    local joke = "Tap a button to fetch a joke."
    local function get(kind)
        K.work("Fetching a joke…", function()
            if kind == "dad" then
                local d = K.getJSON("https://icanhazdadjoke.com/", { Accept = "application/json" })
                return d and d.joke
            end
            local d = K.getJSON("https://v2.jokeapi.dev/joke/" .. kind .. "?safe-mode")
            if not d then return nil end
            return d.joke or ((d.setup or "") .. "\n\n… " .. (d.delivery or ""))
        end, function(t) joke = t or "Could not fetch a joke (offline?)"; G.redraw(true) end)
    end
    G = K.game{ title = "Jokes", color = K.C.yellow, on_close = on_close, paint = function(bb, x, y, w, h)
        K.rbox(bb, x, y + 20, w, h - 40, K.C.lyellow, K.C.orange, 4, 30)
        K.drawWrapped(bb, joke, 44, x + 40, y + 80, w - 80, K.BLACK, false, 1.35)
    end, rows = { { { text = "Dad joke", callback = function() get("dad") end }, { text = "Programming", callback = function() get("Programming") end },
        { text = "Pun", callback = function() get("Pun") end }, { text = "Misc", callback = function() get("Misc") end } } } }
    G.set("Jokes from icanhazdadjoke.com and jokeapi.dev"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_jokes", is_doc_only = false }
