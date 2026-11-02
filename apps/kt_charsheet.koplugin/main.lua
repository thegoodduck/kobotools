-- Character Creator: Roll RPG characters: stats (4d6 drop lowest), class, race, traits, backstory
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.charsheet = function(on_close)
    local K = require("ktkit")
    K.seed()
    local st = K.settings("charsheet")
    local party = st:readSetting("party") or {}
    local function r(t) return t[math.random(#t)] end
    local STATS = { "STR", "DEX", "CON", "INT", "WIS", "CHA" }
    local c, G
    local function roll4()
        local d = { math.random(6), math.random(6), math.random(6), math.random(6) }
        table.sort(d)
        return d[2] + d[3] + d[4]
    end
    local function new()
        c = { stats = {} }
        for i = 1, 6 do c.stats[i] = roll4() end
        c.race = r({ "Human", "Elf", "Dwarf", "Halfling", "Gnome", "Half-orc", "Tiefling", "Dragonborn" })
        c.class = r({ "Fighter", "Wizard", "Rogue", "Cleric", "Ranger", "Bard", "Paladin", "Druid", "Monk", "Warlock" })
        c.name = r({ "Arlo", "Brin", "Cass", "Dara", "Eryn", "Fenn", "Galen", "Hale", "Isla", "Joss", "Kael", "Lira", "Mira", "Nox", "Orrin", "Pell", "Quill", "Rhea", "Sable", "Tamsin" }) .. " " .. r({ "of the Vale", "Ashdown", "Brightwater", "the Quiet", "Stormborn", "Fairweather", "Blackwood", "the Wanderer" })
        c.trait = r({ "speaks to animals as equals", "collects odd buttons", "never lies, but rarely answers", "afraid of deep water", "hums when nervous", "keeps a diary of every meal", "laughs at the wrong moments", "is secretly royalty" })
        c.goal = r({ "find a lost sibling", "pay off a debt to a dragon", "map the edge of the world", "clear the family name", "learn a forbidden spell", "open a tavern", "avenge a mentor", "return a stolen relic" })
        c.hp = 6 + math.random(4) + math.floor((c.stats[3] - 10) / 2)
    end
    local function mod(v) local m = math.floor((v - 10) / 2); return (m >= 0 and "+" or "") .. m end
    local function paint(bb, x, y, w, h)
        K.rbox(bb, x, y + 10, w, 150, K.C.lbrown, K.C.brown, 4, 20)
        K.drawText(bb, c.name, 44, x, y + 20, w, 60, K.C.brown, true)
        K.drawText(bb, c.race .. " " .. c.class .. "   ·   HP " .. c.hp, 34, x, y + 85, w, 50, K.BLACK)
        local bw = math.floor(w / 3)
        for i, s in ipairs(STATS) do
            local bx, by = x + ((i - 1) % 3) * bw, y + 190 + math.floor((i - 1) / 3) * 200
            K.rbox(bb, bx + 10, by, bw - 20, 180, K.LSEQ[i], K.BLACK, 3, 20)
            K.drawText(bb, s, 30, bx, by + 10, bw, 40, K.DARK, true)
            K.drawText(bb, c.stats[i], 70, bx, by + 45, bw, 80, K.BLACK, true)
            K.drawText(bb, mod(c.stats[i]), 30, bx, by + 125, bw, 40, K.C.blue, true)
        end
        local ty = y + 610
        K.drawWrapped(bb, "Trait: " .. c.name:match("^%S+") .. " " .. c.trait .. ".", 32, x + 10, ty, w - 20, K.BLACK)
        K.drawWrapped(bb, "Goal: to " .. c.goal .. ".", 32, x + 10, ty + 100, w - 20, K.C.purple)
    end
    new()
    G = K.game{ title = "Character Creator", color = K.C.brown, paint = paint, on_close = on_close, rows = {
        { { text = "Roll new", bg = K.C.lbrown, callback = function() new(); G.redraw(true) end }, { text = "Reroll stats", callback = function() for i = 1, 6 do c.stats[i] = roll4() end G.redraw() end },
          { text = "Save", callback = function() party[#party + 1] = c; st:saveSetting("party", party); st:flush(); K.info("Added to your party (" .. #party .. ")", 2) end },
          { text = "Party", callback = function()
            local t = {} for i, p in ipairs(party) do t[i] = string.format("%s — %s %s, HP %d\n  %s\n  Goal: %s", p.name, p.race, p.class, p.hp,
                (function() local s = {} for k, v in ipairs(p.stats) do s[k] = STATS[k] .. " " .. v end return table.concat(s, ", ") end)(), p.goal) end
            K.viewer("Your party", #t > 0 and table.concat(t, "\n\n") or "No saved characters") end } } } }
    local total = 0 for _, v in ipairs(c.stats) do total = total + v end
    G.set("4d6 drop lowest"); G.show()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_charsheet", is_doc_only = false }
