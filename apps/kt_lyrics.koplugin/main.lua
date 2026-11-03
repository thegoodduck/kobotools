-- Lyrics Finder: Look up song lyrics by artist and title (lyrics.ovh) and keep favourites
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lyrics = function(on_close)
    local K = require("ktkit")
    local st = K.settings("lyrics")
    local favs = st:readSetting("favs") or {}
    local m
    local build
    local function find(artist, title)
        K.work("Searching lyrics…", function() return K.getJSON("https://api.lyrics.ovh/v1/" .. K.urlencode(artist) .. "/" .. K.urlencode(title)) end, function(d)
            if not d or not d.lyrics or d.lyrics == "" then K.info("No lyrics found for " .. artist .. " – " .. title) return end
            K.viewer(title .. " — " .. artist, d.lyrics:gsub("\r", ""), { font_size = 26, buttons = {{ { text = "★ Save", callback = function()
                favs[#favs + 1] = { a = artist, t = title, l = d.lyrics }; st:saveSetting("favs", favs); st:flush(); build(); K.info("Saved", 1) end } }} })
        end)
    end
    build = function()
        local items = { { text = "Search lyrics…", callback = function() K.form("Find lyrics", { { "Artist", "" }, { "Song title", "" } }, function(v) if v[1] ~= "" and v[2] ~= "" then find(v[1], v[2]) end end) end } }
        for i, f in ipairs(favs) do items[#items + 1] = { text = "★ " .. f.t, mandatory = f.a, callback = function() K.viewer(f.t .. " — " .. f.a, f.l, { font_size = 26 }) end,
            hold_callback = function() table.remove(favs, i); st:saveSetting("favs", favs); st:flush(); build() end } end
        if m then K.refill(m, "Lyrics (hold = remove)", items) else m = K.menu{ title = "Lyrics (hold = remove)", items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lyrics", is_doc_only = false }
