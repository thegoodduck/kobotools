-- kt_spotify: Spotify remote. Shows what's playing on your Spotify account (phone, computer, speaker)
-- with cover art, and controls it: play/pause, skip, volume, shuffle, seek, devices, repeat, up-next queue, playlists and
-- Liked Songs. The Kobo has no speaker; Spotify Connect plays on the chosen device.
-- Login: a setup page served by the Kobo on the local Wi-Fi (QR code) does the copy/paste on the phone.
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")

return function(on_close)
    local K = require("ktkit")
    local KT = package.loaded["kt_common"]
    local LuaSettings = require("luasettings")
    local NetworkMgr = require("ui/network/manager")
    local A = require("kspot_api")
    local Setup = require("kspot_setup")

    local dir = KT and KT.dataDir("spotify") or "/tmp"
    local store = LuaSettings:open(dir .. "/settings.lua")
    local api = A.new(store)
    local GREEN = K.rgb(0x1E, 0xB9, 0x54)

    local G             -- current K.game screen
    local closed = false
    local st = {}       -- last /me/player state
    local msg           -- status line text
    local cover = { url = nil, bb = nil }
    local setup         -- running setup server
    local poll_at = 0
    -- lyrics (lrclib.net) in place of the cover: .key = track uri, .data = kspot_lyrics result, .rect = box on screen
    local Lyr = require("kspot_lyrics")
    local Geom = require("ui/geometry")
    local lyr = { on = store:readSetting("lyrics") == true }
    local st_at = 0 -- when st was read: the lyrics move on between the 5 s polls
    local LYR_GREEN = K.rgb(0x0E, 0x7A, 0x36)
    local function clock() local ok, so = pcall(require, "socket"); return ok and so.gettime() or os.time() end

    local function freeCover() if cover.bb then pcall(function() cover.bb:free() end) end cover.bb, cover.url = nil, nil end
    local function stopSetup() if setup then setup.stop(); setup = nil end end
    local sleep -- sleep timer: { at = os.time() } or { track = uri }; nil = off
    local function quit()
        closed = true
        lyr.on = false
        if sleep then sleep = nil; K.keepAwake(false) end
        stopSetup()
        freeCover()
        store:flush()
        on_close()
    end

    local function fmt(ms)
        ms = math.floor((ms or 0) / 1000)
        return string.format("%d:%02d", math.floor(ms / 60), ms % 60)
    end

    local function item() return st.item end
    local function artists(it)
        if not it then return "" end
        if it.artists then
            local n = {}
            for _, a in ipairs(it.artists) do n[#n + 1] = a.name end
            return table.concat(n, ", ")
        end
        return it.show and it.show.name or ""
    end
    local function imageURL(it)
        local imgs = it and ((it.album and it.album.images) or it.images or (it.show and it.show.images))
        if type(imgs) ~= "table" or #imgs == 0 then return nil end
        -- smallest image that is still >= 300 px (Spotify lists 640, 300, 64)
        local best = imgs[1]
        for _, im in ipairs(imgs) do if (im.width or 0) >= 280 then best = im end end
        return best.url
    end

    local function loadCover()
        local url = imageURL(item())
        if url == cover.url then return end
        freeCover()
        cover.url = url
        if not url then return end
        local data = K.fetch(url, nil, 600000)
        if not data then return end
        local RenderImage = require("ui/renderimage")
        local ok, bb = pcall(RenderImage.renderImageData, RenderImage, data, #data, false)
        if ok and bb then cover.bb = bb end
    end

    local showPlayer, showSetup, syncButtons, showQueue -- defined below
    -- buttons that show the player's state (play/pause, shuffle, repeat)
    local REPEAT = { off = "Repeat", context = "Repeat ✓", track = "Repeat 1" }
    syncButtons = function()
        if not G or G.kind ~= "player" or not G.buttons[1] then return end
        pcall(function()
            K.setBtn(G.buttons[1][2], st.is_playing and "❚❚  Pause" or "▶  Play")
            K.setBtn(G.buttons[2][3], st.shuffle_state and "Shuffle ✓" or "Shuffle")
            K.setBtn(G.buttons[2][4], REPEAT[st.repeat_state or "off"] or "Repeat")
            K.setBtn(G.buttons[1][4], lyr.on and "Lyrics ✓" or "Lyrics")
        end)
    end
    -- sleep timer: pause the music after N minutes or when the current track ends. Holds the Kobo
    -- awake while set (AutoSuspend would otherwise sleep it first and the pause would never be sent).
    local checkSleep
    local function setSleep(v)
        if v and not sleep then K.keepAwake(true) elseif not v and sleep then K.keepAwake(false) end
        sleep = v
    end
    local function sleepNow()
        setSleep(nil)
        NetworkMgr:runWhenOnline(function()
            local ok, err = api:pause()
            if closed then return end
            if not ok then return K.info("Sleep timer: couldn't pause (" .. tostring(err) .. ")", 5) end
            K.info("☾  Sleep timer: music paused.", 3)
            UIManager:scheduleIn(1, function() if not closed and refreshState then refreshState() end end)
        end)
    end
    local refreshState
    checkSleep = function()
        if not sleep then return end
        if sleep.at then
            if os.time() >= sleep.at then sleepNow() end
            return
        end
        local it = st.item
        if not it or not st.is_playing then return end
        if it.uri ~= sleep.track then return sleepNow() end -- already on the next one
        local left = (it.duration_ms or 0) - (st.progress_ms or 0)
        if left < 7000 and not sleep.armed then
            sleep.armed = true
            local mark = sleep
            UIManager:scheduleIn(math.max(0.2, left / 1000 - 0.4), function() if sleep == mark and not closed then sleepNow() end end)
        end
    end
    local function pickSleep()
        local opts = { "15 minutes", "30 minutes", "45 minutes", "1 hour", "1.5 hours", "At the end of this track" }
        local mins = { 15, 30, 45, 60, 90 }
        if sleep then table.insert(opts, 1, "Turn the sleep timer off") end
        K.choose("Sleep timer · keep Spotify open on the Kobo", opts, function(i)
            if sleep then
                if i == 1 then setSleep(nil); K.info("Sleep timer off.", 2); return refreshState() end
                i = i - 1
            end
            if mins[i] then
                setSleep(nil); setSleep({ at = os.time() + mins[i] * 60 })
                UIManager:scheduleIn(mins[i] * 60 + 1, function() if not closed then checkSleep() end end)
                K.info("☾  Music pauses in " .. opts[i] .. ".", 2)
            else
                local it = st.item
                if not it or not it.uri then return K.info("Nothing is playing.", 2) end
                setSleep(nil); setSleep({ track = it.uri })
                K.info("☾  Music pauses when “" .. tostring(it.name) .. "” ends.", 3)
            end
            refreshState()
        end)
    end

    local function lyricsPos()
        local p = st.progress_ms or 0
        if st.is_playing then p = p + (clock() - st_at) * 1000 end
        local d = st.item and st.item.duration_ms
        if d and p > d then p = d end
        return p
    end
    -- repaint only the lyrics box (a small "ui" refresh, no full-screen flash)
    local function lyricsRefresh()
        local r = lyr.rect
        if closed or not G or G.kind ~= "player" or not lyr.on or not r then return end
        UIManager:setDirty(G.root, function() return "ui", Geom:new{ x = r.x, y = r.y, w = r.w, h = r.h } end)
    end
    local function lyricsTimer() lyricsRefresh() end
    local function lyricsFor(it)
        if not lyr.on then return end
        local key = it and it.uri
        if key == lyr.key then return end
        lyr.key = key
        if not it then lyr.data = nil return end
        lyr.data = { msg = "Looking for lyrics…" }
        UIManager:scheduleIn(0.3, function()
            if closed or lyr.key ~= key then return end
            local ok, d, err = pcall(Lyr.fetch, K, it)
            if not ok then d, err = nil, "Lyrics: " .. tostring(d) end
            if lyr.key ~= key then return end
            lyr.data = d or { msg = err or "No lyrics found." }
            lyricsRefresh()
        end)
    end
    -- "Next: song — artist" under the progress bar: the queue is read once per track change
    local upnext = {} -- .key (track + shuffle), .text, .rect
    local function upnextFor(it)
        local key = it and ((it.uri or "?") .. tostring(st.shuffle_state)) or nil
        if key == upnext.key then return end
        upnext.key, upnext.text = key, nil
        if not it then return end
        UIManager:scheduleIn(1.5, function()
            if closed or upnext.key ~= key then return end
            local ok, q = pcall(api.queue, api)
            if not ok or type(q) ~= "table" or upnext.key ~= key then return end
            local n = q[1]
            upnext.text = type(n) == "table" and n.name and (tostring(n.name) .. (artists(n) ~= "" and ("  —  " .. artists(n)) or "")) or nil
            local r = upnext.rect
            if upnext.text and r and G and G.kind == "player" then
                UIManager:setDirty(G.root, function() return "ui", Geom:new{ x = r.x, y = r.y, w = r.w, h = r.h } end)
            end
        end)
    end

    local function toggleLyrics()
        lyr.on = not lyr.on
        store:saveSetting("lyrics", lyr.on); store:flush()
        lyr.key, lyr.data, lyr.rect = nil, nil, nil
        UIManager:unschedule(lyricsTimer)
        if lyr.on then lyricsFor(st.item) end
        -- relabel after the tap has finished (rebuilding a button inside its own callback breaks its look)
        UIManager:scheduleIn(0.3, function() if not closed then syncButtons(); if G then G.redraw() end end end)
    end

    -- one round trip to Spotify; errors go to the status line, never thrown
    refreshState = function(after)
        NetworkMgr:runWhenOnline(function()
            local t, err = api:state()
            if closed or not G or G.kind ~= "player" then return end -- player no longer on screen
            if not t and not api:loggedIn() and G and not setup then
                -- refresh token revoked/expired: straight back to the phone setup
                local old = G
                G = nil
                UIManager:close(old.root)
                K.info(tostring(err or "Spotify login expired.") .. "\nLog in again from your phone.", 4)
                return showSetup()
            end
            if t then st = t; st_at = clock(); msg = nil; pcall(loadCover); syncButtons(); checkSleep(); lyricsFor(st.item); upnextFor(st.item) else msg = err end
            local zz = ""
            if sleep then zz = sleep.at and string.format("  ·  ☾ %d min", math.max(1, math.ceil((sleep.at - os.time()) / 60))) or "  ·  ☾ end of track" end
            if G then G.set((msg or (st.device and ("on " .. st.device.name .. (st.device.volume_percent and ("  ·  vol " .. st.device.volume_percent .. "%") or "")) or "Nothing playing")) .. zz); G.redraw() end
            if after then after() end
        end)
    end

    -- run an action, then re-read the player a moment later (Spotify applies commands asynchronously)
    local function act(fn)
        NetworkMgr:runWhenOnline(function()
            local ok, err = fn()
            if closed then return end
            if not ok then msg = err; if G then G.set(tostring(err)); G.redraw() end return end
            UIManager:scheduleIn(1, function() if not closed then refreshState() end end)
        end)
    end

    -- periodic refresh while open: every 5 s (progress bar, track changes from other devices)
    local function tick()
        if closed or not G or G.kind ~= "player" then return end -- stops with the player screen
        if os.time() >= poll_at then
            poll_at = os.time() + 5
            -- never pop "turn on Wi-Fi?" from the background tick: only the buttons may ask
            local online = true
            pcall(function() online = NetworkMgr:isConnected() and true or false end)
            if online then refreshState()
            elseif G then G.set("Wi-Fi is off · tap the cover to reconnect"); G.redraw() end
        end
        UIManager:scheduleIn(5, tick)
    end

    -- ---------------------------------------------------------------- pickers
    local function pickDevice()
        NetworkMgr:runWhenOnline(function()
            local list, err = api:devices()
            if not list then return K.info(err) end
            if #list == 0 then return K.info("No devices found. Open Spotify on your phone or computer first (same account).", 6) end
            local names = {}
            for i, d in ipairs(list) do names[i] = (d.is_active and "● " or "") .. d.name .. "  (" .. tostring(d.type) .. ")" end
            K.choose("Play on…", names, function(i) act(function() return api:transfer(list[i].id, true) end) end)
        end)
    end
    -- menus opened from the player; closed once something starts playing so the player shows
    local menus = {}
    local function closeMenus() for _, m in ipairs(menus) do UIManager:close(m) end menus = {} end
    local function menu(o) menus[#menus + 1] = K.menu(o) end
    local function playNow(fn) closeMenus(); act(fn) end
    -- hold a song in any list: add it to the queue (plays after the current song)
    local function queueHold(t)
        return function()
            NetworkMgr:runWhenOnline(function()
                local ok, err = api:addQueue(t.uri)
                if ok then K.info("Added to the queue:\n" .. tostring(t.name), 2); upnext.key = nil; upnextFor(st.item) else K.info(tostring(err)) end
            end)
        end
    end

    -- song count of a playlist: "items" since 2026, "tracks" before
    local function plCount(p)
        local box = type(p.items) == "table" and p.items or (type(p.tracks) == "table" and p.tracks)
        return box and tonumber(box.total) or nil
    end
    local function openPlaylist(p)
        NetworkMgr:runWhenOnline(function()
            local items = {
                { text = "▶  Play", callback = function() playNow(function() return api:play({ context_uri = p.uri }) end) end },
                { text = "⤮  Shuffle play", callback = function()
                    playNow(function() api:shuffle(true); return api:play({ context_uri = p.uri }) end) end },
            }
            -- the track list is a bonus: Spotify refuses it for some playlists (e.g. its own mixes)
            local list, why = nil, nil
            if p.id then list, why = api:playlistTracks(p.id) end
            if not list and why then items[#items + 1] = { text = "ⓘ  " .. tostring(why), callback = function() K.info(tostring(why), 6) end } end
            for i, it in ipairs(list or {}) do
                local t = type(it) == "table" and it.track
                if type(t) == "table" and t.uri then
                    items[#items + 1] = { text = tostring(t.name) .. "  —  " .. artists(t), hold_callback = queueHold(t), callback = function()
                        playNow(function() return api:play({ context_uri = p.uri, offset = { position = i - 1 } }) end) end }
                end
            end
            menu{ title = tostring(p.name), items = items }
        end)
    end
    local function pickPlaylist()
        NetworkMgr:runWhenOnline(function()
            local lists, total, raw = {}, 0, 0
            local function load()
                -- page by what Spotify sent (deleted playlists come back as nulls)
                local list, t = api:playlists(raw)
                if not list then return nil, t end
                total = t
                raw = raw + #list
                for _, p in ipairs(list) do if type(p) == "table" and p.uri then lists[#lists + 1] = p end end
                return #list
            end
            local n, err = load()
            if not n then return K.info(err) end
            if #lists == 0 then return K.info("No playlists on this account.") end
            local m
            local function build()
                local items = {}
                for _, p in ipairs(lists) do
                    items[#items + 1] = { text = tostring(p.name) .. (plCount(p) and ("  ·  " .. plCount(p)) or ""),
                        callback = function() openPlaylist(p) end,
                        hold_callback = function() playNow(function() return api:play({ context_uri = p.uri }) end) end }
                end
                if raw < total then
                    items[#items + 1] = { text = "More…  (" .. raw .. " of " .. total .. ")", callback = function()
                        NetworkMgr:runWhenOnline(function()
                            local first = #lists + 1
                            local got, e = load()
                            if not got then return K.info(e) end
                            if got == 0 then total = raw end
                            m:switchItemTable(nil, build(), math.min(first, #lists))
                        end)
                    end }
                end
                return items
            end
            menu{ title = "Playlists · " .. total .. " · hold to play", items = build() }
            m = menus[#menus]
        end)
    end
    -- add the playing song to one of your own (or collaborative) playlists
    local function addToPlaylist(it)
        NetworkMgr:runWhenOnline(function()
            local me = api:me()
            local list, err = api:allPlaylists()
            if not list then return K.info(err) end
            local items = {
                { text = "＋  New playlist…", callback = function()
                    K.input("New playlist", "name", function(name)
                        name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
                        if name == "" then return end
                        NetworkMgr:runWhenOnline(function()
                            local pl, e = api:createPlaylist(name)
                            if not pl or not pl.id then return K.info(tostring(e or "Spotify didn't make the playlist."), 6) end
                            local ok, e2 = api:addToPlaylist(pl.id, it.uri)
                            if not ok then return K.info(tostring(e2), 6) end
                            closeMenus()
                            K.info("＋  Made “" .. name .. "” with " .. tostring(it.name) .. " in it.", 3)
                        end)
                    end)
                end },
            }
            for _, p in ipairs(list) do
                if type(p) == "table" and p.id and (p.collaborative or not me or (type(p.owner) == "table" and p.owner.id == me.id)) then
                    items[#items + 1] = { text = "≡ " .. tostring(p.name), callback = function()
                        local ok, e = api:addToPlaylist(p.id, it.uri)
                        if not ok then return K.info(tostring(e), 6) end
                        closeMenus()
                        K.info("＋  Added to " .. tostring(p.name) .. ".", 2)
                    end }
                end
            end
            menu{ title = "Add to playlist", items = items }
        end)
    end
    -- Liked Songs, 50 at a time ("More…" loads the next page into the same list)
    local function pickLiked()
        NetworkMgr:runWhenOnline(function()
            local tracks, total = {}, 0
            local function load()
                local list, t = api:liked(#tracks)
                if not list then return nil, t end
                total = t
                for _, s in ipairs(list) do if type(s) == "table" and type(s.track) == "table" and s.track.uri then tracks[#tracks + 1] = s.track end end
                return #list
            end
            local n, err = load()
            if not n then return K.info(err) end
            if #tracks == 0 then return K.info("No Liked Songs yet.") end
            local m
            local function build()
                local uris, items = {}, {}
                for _, t in ipairs(tracks) do uris[#uris + 1] = t.uri end
                for i, t in ipairs(tracks) do
                    items[#items + 1] = { text = tostring(t.name) .. "  —  " .. artists(t), hold_callback = queueHold(t), callback = function()
                        -- Spotify plays at most a few hundred uris; start from the tapped song
                        local from = math.max(1, i - 50)
                        playNow(function() return api:play({ uris = { unpack(uris, from, math.min(#uris, from + 199)) }, offset = { position = i - from } }) end) end }
                end
                if #tracks < total then
                    items[#items + 1] = { text = "More…  (" .. #tracks .. " of " .. total .. ")", callback = function()
                        NetworkMgr:runWhenOnline(function()
                            local first = #tracks + 1
                            local got, e = load()
                            if not got then return K.info(e) end
                            if got == 0 then total = #tracks end
                            -- same list, opened at the first new song
                            m:switchItemTable(nil, build(), math.min(first, #tracks))
                        end)
                    end }
                end
                return items
            end
            menu{ title = "Liked Songs · " .. total .. " · hold to queue", items = build() }
            m = menus[#menus]
        end)
    end
    -- an album: play it, or start from one of its songs
    local function openAlbum(a)
        NetworkMgr:runWhenOnline(function()
            local items = {
                { text = "▶  Play album", callback = function() playNow(function() return api:play({ context_uri = a.uri }) end) end },
                { text = "⤮  Shuffle album", callback = function()
                    playNow(function() api:shuffle(true); return api:play({ context_uri = a.uri }) end) end },
            }
            -- in your library or not: one tap to change it
            local saved = a.id and api:albumSaved(a.id)
            if a.id and saved ~= nil then
                items[#items + 1] = { text = saved and "♥  In your albums · tap to remove" or "♡  Save to your albums", callback = function()
                    NetworkMgr:runWhenOnline(function()
                        local ok, err = api:saveAlbum(a.id, not saved)
                        if not ok then return K.info(tostring(err), 6) end
                        saved = not saved
                        K.info(saved and "♥  Saved to your albums." or "Removed from your albums.", 2)
                        closeMenus()
                    end)
                end }
            end
            for i, t in ipairs(a.id and api:albumTracks(a.id) or {}) do
                if type(t) == "table" and t.uri then
                    items[#items + 1] = { text = i .. ".  " .. tostring(t.name), hold_callback = queueHold(t), callback = function()
                        playNow(function() return api:play({ context_uri = a.uri, offset = { position = i - 1 } }) end) end }
                end
            end
            menu{ title = tostring(a.name) .. "  —  " .. artists(a), items = items }
        end)
    end
    -- albums saved to the library, 50 at a time
    local function pickAlbums()
        NetworkMgr:runWhenOnline(function()
            local albums, total = {}, 0
            local function load()
                local list, t = api:savedAlbums(#albums)
                if not list then return nil, t end
                total = t
                for _, s in ipairs(list) do if type(s) == "table" and type(s.album) == "table" and s.album.uri then albums[#albums + 1] = s.album end end
                return #list
            end
            local n, err = load()
            if not n then return K.info(err) end
            if #albums == 0 then return K.info("No saved albums yet. Save one in the Spotify app with ♡.") end
            local m
            local function build()
                local items = {}
                for _, a in ipairs(albums) do
                    items[#items + 1] = { text = "◉ " .. tostring(a.name) .. "  —  " .. artists(a), callback = function() openAlbum(a) end,
                        hold_callback = function() playNow(function() return api:play({ context_uri = a.uri }) end) end }
                end
                if #albums < total then
                    items[#items + 1] = { text = "More…  (" .. #albums .. " of " .. total .. ")", callback = function()
                        NetworkMgr:runWhenOnline(function()
                            local first = #albums + 1
                            local got, e = load()
                            if not got then return K.info(e) end
                            if got == 0 then total = #albums end
                            m:switchItemTable(nil, build(), math.min(first, #albums))
                        end)
                    end }
                end
                return items
            end
            menu{ title = "Your albums · " .. total .. " · hold to play", items = build() }
            m = menus[#menus]
        end)
    end
    -- recently played: tap to play from that song on, hold to queue it
    local function pickRecent()
        NetworkMgr:runWhenOnline(function()
            local list, err = api:recent()
            if not list then return K.info(err, 6) end
            local tracks, seen = {}, {}
            for _, s in ipairs(list) do
                local t = type(s) == "table" and s.track
                if type(t) == "table" and t.uri and not seen[t.uri] then seen[t.uri] = true; tracks[#tracks + 1] = t end
            end
            if #tracks == 0 then return K.info("Nothing played recently.") end
            local uris = {}
            for _, t in ipairs(tracks) do uris[#uris + 1] = t.uri end
            local items = {}
            for i, t in ipairs(tracks) do
                items[#items + 1] = { text = tostring(t.name) .. "  —  " .. artists(t), hold_callback = queueHold(t), callback = function()
                    playNow(function() return api:play({ uris = uris, offset = { position = i - 1 } }) end) end }
            end
            menu{ title = "Recently played · hold to queue", items = items }
        end)
    end
    -- an artist: their popular songs (Spotify's artist radio is the context)
    local function openArtist(ar)
        NetworkMgr:runWhenOnline(function()
            local items = {
                { text = "▶  Play " .. tostring(ar.name), callback = function() playNow(function() return api:play({ context_uri = ar.uri }) end) end },
            }
            if ar.id then
                items[#items + 1] = { text = "◉  Albums & singles…", callback = function()
                    NetworkMgr:runWhenOnline(function()
                        local list, err = api:artistAlbums(ar.id)
                        if not list then return K.info(tostring(err), 6) end
                        local al, seen = {}, {}
                        for _, a in ipairs(list) do
                            -- the same record often comes back once per market: keep the first
                            local key = type(a) == "table" and (tostring(a.name):lower() .. "|" .. tostring(a.album_type))
                            if key and a.uri and not seen[key] then
                                seen[key] = true
                                local year = type(a.release_date) == "string" and a.release_date:sub(1, 4) or ""
                                al[#al + 1] = { text = (a.album_type == "single" and "♪ " or "◉ ") .. tostring(a.name) .. (year ~= "" and ("  ·  " .. year) or ""),
                                    callback = function() openAlbum(a) end,
                                    hold_callback = function() playNow(function() return api:play({ context_uri = a.uri }) end) end }
                            end
                        end
                        if #al == 0 then return K.info("No albums found for " .. tostring(ar.name) .. ".") end
                        menu{ title = tostring(ar.name) .. " · albums · hold to play", items = al }
                    end)
                end }
            end
            local top = ar.id and api:artistTop(ar.id, ar.name) or {}
            local uris = {}
            for _, t in ipairs(top) do if type(t) == "table" and t.uri then uris[#uris + 1] = t.uri end end
            local i = 0
            for _, t in ipairs(top) do
                if type(t) == "table" and t.uri then
                    i = i + 1
                    local pos = i - 1
                    items[#items + 1] = { text = "♪ " .. tostring(t.name) .. ((type(t.album) == "table" and t.album.name) and ("  ·  " .. tostring(t.album.name)) or ""),
                        hold_callback = queueHold(t), callback = function()
                        playNow(function() return api:play({ uris = uris, offset = { position = pos } }) end) end }
                end
            end
            menu{ title = tostring(ar.name) .. " · popular", items = items }
        end)
    end
    -- artists you follow: tap to open, hold to play
    local function pickFollowed()
        NetworkMgr:runWhenOnline(function()
            local list, err = api:followedArtists()
            if not list then return K.info(err, 6) end
            local items = {}
            for _, ar in ipairs(list) do
                if type(ar) == "table" and ar.uri then
                    items[#items + 1] = { text = "◆ " .. tostring(ar.name), callback = function() openArtist(ar) end,
                        hold_callback = function() playNow(function() return api:play({ context_uri = ar.uri }) end) end }
                end
            end
            if #items == 0 then return K.info("You don't follow any artists yet.") end
            menu{ title = "Artists you follow · hold to play", items = items }
        end)
    end
    -- your most played songs or artists over three spans of time
    local function pickTop()
        local SPANS = { { "short_term", "last 4 weeks" }, { "medium_term", "last 6 months" }, { "long_term", "all time" } }
        local opts, what = {}, {}
        for _, kind in ipairs({ "tracks", "artists" }) do
            for _, sp in ipairs(SPANS) do
                opts[#opts + 1] = (kind == "tracks" and "♪  Top songs · " or "◆  Top artists · ") .. sp[2]
                what[#what + 1] = { kind, sp[1], sp[2] }
            end
        end
        K.choose("Your top", opts, function(i)
            local kind, range, label = what[i][1], what[i][2], what[i][3]
            NetworkMgr:runWhenOnline(function()
                local list, err = api:top(kind, range)
                if not list then return K.info(tostring(err), 6) end
                local items = {}
                if kind == "tracks" then
                    local uris = {}
                    for _, t in ipairs(list) do if type(t) == "table" and t.uri then uris[#uris + 1] = t end end
                    if #uris == 0 then return K.info("Spotify has no top songs for you yet (" .. label .. ").") end
                    local all = {}
                    for _, t in ipairs(uris) do all[#all + 1] = t.uri end
                    items[1] = { text = "▶  Play them all", callback = function() playNow(function() return api:play({ uris = all }) end) end }
                    for n, t in ipairs(uris) do
                        items[#items + 1] = { text = n .. ".  " .. tostring(t.name) .. "  —  " .. artists(t), hold_callback = queueHold(t), callback = function()
                            playNow(function() return api:play({ uris = all, offset = { position = n - 1 } }) end) end }
                    end
                    menu{ title = "Top songs · " .. label, items = items }
                else
                    for n, ar in ipairs(list) do
                        if type(ar) == "table" and ar.uri then
                            items[#items + 1] = { text = n .. ".  " .. tostring(ar.name), callback = function() openArtist(ar) end,
                                hold_callback = function() playNow(function() return api:play({ context_uri = ar.uri }) end) end }
                        end
                    end
                    if #items == 0 then return K.info("Spotify has no top artists for you yet (" .. label .. ").") end
                    menu{ title = "Top artists · " .. label, items = items }
                end
            end)
        end)
    end
    -- podcasts: a show's episodes, newest first; an episode carries on where you left it
    local function minutes(ms) return math.max(1, math.floor((tonumber(ms) or 0) / 60000 + 0.5)) .. " min" end
    local function openShow(show)
        NetworkMgr:runWhenOnline(function()
            local eps, total = {}, 0
            local function load()
                local list, t = api:showEpisodes(show.id, #eps)
                if not list then return nil, t end
                total = t
                for _, e in ipairs(list) do if type(e) == "table" and e.uri then eps[#eps + 1] = e end end
                return #list
            end
            local n, err = load()
            if not n then return K.info(err) end
            if #eps == 0 then return K.info("No episodes to play.") end
            local m
            local function build()
                local items = {}
                for _, e in ipairs(eps) do
                    local rp = type(e.resume_point) == "table" and e.resume_point or {}
                    local mark, from = "", nil
                    if rp.fully_played then mark = "✓ "
                    elseif (tonumber(rp.resume_position_ms) or 0) > 0 then
                        mark = "◐ "
                        from = tonumber(rp.resume_position_ms)
                    end
                    local when = type(e.release_date) == "string" and e.release_date or ""
                    items[#items + 1] = { text = mark .. tostring(e.name) .. "  ·  " .. when .. "  ·  " .. minutes(e.duration_ms),
                        hold_callback = queueHold(e), callback = function()
                        playNow(function() return api:play({ uris = { e.uri }, position_ms = from }) end) end }
                end
                if #eps < total then
                    items[#items + 1] = { text = "More…  (" .. #eps .. " of " .. total .. ")", callback = function()
                        NetworkMgr:runWhenOnline(function()
                            local first = #eps + 1
                            local got, e = load()
                            if not got then return K.info(e) end
                            if got == 0 then total = #eps end
                            m:switchItemTable(nil, build(), math.min(first, #eps))
                        end)
                    end }
                end
                return items
            end
            menu{ title = tostring(show.name), items = build() }
            m = menus[#menus]
        end)
    end
    local function pickShows()
        NetworkMgr:runWhenOnline(function()
            local list, err = api:shows()
            if not list then return K.info(err) end
            local items = {}
            for _, s2 in ipairs(list) do
                local show = type(s2) == "table" and s2.show
                if type(show) == "table" and show.id then
                    items[#items + 1] = { text = "◎ " .. tostring(show.name) .. (show.publisher and ("  —  " .. tostring(show.publisher)) or ""),
                        callback = function() openShow(show) end }
                end
            end
            if #items == 0 then return K.info("No podcasts saved yet. Follow one in the Spotify app.") end
            menu{ title = "Your podcasts", items = items }
        end)
    end

    local function search(q)
        q = tostring(q or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if q == "" then return end
        store:saveSetting("last_search", q); store:flush()
        NetworkMgr:runWhenOnline(function()
            local r, err = api:search(q)
            if not r then return K.info(err) end
            local tracks = {}
            for _, t in ipairs((r.tracks and r.tracks.items) or {}) do if type(t) == "table" and t.uri then tracks[#tracks + 1] = t end end
            local moreSongs = r.tracks and (r.tracks.next ~= nil and r.tracks.next ~= false) or false
            local m
            local function build()
                local items, uris = {}, {}
                for _, t in ipairs(tracks) do uris[#uris + 1] = t.uri end
                for i, t in ipairs(tracks) do
                    items[#items + 1] = { text = "♪ " .. tostring(t.name) .. "  —  " .. artists(t), hold_callback = queueHold(t), callback = function()
                        playNow(function() return api:play({ uris = uris, offset = { position = i - 1 } }) end) end }
                end
                if moreSongs and #tracks < 50 then
                    items[#items + 1] = { text = "♪  More songs…  (" .. #tracks .. " so far)", callback = function()
                        NetworkMgr:runWhenOnline(function()
                            local first = #tracks + 1
                            local r2, e = api:search(q, "track", #tracks)
                            if not r2 then return K.info(tostring(e)) end
                            local got = 0
                            for _, t in ipairs((r2.tracks and r2.tracks.items) or {}) do
                                if type(t) == "table" and t.uri then tracks[#tracks + 1] = t; got = got + 1 end
                            end
                            moreSongs = got > 0 and r2.tracks.next ~= nil and r2.tracks.next ~= false
                            if m then m:switchItemTable(nil, build(), math.min(first, #tracks)) end
                        end)
                    end }
                end
                for n, ar in ipairs((r.artists and r.artists.items) or {}) do
                    if n > 5 then break end
                    if type(ar) == "table" and ar.uri then
                        items[#items + 1] = { text = "◆ " .. tostring(ar.name) .. "  (artist)", callback = function() openArtist(ar) end }
                    end
                end
                for _, a in ipairs((r.albums and r.albums.items) or {}) do
                    if type(a) == "table" and a.uri then
                        items[#items + 1] = { text = "◉ " .. tostring(a.name) .. "  —  " .. artists(a), callback = function() openAlbum(a) end,
                            hold_callback = function() playNow(function() return api:play({ context_uri = a.uri }) end) end }
                    end
                end
                for _, p in ipairs((r.playlists and r.playlists.items) or {}) do
                    if type(p) == "table" and p.uri then -- Spotify returns null entries here sometimes
                        items[#items + 1] = { text = "≡ " .. tostring(p.name), callback = function() openPlaylist(p) end }
                    end
                end
                return items
            end
            local items = build()
            if #items == 0 then return K.info("Nothing found for “" .. q .. "”.") end
            menu{ title = "“" .. q .. "” · hold a ♪ song to queue it", items = items }
            m = menus[#menus]
        end)
    end
    local function askSearch()
        K.input("Search Spotify", "song, artist, album or playlist", search, store:readSetting("last_search"))
    end

    -- what plays next (Spotify's queue: explicit queue first, then the playlist/album)
    function showQueue()
        NetworkMgr:runWhenOnline(function()
            local q, err = api:queue()
            if not q then return K.info(tostring(err)) end
            -- a list: tap a song to skip forward to it, hold it to see the album
            local items = {}
            for i, t in ipairs(q) do
                if i > 30 then break end
                if type(t) == "table" then
                    items[#items + 1] = { text = string.format("%d.  %s  —  %s", i, tostring(t.name or "?"), artists(t)), callback = function()
                        if i > 10 then return K.info("That's " .. i .. " songs ahead. Skip with ▶▶, or search for it and play it.", 4) end
                        playNow(function()
                            local ok, err
                            for _ = 1, i do ok, err = api:next(); if not ok then break end end
                            return ok, err
                        end)
                    end }
                end
            end
            if #items == 0 then return K.info("Nothing queued after this track.", 3) end
            menu{ title = "Up next · tap a song to skip to it", items = items }
        end)
    end
    -- ---------------------------------------------------------------- player screen
    function showPlayer()
        stopSetup()
        local function volume(d)
            local v = (st.device and st.device.volume_percent) or 50
            act(function() return api:volume(v + d) end)
        end
        G = K.game{
            title = "Spotify", color = GREEN, on_close = quit,
            rows = {
                { { text = "◀◀", callback = function() act(function() return api:prev() end) end },
                  { text = "▶  Play", callback = function()
                      act(function() if st.is_playing then return api:pause() end return api:play() end) end },
                  { text = "▶▶", callback = function() act(function() return api:next() end) end },
                  { text = "Lyrics", callback = function() toggleLyrics() end } },
                { { text = "Vol −", callback = function() volume(-10) end },
                  { text = "Vol +", callback = function() volume(10) end },
                  { text = "Shuffle", callback = function() act(function() return api:shuffle(not st.shuffle_state) end) end },
                  { text = "Repeat", callback = function()
                      local nxt = ({ off = "context", context = "track", track = "off" })[st.repeat_state or "off"] or "off"
                      act(function() return api:setRepeat(nxt) end) end },
                  { text = "Devices", callback = pickDevice } },
                { { text = "Playlists", callback = pickPlaylist },
                  { text = "Liked", callback = pickLiked },
                  { text = "Search", callback = askSearch },
                  { text = "Up next", callback = showQueue },
                  { text = "⋯", callback = function()
                      local it = item()
                      local id = it and it.type ~= "episode" and type(it.uri) == "string" and it.uri:match("^spotify:track:(.+)$")
                      local opts = { "Your albums", "Recently played", "Your podcasts", "Artists you follow", "Your top songs & artists", sleep and "☾  Sleep timer (on)" or "☾  Sleep timer", "Refresh now", "Log out of Spotify" }
                      if id then
                          table.insert(opts, 1, "♥  Like / unlike “" .. tostring(it.name) .. "”")
                          table.insert(opts, 2, "＋  Add “" .. tostring(it.name) .. "” to a playlist…")
                      end
                      K.choose("Spotify", opts, function(i)
                          if id then
                              if i == 2 then return addToPlaylist(it) end
                              i = i > 2 and i - 2 or i - 1
                          end
                          if i == 0 then
                              NetworkMgr:runWhenOnline(function()
                                  local saved = api:isSaved(id)
                                  local ok, err = api:save(id, not saved)
                                  if not ok then return K.info(tostring(err), 6) end
                                  K.info(saved and "Removed from Liked Songs." or "♥  Added to Liked Songs.", 2)
                              end)
                          elseif i == 1 then pickAlbums()
                          elseif i == 2 then pickRecent()
                          elseif i == 3 then pickShows()
                          elseif i == 4 then pickFollowed()
                          elseif i == 5 then pickTop()
                          elseif i == 6 then pickSleep()
                          elseif i == 7 then refreshState()
                          else K.confirm("Log out of Spotify on this Kobo?", function() api:logout(); G.exit() end) end
                      end)
                  end } },
            },
            paint = function(bb, x, y, w, h)
                K.fill(bb, x, y, w, h, K.WHITE)
                local it = item()
                local pad = math.floor(w * 0.06)
                local side = math.min(w - 2 * pad, h - 330)
                local cx = x + math.floor((w - side) / 2)
                G.ox, G.oy = x, y -- taps arrive relative to the board; paint works in screen coordinates
                UIManager:unschedule(lyricsTimer)
                if lyr.on and side > 60 then
                    -- text, not a picture: the box takes the full width
                    local r = { x = x + pad, y = y + pad, w = w - 2 * pad, h = side }
                    lyr.rect = r
                    local data = lyr.data or { msg = it and "Looking for lyrics…" or "Lyrics show here while a song plays." }
                    local ok, nxt = pcall(Lyr.paint, K, bb, data, r.x, r.y, r.w, r.h, lyricsPos(), LYR_GREEN)
                    if not ok then logger.warn("kt_spotify lyrics:", nxt)
                    elseif nxt and st.is_playing then
                        -- wake up for the next line (never faster than ~1 s on e-ink)
                        UIManager:scheduleIn(math.max(1.2, (nxt - lyricsPos()) / 1000 + 0.1), lyricsTimer)
                    end
                elseif cover.bb and side > 60 then
                    -- scale the cover into the square
                    local ok, sc = pcall(function() return cover.bb:scale(side, side) end)
                    if ok and sc then bb:blitFrom(sc, cx, y + pad, 0, 0, side, side); sc:free()
                    else K.fill(bb, cx, y + pad, side, side, K.C.lgreen) end
                elseif side > 60 then
                    K.rrect(bb, cx, y + pad, side, side, K.C.lgreen, 24)
                    K.drawText(bb, "♫", math.floor(side / 3), cx, y + pad, side, side, GREEN, true)
                end
                local ty = y + pad + math.max(side, 0) + 24
                if not it then
                    K.drawText(bb, msg or "Nothing playing", 34, x, ty, w, 50, K.BLACK, true)
                    K.drawText(bb, "Start Spotify on a phone or computer, or tap Devices / Playlists.", 24, x, ty + 60, w, 40, K.GRAY)
                    return
                end
                K.drawText(bb, it.name or "", 36, x + pad, ty, w - 2 * pad, 50, K.BLACK, true)
                -- the artist and album lines open their pages (a › says so)
                local ar1 = type(it.artists) == "table" and type(it.artists[1]) == "table" and it.artists[1].uri and it.artists[1] or nil
                local alb = type(it.album) == "table" and it.album.uri and it.album or nil
                if alb and type(alb.artists) ~= "table" then alb.artists = it.artists end
                K.drawText(bb, artists(it) .. (ar1 and "  ›" or ""), 28, x + pad, ty + 56, w - 2 * pad, 40, K.DARK)
                local album = it.album and it.album.name or ""
                if album ~= "" then K.drawText(bb, album .. (alb and "  ›" or ""), 24, x + pad, ty + 98, w - 2 * pad, 36, K.GRAY) end
                G.links = { artist = ar1 and { y1 = ty + 50, y2 = ty + 96, obj = ar1 }, album = alb and { y1 = ty + 96, y2 = ty + 122, obj = alb } }
                -- progress bar (tap it to seek)
                local by = ty + 150
                local bw = w - 2 * pad
                local dur = it.duration_ms or 0
                local pos = st.progress_ms or 0
                K.rrect(bb, x + pad, by, bw, 14, K.GRAY_E, 7)
                if dur > 0 then K.rrect(bb, x + pad, by, math.max(14, math.floor(bw * math.min(1, pos / dur))), 14, GREEN, 7) end
                K.drawTextL(bb, fmt(pos), 22, x + pad, by + 22, K.DARK)
                local d = fmt(dur)
                K.drawTextL(bb, d, 22, x + pad + bw - K.textWidth(d, 22), by + 22, K.DARK)
                local flags = (st.is_playing and "▶ playing" or "❚❚ paused") .. (st.shuffle_state and "   ·   shuffle" or "")
                K.drawText(bb, flags, 22, x, by + 20, w, 30, K.GRAY)
                upnext.rect = { x = x + pad, y = by + 54, w = w - 2 * pad, h = 30 }
                if upnext.text then
                    local t, mw = "Next: " .. upnext.text, w - 2 * pad
                    if K.textWidth(t, 22) > mw then
                        local chars = {}
                        for ch in t:gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
                        repeat chars[#chars] = nil; t = table.concat(chars) .. "…" until #chars == 0 or K.textWidth(t, 22) <= mw
                    end
                    K.drawText(bb, t, 22, x + pad, by + 54, mw, 30, K.DARK)
                end
                G.seekbar = { x = x + pad, y = by - 30, w = bw, h = 74, dur = dur }
            end,
            tap = function(tx, ty)
                tx, ty = tx + (G and G.ox or 0), ty + (G and G.oy or 0)
                local r = lyr.on and lyr.rect
                if r and tx >= r.x and tx <= r.x + r.w and ty >= r.y and ty <= r.y + r.h and lyr.data and lyr.data.plain then
                    lyr.data.page = lyr.data.next_page or 1
                    return lyricsRefresh()
                end
                local ln = G and G.links
                if ln then
                    if ln.artist and ty >= ln.artist.y1 and ty < ln.artist.y2 then return openArtist(ln.artist.obj) end
                    if ln.album and ty >= ln.album.y1 and ty < ln.album.y2 then return openAlbum(ln.album.obj) end
                end
                local sb = G and G.seekbar
                if sb and ty < sb.y - 160 then G.set("Refreshing…"); G.redraw(); return refreshState() end
                if sb and sb.dur > 0 and tx >= sb.x and tx <= sb.x + sb.w and ty >= sb.y and ty <= sb.y + sb.h then
                    local ms = (tx - sb.x) / sb.w * sb.dur
                    st.progress_ms = ms
                    G.redraw()
                    act(function() return api:seek(ms) end)
                end
            end,
        }
        G.kind = "player"
        G.show(); syncButtons()
        G.set("Loading…")
        poll_at = 0
        tick()
    end

    -- ---------------------------------------------------------------- setup screen
    function showSetup()
        local ip = Setup.localIP()
        local srv, err = Setup.start({
            redirect = A.REDIRECT, client_id = api:clientId(),
            login = function(cid) return api:beginLogin(cid) end,
            code = function(text) return api:finishLogin(text) end,
        }, A.urldecode)
        setup = srv
        local url = ip and ("http://" .. ip .. ":" .. Setup.PORT .. "/") or nil
        local S = K.game{
            title = "Spotify · set up", color = GREEN, on_close = quit,
            rows = { { { text = "Check again", callback = function() if setup and setup.poll() then end end },
                       { text = "Exit", callback = function() if G then G.exit() end end } } },
            paint = function(bb, x, y, w, h)
                K.fill(bb, x, y, w, h, K.WHITE)
                local pad = 40
                local yy = y + 20
                yy = yy + K.drawWrapped(bb, "Control Spotify from your Kobo. Set it up from your phone (Spotify Premium is needed to control playback):", 28, x + pad, yy, w - 2 * pad, K.BLACK) + 20
                if not srv then
                    K.drawWrapped(bb, "Could not start the setup page: " .. tostring(err), 26, x + pad, yy, w - 2 * pad, K.C.red)
                    return
                end
                if not url then
                    K.drawWrapped(bb, "Connect the Kobo to Wi-Fi, then exit and open Spotify again.", 26, x + pad, yy, w - 2 * pad, K.C.red)
                    return
                end
                yy = yy + K.drawWrapped(bb, "1. Put your phone on the same Wi-Fi.  2. Scan this code (or type the address) and follow the page.", 26, x + pad, yy, w - 2 * pad, K.DARK) + 24
                local ok, made, qr = pcall(function() return require("ffi/qrencode").qrcode(url) end) -- returns true, matrix
                if ok and made and type(qr) == "table" then
                    local n = #qr
                    local m = math.floor(math.min(w - 2 * pad, h - (yy - y) - 140) * 0.8 / n)
                    local qx = x + math.floor((w - m * n) / 2)
                    K.fill(bb, qx - 20, yy - 20, m * n + 40, m * n + 40, K.WHITE)
                    for cxx, col in ipairs(qr) do
                        for cyy, val in ipairs(col) do
                            if val > 0 then bb:paintRect(qx + (cxx - 1) * m, yy + (cyy - 1) * m, m, m, K.BLACK) end
                        end
                    end
                    yy = yy + m * n + 30
                end
                K.drawText(bb, url, 32, x, yy, w, 44, GREEN, true)
                K.drawText(bb, "This screen moves on by itself when you're logged in.", 22, x, yy + 56, w, 30, K.GRAY)
            end,
        }
        G = S
        S.show()
        S.set(url and "Waiting for your phone…" or "No Wi-Fi")
        local function serve()
            if closed or setup ~= srv or not srv then return end
            local done = false
            local ok, e = pcall(function() done = srv.poll() end)
            if not ok then logger.warn("kt_spotify serve:", e) end
            if done then
                stopSetup()
                UIManager:scheduleIn(1, function()
                    if closed then return end
                    UIManager:close(S.root)
                    showPlayer()
                end)
                return
            end
            UIManager:scheduleIn(1, serve)
        end
        if srv then serve() end
    end

    -- G.exit() on the player after "Log out" -> quit(); re-opening shows setup. Start:
    if api:loggedIn() then showPlayer() else
        NetworkMgr:runWhenOnline(function() if not closed then showSetup() end end)
    end
end
