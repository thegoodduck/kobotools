-- Translator: Translate words and sentences between 30+ languages (MyMemory)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.translator = function(on_close)
    local K = require("ktkit")
    local st = K.settings("translator")
    local LANGS = { { "English", "en" }, { "French", "fr" }, { "German", "de" }, { "Spanish", "es" }, { "Italian", "it" }, { "Portuguese", "pt" }, { "Dutch", "nl" },
        { "Swedish", "sv" }, { "Norwegian", "no" }, { "Danish", "da" }, { "Finnish", "fi" }, { "Polish", "pl" }, { "Czech", "cs" }, { "Ukrainian", "uk" }, { "Russian", "ru" },
        { "Greek", "el" }, { "Turkish", "tr" }, { "Arabic", "ar" }, { "Hebrew", "he" }, { "Hindi", "hi" }, { "Japanese", "ja" }, { "Korean", "ko" }, { "Chinese", "zh" },
        { "Vietnamese", "vi" }, { "Indonesian", "id" }, { "Romanian", "ro" }, { "Hungarian", "hu" }, { "Latin", "la" }, { "Irish", "ga" }, { "Welsh", "cy" } }
    local from, to = st:readSetting("from", "en"), st:readSetting("to", "fr")
    local hist = st:readSetting("hist") or {}
    local m
    local build
    local function name(code) for _, l in ipairs(LANGS) do if l[2] == code then return l[1] end end return code end
    local function pick(which)
        local names = {} for i, l in ipairs(LANGS) do names[i] = l[1] end
        K.choose(which == "from" and "Translate from" or "Translate to", names, function(i) if which == "from" then from = LANGS[i][2] else to = LANGS[i][2] end st:saveSetting("from", from); st:saveSetting("to", to); st:flush(); build() end)
    end
    local function translate()
        K.input(name(from) .. " → " .. name(to), "text to translate", function(t)
            if t == "" then return end
            K.work("Translating…", function() return K.getJSON("https://api.mymemory.translated.net/get?q=" .. K.urlencode(t) .. "&langpair=" .. from .. "|" .. to) end, function(d)
                local out = d and d.responseData and d.responseData.translatedText
                if not out then K.info("Translation failed") return end
                out = K.unescape(out)
                table.insert(hist, 1, { a = t, b = out, p = from .. "→" .. to })
                while #hist > 40 do table.remove(hist) end
                st:saveSetting("hist", hist); st:flush()
                build()
                K.viewer(name(from) .. " → " .. name(to), t .. "\n\n→\n\n" .. out, { font_size = 32 })
            end)
        end, "", false, true)
    end
    build = function()
        local items = { { text = "Translate…", callback = translate }, { text = "From: " .. name(from), callback = function() pick("from") end },
            { text = "To: " .. name(to), callback = function() pick("to") end }, { text = "⇄ Swap languages", callback = function() from, to = to, from; st:saveSetting("from", from); st:saveSetting("to", to); st:flush(); build() end } }
        for _, h in ipairs(hist) do items[#items + 1] = { text = h.a .. " → " .. h.b, mandatory = h.p, callback = function() K.viewer(h.p, h.a .. "\n\n→\n\n" .. h.b, { font_size = 32 }) end } end
        if m then K.refill(m, "Translator", items) else m = K.menu{ title = "Translator", items = items, on_close = on_close, multiline = true, max_lines = 2 } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_translator", is_doc_only = false }
