-- Daily Wisdom: Random advice and famous quotes from free APIs
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.wisdom = function(on_close)
    local K = require("ktkit")
    local G
    local text, src = "Tap a button.", ""
    local function get(kind)
        K.work("Fetching…", function()
            if kind == "advice" then
                local d = K.getJSON("https://api.adviceslip.com/advice?t=" .. os.time())
                return d and d.slip and d.slip.advice, "Advice Slip #" .. (d and d.slip and d.slip.id or "")
            end
            local d = K.getJSON("https://zenquotes.io/api/random")
            if d and d[1] then return d[1].q, "— " .. (d[1].a or "") end
        end, function(t, s) text = t or "Could not fetch (offline?)"; src = s or ""; G.redraw(true) end)
    end
    G = K.game{ title = "Daily Wisdom", color = K.C.purple, on_close = on_close, paint = function(bb, x, y, w, h)
        K.rbox(bb, x, y + 20, w, h - 40, K.C.lpurple, K.C.purple, 4, 30)
        K.drawText(bb, "“", 200, x, y + 20, 160, 200, K.C.purple, true)
        local used = K.drawWrapped(bb, text, 48, x + 50, y + 200, w - 100, K.BLACK, false, 1.3)
        K.drawTextL(bb, src, 32, x + 50, y + 230 + used, K.C.purple, true)
    end, rows = { { { text = "Advice", callback = function() get("advice") end }, { text = "Quote", callback = function() get("quote") end } } } }
    G.set("adviceslip.com · zenquotes.io"); G.show()
    get("quote")
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_wisdom", is_doc_only = false }
