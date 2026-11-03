-- Music Charts: Today's top albums and tracks with colour cover art (Deezer), plus artist discographies (MusicBrainz)
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.musiccharts = function(on_close)
    local K = require("ktkit")
    local function albums(url, title)
        K.work("Loading charts…", function() return K.getJSON(url) end, function(d)
            local list = d and (d.data or (d.albums and d.albums.data)) or {}
            local sources = {}
            for i, a in ipairs(list) do
                local cover = a.cover_xl or a.cover_big or (a.album and (a.album.cover_xl or a.album.cover_big))
                if cover then
                    sources[#sources + 1] = { i .. ". " .. (a.title or "?"):sub(1, 40), get = function()
                        return cover, string.format("#%d %s — %s", i, a.title or "?", a.artist and a.artist.name or "?")
                    end }
                end
            end
            if #sources == 0 then K.info("Could not load the charts.") return end
            K.imageViewer{ title = title, color = K.C.purple, bg = K.BLACK, on_close = function() end, sources = sources }
        end)
    end
    local function discography(name)
        K.work("Searching MusicBrainz…", function()
            local a = K.getJSON("https://musicbrainz.org/ws/2/artist?fmt=json&limit=1&query=" .. K.urlencode(name), { ["User-Agent"] = "kobotools/2.0 (KOReader app)" })
            local art = a and a.artists and a.artists[1]
            if not art then return nil end
            local rg = K.getJSON("https://musicbrainz.org/ws/2/release-group?type=album&fmt=json&limit=100&artist=" .. art.id, { ["User-Agent"] = "kobotools/2.0 (KOReader app)" })
            return art, rg
        end, function(art, rg)
            if not art then K.info("Artist not found.") return end
            local groups = rg and rg["release-groups"] or {}
            table.sort(groups, function(p, q) return (p["first-release-date"] or "9999") < (q["first-release-date"] or "9999") end)
            local t = {}
            for _, g in ipairs(groups) do if #(g["secondary-types"] or {}) == 0 then t[#t + 1] = ((g["first-release-date"] or "????"):sub(1, 4)) .. "  " .. (g.title or "") end end
            K.viewer(art.name .. " — studio albums", (art.disambiguation and art.disambiguation ~= "" and ("(" .. art.disambiguation .. ")\n") or "") .. (art.country and ("Country: " .. art.country .. "\n\n") or "\n") .. (#t > 0 and table.concat(t, "\n") or "No albums listed."), { font_size = 26 })
        end)
    end
    K.menu{ title = "Music Charts", on_close = on_close, items = {
        { text = "Top albums (worldwide)", callback = function() albums("https://api.deezer.com/chart/0/albums?limit=40", "Top albums") end },
        { text = "Top tracks (worldwide)", callback = function() albums("https://api.deezer.com/chart/0/tracks?limit=40", "Top tracks") end },
        { text = "⌕ Artist discography…", callback = function() K.input("Artist name", "e.g. Radiohead, Björk", function(t) if t ~= "" then discography(t) end end) end },
    } }
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_musiccharts", is_doc_only = false }
