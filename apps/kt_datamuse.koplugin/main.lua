-- Word Finder: Rhymes, synonyms, sounds-like, related and descriptive words (Datamuse)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.datamuse = function(on_close)
    local K = require("ktkit")
    local MODES = { { "Rhymes with", "rel_rhy" }, { "Near rhymes", "rel_nry" }, { "Means like (synonyms)", "ml" }, { "Sounds like", "sl" },
        { "Spelled like (use ? and *)", "sp" }, { "Adjectives for a noun", "rel_jjb" }, { "Nouns for an adjective", "rel_jja" }, { "Often follows", "lc" },
        { "Often precedes", "rc" }, { "Antonyms", "rel_ant" }, { "Triggers (associated)", "rel_trg" } }
    local items = {}
    for _, md in ipairs(MODES) do
        items[#items + 1] = { text = md[1] .. "…", callback = function()
            K.input(md[1], "word", function(t)
                K.work("Searching…", function() return K.getJSON("https://api.datamuse.com/words?max=80&md=s&" .. md[2] .. "=" .. K.urlencode(t)) end, function(d)
                    if not d or #d == 0 then K.info("No results") return end
                    local its = {}
                    for _, w in ipairs(d) do its[#its + 1] = { text = w.word, mandatory = w.numSyllables and (w.numSyllables .. " syl") or nil } end
                    K.menu{ title = md[1] .. " “" .. t .. "”", items = its, per_page = 14 }
                end)
            end)
        end }
    end
    K.menu{ title = "Word Finder", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_datamuse", is_doc_only = false }
