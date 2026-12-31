-- Story Dice: Roll nine picture dice and tell a story that links them
return function(on_close)
    local K = require("ktkit")
    K.seed()
    local FACES = { "★ star", "☂ umbrella", "✈ plane", "☀ sun", "☾ moon", "♞ knight", "⚓ anchor", "♪ music", "✉ letter", "⌛ hourglass", "☎ phone", "✂ scissors",
        "⚡ lightning", "❄ snowflake", "♥ heart", "⚑ flag", "☠ skull", "✿ flower", "⌂ house", "☕ coffee", "⚖ scales", "✎ pencil", "⚙ gear", "☘ clover",
        "♛ crown", "⚔ swords", "☁ cloud", "⛰ mountain", "⚗ potion", "♜ tower", "✦ spark", "☯ balance", "⚘ seed", "⚐ map", "♨ spring", "☄ comet" }
    local roll = {}
    -- saved stories, repaired if the file was damaged: every readable story is kept, a damaged date or dice list reads as "?"
    local function stories(st)
        local s = st:readSetting("stories")
        local out = {}
        if type(s) ~= "table" then return out end
        for i = 1, math.min(table.maxn(s), 100000) do
            local e = s[i]
            if type(e) == "string" then e = { text = e } end
            if type(e) == "table" and (type(e.text) == "string" or type(e.dice) == "string") then
                out[#out + 1] = { date = type(e.date) == "string" and e.date or "?", dice = type(e.dice) == "string" and e.dice or "?", text = type(e.text) == "string" and e.text or "" }
            end
        end
        return out
    end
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
                local st = K.settings("storydice"); local s = stories(st)
                s[#s + 1] = { date = K.today(), dice = table.concat(names, ", "), text = t }; st:saveSetting("stories", s); st:flush(); K.info("Saved", 2) end, "", false, true) end },
          { text = "My stories", callback = function()
            local s = stories(K.settings("storydice"))
            local t = {} for i = #s, 1, -1 do t[#t + 1] = s[i].date .. " — " .. s[i].dice .. "\n" .. s[i].text end
            K.viewer("Stories", #t > 0 and table.concat(t, "\n\n――――\n\n") or "None yet") end } } } }
    G.set("Nine dice, one story"); G.show()
end
