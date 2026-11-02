-- Limerick Maker: Write limericks with the AABBA rhyme scheme and syllable hints
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.limerick = function(on_close)
    local K = require("ktkit")
    local st = K.settings("limerick")
    local poems = st:readSetting("poems") or {}
    local GUIDE = { "A — 8-9 syllables, sets the scene (There once was a…)", "A — rhymes with line 1", "B — short, 5-6 syllables", "B — rhymes with line 3", "A — punchline, rhymes with 1 & 2" }
    local function syl(line) local n = 0 for w in line:gmatch("%a+") do local c = 0 for _ in w:lower():gsub("e$", ""):gmatch("[aeiouy]+") do c = c + 1 end n = n + math.max(1, c) end return n end
    local m
    local build
    local function write()
        local L = {}
        local function step(i)
            if i > 5 then
                poems[#poems + 1] = table.concat(L, "\n")
                st:saveSetting("poems", poems); st:flush(); build()
                local t = {} for k = 1, 5 do t[k] = L[k] .. "   (" .. syl(L[k]) .. ")" end
                K.viewer("Your limerick", table.concat(t, "\n"), { font_size = 30 })
                return
            end
            K.input("Line " .. i .. ": " .. GUIDE[i], "", function(t) L[i] = t; step(i + 1) end, i == 1 and "There once was a " or "")
        end
        step(1)
    end
    build = function()
        local items = { { text = "＋ Write a limerick", callback = write },
            { text = "Example", callback = function() K.viewer("Example", "There was an old man with a beard,\nWho said, 'It is just as I feared! —\nTwo owls and a hen,\nFour larks and a wren,\nHave all built their nests in my beard!'\n\n— Edward Lear", { font_size = 30 }) end } }
        for i = #poems, 1, -1 do items[#items + 1] = { text = poems[i]:gsub("\n", " / "), callback = function() K.viewer("Limerick", poems[i], { font_size = 32 }) end,
            hold_callback = function() table.remove(poems, i); st:saveSetting("poems", poems); st:flush(); build() end } end
        if m then K.refill(m, "Limericks (hold = delete)", items) else m = K.menu{ title = "Limericks (hold = delete)", items = items, on_close = on_close, multiline = true, max_lines = 3 } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_limerick", is_doc_only = false }
