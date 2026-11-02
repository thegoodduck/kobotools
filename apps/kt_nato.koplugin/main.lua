-- Phonetic Alphabet: NATO spelling alphabet, spell any text, Morse included
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.nato = function(on_close)
    local K = require("ktkit")
    local nato = { "Alfa", "Bravo", "Charlie", "Delta", "Echo", "Foxtrot", "Golf", "Hotel", "India", "Juliett", "Kilo", "Lima", "Mike",
        "November", "Oscar", "Papa", "Quebec", "Romeo", "Sierra", "Tango", "Uniform", "Victor", "Whiskey", "X-ray", "Yankee", "Zulu" }
    local digits = { [0] = "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Niner" }
    K.calcApp{ app = "nato", title = "Phonetic Alphabet", on_close = on_close,
        inputs = { { key = "t", label = "Text to spell", default = "Kobo 2026" } },
        compute = function(v)
            local out = {}
            local words = {}
            for c in tostring(v.t or ""):upper():gmatch(".") do
                local b = c:byte()
                if b >= 65 and b <= 90 then words[#words + 1] = nato[b - 64]
                elseif b >= 48 and b <= 57 then words[#words + 1] = digits[b - 48]
                elseif c == " " then words[#words + 1] = "/" end
            end
            out[1] = { "Spelled", table.concat(words, " ") }
            for i = 1, 26 do out[#out + 1] = { string.char(64 + i), nato[i] } end
            return out
        end }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_nato", is_doc_only = false }
