-- Quran Reader: Read the Quran surah by surah in Arabic with an English translation (Sahih International)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.quran = function(on_close)
    local K = require("ktkit")
    local st = K.settings("quran")
    local m
    local function readSurah(n, name)
        st:saveSetting("last", { n, name }); st:flush()
        K.work("Loading surah " .. n .. "…", function() return K.getJSON("https://api.alquran.cloud/v1/surah/" .. n .. "/editions/quran-uthmani,en.sahih") end, function(d)
            if not d or not d.data or not d.data[2] then K.info("Could not load this surah.") return end
            local ar, en = d.data[1].ayahs, d.data[2].ayahs
            local t = { d.data[2].englishName .. " — " .. (d.data[2].englishNameTranslation or "") .. " (" .. (d.data[2].revelationType or "") .. ", " .. #en .. " ayahs)\n" }
            for i, a in ipairs(en) do t[#t + 1] = (ar[i] and ar[i].text or "") .. "\n" .. a.numberInSurah .. ". " .. a.text .. "\n" end
            K.viewer(n .. ". " .. (name or ""), table.concat(t, "\n"), { font_size = 28 })
        end)
    end
    local function build(list)
        local items = {}
        local last = st:readSetting("last")
        if last then items[#items + 1] = { text = "↺ Continue: " .. last[1] .. ". " .. (last[2] or ""), callback = function() readSurah(last[1], last[2]) end } end
        for _, s in ipairs(list) do items[#items + 1] = { text = s.number .. ". " .. s.englishName, mandatory = s.englishNameTranslation, callback = function() readSurah(s.number, s.englishName) end } end
        K.refill(m, "Quran Reader", items)
    end
    m = K.menu{ title = "Quran Reader", items = { { text = "Loading…" } }, on_close = on_close }
    local cached = st:readSetting("list")
    if cached then build(cached) else
        K.work("Loading the list of surahs…", function() return K.getJSON("https://api.alquran.cloud/v1/surah") end, function(d)
            if not d or not d.data then K.info("Could not reach alquran.cloud.") return end
            local list = {}
            for _, s in ipairs(d.data) do list[#list + 1] = { number = s.number, englishName = s.englishName, englishNameTranslation = s.englishNameTranslation } end
            st:saveSetting("list", list); st:flush()
            build(list)
        end)
    end
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_quran", is_doc_only = false }
