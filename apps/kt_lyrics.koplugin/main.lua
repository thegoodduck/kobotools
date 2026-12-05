-- Lyrics Finder: Look up song lyrics by artist and title (lrclib.net, lyrics.ovh) and keep favourites
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.lyrics = function(on_close)
    local K = require("ktkit")
    local st = K.settings("lyrics")
    local favs = st:readSetting("favs") or {}
    local m
    local build
    -- lrclib.net first (search: forgiving about spelling; the artist may be left empty), lyrics.ovh as a fallback.
    -- Returns a list of { lyrics, artist, title, n }: one per artist (n = versions found), most common first.
    local function lookup(artist, title)
        local q = artist ~= "" and ("track_name=" .. K.urlencode(title) .. "&artist_name=" .. K.urlencode(artist)) or ("q=" .. K.urlencode(title))
        local list = K.getJSON("https://lrclib.net/api/search?" .. q)
        local groups, order = {}, {}
        if type(list) == "table" then
            for i, c in ipairs(list) do
                if type(c) == "table" and type(c.plainLyrics) == "string" and c.plainLyrics ~= "" then
                    local an = tostring(c.artistName or "?")
                    -- "The Eagles", "Eagles, The" and "Eagles" are one artist
                    local key = an:lower():gsub("^the ", ""):gsub(", the$", ""):gsub("%W", "")
                    local g = groups[key]
                    if not g then
                        g = { lyrics = c.plainLyrics, artist = an, title = tostring(c.trackName or title), n = 0, first = i }
                        groups[key] = g; order[#order + 1] = g
                    end
                    g.n = g.n + 1
                    -- the plainest name stands for the group ("Song", not "Song [Remastered 2006]")
                    local tn = tostring(c.trackName or "")
                    if tn ~= "" and #tn < #g.title then g.title, g.lyrics = tn, c.plainLyrics end
                end
            end
        end
        table.sort(order, function(x, y) if x.n ~= y.n then return x.n > y.n end return x.first < y.first end)
        if #order > 0 or artist == "" then return order end
        local d = K.getJSON("https://api.lyrics.ovh/v1/" .. K.urlencode(artist) .. "/" .. K.urlencode(title))
        if type(d) == "table" and type(d.lyrics) == "string" and d.lyrics ~= "" then return { { lyrics = d.lyrics, artist = artist, title = title } } end
        return {}
    end
    local function show(d)
        local artist, title = d.artist, d.title
        local text = d.lyrics:gsub("\r", "")
        K.viewer(title .. " — " .. artist, text, { font_size = 26, buttons = {{ { text = "★ Save", callback = function()
            favs[#favs + 1] = { a = artist, t = title, l = text }; st:saveSetting("favs", favs); st:flush(); build(); K.info("Saved", 1) end } }} })
    end
    local function find(artist, title)
        K.work("Searching lyrics…", function() return lookup(artist, title) end, function(found)
            if type(found) ~= "table" or #found == 0 then K.info("No lyrics found for " .. (artist ~= "" and (artist .. " – ") or "") .. title) return end
            if #found == 1 or artist ~= "" then return show(found[1]) end
            -- only a title: several songs share it, ask which one (most versions first)
            local opts = {}
            for i, g in ipairs(found) do
                if i > 12 then break end
                opts[i] = g.artist .. " — " .. g.title .. (g.n > 1 and ("  (" .. g.n .. " versions)") or "")
            end
            K.choose("Which “" .. title .. "”?", opts, function(i) show(found[i]) end)
        end)
    end
    build = function()
        local items = { { text = "Search lyrics…", callback = function() K.form("Find lyrics", { { "Song title", "" }, { "Artist (optional)", "" } }, function(v) if v[1] ~= "" then find(v[2], v[1]) end end, "Search") end } }
        for i, f in ipairs(favs) do items[#items + 1] = { text = "★ " .. f.t, mandatory = f.a, callback = function() K.viewer(f.t .. " — " .. f.a, f.l, { font_size = 26 }) end,
            hold_callback = function() table.remove(favs, i); st:saveSetting("favs", favs); st:flush(); build() end } end
        if m then K.refill(m, "Lyrics (hold = remove)", items) else m = K.menu{ title = "Lyrics (hold = remove)", items = items, on_close = on_close } end
    end
    build()
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_lyrics", is_doc_only = false }
