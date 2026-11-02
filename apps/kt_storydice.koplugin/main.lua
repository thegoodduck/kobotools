-- Story Dice: Roll nine picture dice and tell a story that links them
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.storydice = function(on_close)
    local K = require("ktkit")
    K.seed()
    local FACES = { "★ star", "☂ umbrella", "✈ plane", "☀ sun", "☾ moon", "♞ knight", "⚓ anchor", "♪ music", "✉ letter", "⌛ hourglass", "☎ phone", "✂ scissors",
        "⚡ lightning", "❄ snowflake", "♥ heart", "⚑ flag", "☠ skull", "✿ flower", "⌂ house", "☕ coffee", "⚖ scales", "✎ pencil", "⚙ gear", "☘ clover",
        "♛ crown", "⚔ swords", "☁ cloud", "⛰ mountain", "⚗ potion", "♜ tower", "✦ spark", "☯ balance", "⚘ seed", "⚐ map", "♨ spring", "☄ comet" }
    local roll = {}
    local G
    local function doRoll() for i = 1, 9 do roll[i] = FACES[math.random(#FACES)] end end
    local function paint(bb, x, y, w, h)
        local cs = math.floor(math.min(w, h - 120) / 3)
        local ox = x + math.floor((w - cs * 3) / 2)
        for i, f in ipairs(roll) do
            local cx, cy = ox + ((i - 1) % 3) * cs, y + math.floor((i - 1) / 3) * cs
            local sym, name = f:match("^(%S+) (.+)$")
            K.rbox(bb, cx + 10, cy + 10, cs - 20, cs - 20, K.LSEQ[(i - 1) % #K.LSEQ + 1], K.BLACK, 4, 30)
            K.drawText(bb, sym, math.floor(cs * 0.45), cx, cy, cs, cs - 40, K.SEQ[(i - 1) % #K.SEQ + 1], true)
            K.drawText(bb, name, 26, cx, cy + cs - 80, cs, 40, K.BLACK)
        end
        K.drawText(bb, "Start with “Once upon a time…” and use all nine.", 30, x, y + h - 100, w, 60, K.DARK)
    end
    doRoll()
    G = K.game{ title = "Story Dice", color = K.C.orange, paint = paint, on_close = on_close, rows = {
        { { text = "Roll", bg = K.C.lorange, callback = function() doRoll(); G.redraw(true) end },
          { text = "Write it", callback = function()
            local names = {} for i, f in ipairs(roll) do names[i] = f:match("^%S+ (.+)$") end
            K.input("Your story (" .. table.concat(names, ", ") .. ")", "", function(t)
                local st = K.settings("storydice"); local s = st:readSetting("stories") or {}
                s[#s + 1] = { date = K.today(), dice = table.concat(names, ", "), text = t }; st:saveSetting("stories", s); st:flush(); K.info("Saved", 2) end, "", false, true) end },
          { text = "My stories", callback = function()
            local s = K.settings("storydice"):readSetting("stories") or {}
            local t = {} for i = #s, 1, -1 do t[#t + 1] = s[i].date .. " — " .. s[i].dice .. "\n" .. s[i].text end
            K.viewer("Stories", #t > 0 and table.concat(t, "\n\n――――\n\n") or "None yet") end } } } }
    G.set("Nine dice, one story"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_storydice", is_doc_only = false }
