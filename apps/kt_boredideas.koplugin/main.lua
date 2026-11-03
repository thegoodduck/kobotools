-- Bored? Ideas: Random things to do — by type, cost and group size — plus a dose of random advice, on colour cards
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.boredideas = function(on_close)
    local K = require("ktkit")
    local TYPES = { "any", "education", "recreational", "social", "diy", "charity", "cooking", "relaxation", "music", "busywork" }
    local TC = { education = K.C.blue, recreational = K.C.green, social = K.C.pink, diy = K.C.orange, charity = K.C.red, cooking = K.C.brown, relaxation = K.C.teal, music = K.C.purple, busywork = K.GRAY }
    local st = K.settings("boredideas")
    local kind = st:readSetting("kind", 1)
    local idea, advice, G
    local saved = st:readSetting("saved") or {}
    local function load()
        K.work("Thinking of something…", function()
            local url = "https://bored-api.appbrewery.com/" .. (kind > 1 and ("filter?type=" .. TYPES[kind]) or "random")
            local d = K.getJSON(url)
            if type(d) == "table" and d[1] then d = d[math.random(#d)] end
            local a = K.getJSON("https://api.adviceslip.com/advice")
            return d, a
        end, function(d, a)
            if not d or not d.activity then K.info("Could not reach the ideas service.") return end
            idea = d
            advice = a and a.slip and a.slip.advice
            G.redraw(true)
        end)
    end
    local function paint(bb, x, y, w, h)
        if not idea then K.drawText(bb, "Loading…", 34, x, y, w, h, K.GRAY) return end
        local c = TC[idea.type] or K.C.navy
        K.rrect(bb, x + 30, y + 30, w - 60, h * 0.55, c, 30)
        K.drawText(bb, (idea.type or ""):upper(), 24, x + 30, y + 50, w - 60, 34, K.WHITE, true)
        K.drawWrapped(bb, idea.activity, 48, x + 70, y + 120, w - 140, K.WHITE, true)
        local facts = string.format("%s · %s · %s · %s", (idea.participants or 1) == 1 and "on your own" or (idea.participants .. " people"), (idea.price or 0) == 0 and "free" or ((idea.price or 0) < 0.3 and "cheap" or "costs a bit"), idea.duration or "", idea.kidFriendly and "kid-friendly" or "grown-ups")
        K.drawText(bb, facts, 22, x + 30, y + h * 0.55 - 30, w - 60, 40, K.WHITE)
        if advice then
            K.rbox(bb, x + 30, y + h * 0.62, w - 60, h * 0.3, K.C.lyellow, K.C.orange, 4, 20)
            K.drawText(bb, "Random advice", 22, x + 30, y + h * 0.62 + 10, w - 60, 30, K.C.orange, true)
            K.drawWrapped(bb, "“" .. advice .. "”", 30, x + 60, y + h * 0.62 + 50, w - 120, K.BLACK)
        end
    end
    G = K.game{ title = "Bored? Ideas", color = K.C.green, paint = paint, on_close = on_close, tap = function() load() end, rows = {
        { { text = "Another!", callback = load },
          { text = "Type…", callback = function() K.choose("Kind of activity", TYPES, function(i) kind = i; st:saveSetting("kind", i); st:flush(); load() end) end },
          { text = "Save idea", callback = function() if idea then saved[#saved + 1] = idea.activity; st:saveSetting("saved", saved); st:flush(); G.set("Saved — " .. #saved .. " ideas in your list") end end },
          { text = "My list", callback = function() K.viewer("Saved ideas", #saved > 0 and ("• " .. table.concat(saved, "\n• ")) or "Nothing saved yet.") end } } } }
    G.set("Tap the card for another idea"); G.show()
    load()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_boredideas", is_doc_only = false }
