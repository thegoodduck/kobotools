-- Bible Reader: Read the Bible by book and chapter (World English Bible, KJV and more), with verse numbers
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.bible = function(on_close)
    local K = require("ktkit")
    local st = K.settings("bible")
    local trans = st:readSetting("trans", "web")
    local BOOKS = { { "Genesis", 50 }, { "Exodus", 40 }, { "Leviticus", 27 }, { "Numbers", 36 }, { "Deuteronomy", 34 }, { "Joshua", 24 }, { "Judges", 21 }, { "Ruth", 4 }, { "1 Samuel", 31 }, { "2 Samuel", 24 },
        { "1 Kings", 22 }, { "2 Kings", 25 }, { "1 Chronicles", 29 }, { "2 Chronicles", 36 }, { "Ezra", 10 }, { "Nehemiah", 13 }, { "Esther", 10 }, { "Job", 42 }, { "Psalms", 150 }, { "Proverbs", 31 },
        { "Ecclesiastes", 12 }, { "Song of Songs", 8 }, { "Isaiah", 66 }, { "Jeremiah", 52 }, { "Lamentations", 5 }, { "Ezekiel", 48 }, { "Daniel", 12 }, { "Hosea", 14 }, { "Joel", 3 }, { "Amos", 9 },
        { "Obadiah", 1 }, { "Jonah", 4 }, { "Micah", 7 }, { "Nahum", 3 }, { "Habakkuk", 3 }, { "Zephaniah", 3 }, { "Haggai", 2 }, { "Zechariah", 14 }, { "Malachi", 4 },
        { "Matthew", 28 }, { "Mark", 16 }, { "Luke", 24 }, { "John", 21 }, { "Acts", 28 }, { "Romans", 16 }, { "1 Corinthians", 16 }, { "2 Corinthians", 13 }, { "Galatians", 6 }, { "Ephesians", 6 },
        { "Philippians", 4 }, { "Colossians", 4 }, { "1 Thessalonians", 5 }, { "2 Thessalonians", 3 }, { "1 Timothy", 6 }, { "2 Timothy", 4 }, { "Titus", 3 }, { "Philemon", 1 }, { "Hebrews", 13 },
        { "James", 5 }, { "1 Peter", 5 }, { "2 Peter", 3 }, { "1 John", 5 }, { "2 John", 1 }, { "3 John", 1 }, { "Jude", 1 }, { "Revelation", 22 } }
    local TRANS = { { "web", "World English Bible" }, { "kjv", "King James Version" }, { "bbe", "Bible in Basic English" }, { "oeb-us", "Open English Bible" }, { "clementine", "Clementine Latin Vulgate" } }
    local readChapter
    readChapter = function(b, c)
        st:saveSetting("last", { b, c }); st:flush()
        K.work("Loading " .. BOOKS[b][1] .. " " .. c .. "…", function() return K.getJSON("https://bible-api.com/" .. K.urlencode(BOOKS[b][1] .. " " .. c) .. "?translation=" .. trans) end, function(d)
            if not d or not d.verses then K.info("Could not load this chapter.") return end
            local t = {}
            for _, v in ipairs(d.verses) do t[#t + 1] = v.verse .. "  " .. (v.text or ""):gsub("\n", " ") end
            K.viewer(d.reference .. " (" .. trans:upper() .. ")", table.concat(t, "\n"), { font_size = 28 })
        end)
    end
    local function chapters(b)
        local items = {}
        for c = 1, BOOKS[b][2] do items[#items + 1] = { text = BOOKS[b][1] .. " " .. c, callback = function() readChapter(b, c) end } end
        K.menu{ title = BOOKS[b][1], items = items }
    end
    local items = {}
    local last = st:readSetting("last")
    if last then items[#items + 1] = { text = "↺ Continue: " .. BOOKS[last[1]][1] .. " " .. last[2], callback = function() readChapter(last[1], last[2]) end }
        items[#items + 1] = { text = "▶ Next chapter", callback = function() local b, c = last[1], last[2] + 1; if c > BOOKS[b][2] then b, c = b % #BOOKS + 1, 1 end last = { b, c }; readChapter(b, c) end } end
    items[#items + 1] = { text = "Translation: " .. trans:upper(), callback = function() local o = {} for i, t in ipairs(TRANS) do o[i] = t[2] end K.choose("Translation", o, function(i) trans = TRANS[i][1]; st:saveSetting("trans", trans); st:flush(); K.info("Translation set to " .. TRANS[i][2]) end) end }
    for i, b in ipairs(BOOKS) do items[#items + 1] = { text = b[1], mandatory = b[2] .. " ch", callback = function() chapters(i) end } end
    K.menu{ title = "Bible Reader", items = items, on_close = on_close }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_bible", is_doc_only = false }
