-- Haiku Studio: Write haiku with a live 5-7-5 syllable counter and keep a collection
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.haiku = function(on_close)
    local K = require("ktkit")
    local st = K.settings("haiku")
    local poems = st:readSetting("poems") or {}
    local function syl(word)
        word = word:lower():gsub("[^a-z]", "")
        if #word == 0 then return 0 end
        if #word <= 3 then return 1 end
        word = word:gsub("e$", ""):gsub("es$", ""):gsub("ed$", "")
        local n = 0
        for _ in word:gmatch("[aeiouy]+") do n = n + 1 end
        return math.max(1, n)
    end
    local function count(line) local n = 0 for w in line:gmatch("%S+") do n = n + syl(w) end return n end
    local m
    local build
    local function compose(p)
        local lines = p and { p[1], p[2], p[3] } or { "", "", "" }
        local function step(i)
            if i > 3 then
                local rec = { lines[1], lines[2], lines[3], date = K.today() }
                if p then for k = 1, 3 do p[k] = lines[k] end else poems[#poems + 1] = rec end
                st:saveSetting("poems", poems); st:flush(); build()
                K.viewer("Your haiku", string.format("%s   (%d)\n%s   (%d)\n%s   (%d)", lines[1], count(lines[1]), lines[2], count(lines[2]), lines[3], count(lines[3])), { font_size = 34 })
                return
            end
            local want = i == 2 and 7 or 5
            K.input("Line " .. i .. " — aim for " .. want .. " syllables", "", function(t)
                lines[i] = t
                local c = count(t)
                if c ~= want then K.info(string.format("That line has about %d syllables (want %d). Kept — edit later if you like.", c, want), 3) end
                step(i + 1)
            end, lines[i])
        end
        step(1)
    end
    build = function()
        local items = { { text = "＋ Write a haiku", callback = function() compose(nil) end },
            { text = "Inspiration: seasonal words", callback = function() K.viewer("Kigo (season words)", "Spring: blossom, thaw, swallow, haze, kite, plum\nSummer: cicada, heat, firefly, thunder, peony\nAutumn: moon, maple, harvest, geese, chrysanthemum\nWinter: snow, frost, kotatsu, bare branch, wolf, hearth") end } }
        for i = #poems, 1, -1 do
            local p = poems[i]
            items[#items + 1] = { text = p[1] .. " / " .. p[2] .. " / " .. p[3], mandatory = p.date, callback = function()
                K.choose("Haiku", { "Read", "Edit", "Delete" }, function(a)
                    if a == 1 then K.viewer("Haiku", p[1] .. "\n" .. p[2] .. "\n" .. p[3], { font_size = 36 })
                    elseif a == 2 then compose(p)
                    else table.remove(poems, i); st:saveSetting("poems", poems); st:flush(); build() end
                end) end }
        end
        if m then K.refill(m, "Haiku Studio", items) else m = K.menu{ title = "Haiku Studio", items = items, on_close = on_close, multiline = true, max_lines = 2 } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_haiku", is_doc_only = false }
