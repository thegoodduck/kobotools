-- Syllable Counter: Count syllables per line of a poem or lyric; spot metre at a glance
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.syllables = function(on_close)
    local K = require("ktkit")
    local function syl(w)
        w = w:lower():gsub("[^a-z]", "")
        if #w == 0 then return 0 end
        if #w <= 3 then return 1 end
        w = w:gsub("(.)e$", "%1"):gsub("([^aeiouy])es$", "%1"):gsub("([^aeiouy])ed$", "%1")
        local n = 0
        for _ in w:gmatch("[aeiouy]+") do n = n + 1 end
        if w:find("le$") and not w:find("[aeiouy]le$") then n = n + 1 end
        return math.max(1, n)
    end
    K.calcApp{ app = "syllables", title = "Syllable Counter", on_close = on_close,
        inputs = { { key = "t", label = "Poem (one line per line)", default = "An old silent pond\nA frog jumps into the pond\nSplash! Silence again", multiline = true } },
        compute = function(v)
            local out, total, n = {}, 0, 0
            for line in ((v.t or "") .. "\n"):gmatch("(.-)\n") do
                if line:find("%S") then
                    n = n + 1
                    local c = 0
                    local words = {}
                    for wd in line:gmatch("[%a']+") do local s = syl(wd); c = c + s; words[#words + 1] = wd .. "(" .. s .. ")" end
                    total = total + c
                    out[#out + 1] = { "Line " .. n .. ": " .. c, table.concat(words, " ") }
                end
            end
            table.insert(out, 1, { "Total", total .. " syllables in " .. n .. " lines" })
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_syllables", is_doc_only = false }
