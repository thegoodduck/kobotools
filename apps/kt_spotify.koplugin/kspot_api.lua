-- kt_spotify: Spotify Web API client (Authorization Code + PKCE, no client secret).
-- Controls playback on the user's other devices (Spotify Connect); the Kobo itself plays nothing.
-- Playback control needs Spotify Premium; reading playlists works on any account.
local logger = require("logger")

local A = {}
A.REDIRECT = "http://127.0.0.1:8888/callback"
A.SCOPES = "user-read-playback-state user-modify-playback-state user-read-currently-playing "
    .. "playlist-read-private playlist-read-collaborative user-library-read user-library-modify user-read-recently-played "
    .. "playlist-modify-private playlist-modify-public user-read-playback-position user-follow-read user-top-read"
local ACCOUNTS = "https://accounts.spotify.com"
local API = "https://api.spotify.com/v1"

-- ------------------------------------------------------------------ helpers
local function urlencode(s)
    return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end
A.urlencode = urlencode
function A.urldecode(s)
    s = tostring(s or ""):gsub("+", " ")
    return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end
local function form(t)
    local out = {}
    for k, v in pairs(t) do out[#out + 1] = urlencode(k) .. "=" .. urlencode(v) end
    table.sort(out)
    return table.concat(out, "&")
end
A.form = form

local function randomBytes(n)
    local f = io.open("/dev/urandom", "rb")
    if f then local b = f:read(n); f:close(); if b and #b == n then return b end end
    local t = {}
    for i = 1, n do t[i] = string.char(math.random(0, 255)) end
    return table.concat(t)
end

-- RFC 7636: verifier = 64 chars of [A-Za-z0-9-._~]; challenge = base64url(sha256(verifier))
local VCHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
function A.newVerifier()
    local b = randomBytes(64)
    return (b:gsub(".", function(c) local i = c:byte() % #VCHARS + 1; return VCHARS:sub(i, i) end))
end
function A.challenge(verifier)
    local sha = require("ffi/sha2")
    local b64 = sha.bin_to_base64(sha.hex_to_bin(sha.sha256(verifier)))
    return (b64:gsub("+", "-"):gsub("/", "_"):gsub("=", ""))
end

function A.authorizeURL(client_id, verifier, state)
    return ACCOUNTS .. "/authorize?" .. form{
        client_id = client_id, response_type = "code", redirect_uri = A.REDIRECT,
        code_challenge_method = "S256", code_challenge = A.challenge(verifier),
        scope = A.SCOPES, state = state or "kt",
    }
end

-- The address the browser ended on after login (or just the code) -> code, error
function A.codeFrom(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local err = text:match("[?&]error=([^&#]+)")
    if err then return nil, A.urldecode(err) end
    local code = text:match("[?&]code=([^&#]+)")
    if code then return A.urldecode(code) end
    if text:match("^[%w%-_]+$") and #text > 40 then return text end
    return nil, "no code found in that address"
end

-- Raw HTTPS request. Returns status, body (string), headers; or nil, err. Never throws.
function A.request(method, url, headers, body)
    local ok, code, rbody, rh = pcall(function()
        local https = require("ssl.https")
        local ltn12 = require("ltn12")
        local socketutil = require("socketutil")
        local hdrs = { ["User-Agent"] = "kobotools-spotify/1.0", ["Accept-Encoding"] = "identity" }
        for k, v in pairs(headers or {}) do hdrs[k] = v end
        local sink = {}
        local req = { url = url, method = method, headers = hdrs, sink = ltn12.sink.table(sink) }
        if body then
            req.source = ltn12.source.string(body)
            hdrs["Content-Length"] = tostring(#body)
        elseif method == "PUT" or method == "POST" then
            hdrs["Content-Length"] = "0"
        end
        socketutil:set_timeout(10, 25)
        local r, c, h = https.request(req)
        socketutil:reset_timeout()
        if r == nil then return nil, "network error: " .. tostring(c) end
        return c, table.concat(sink), h
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return nil, tostring(code)
    end
    if code == nil then return nil, rbody end
    return code, rbody, rh
end

local function decode(body)
    if not body or body == "" then return nil end
    local ok, t = pcall(function() return require("rapidjson").decode(body) end)
    if not ok or type(t) ~= "table" then return nil end
    return t
end
A.decode = decode

-- ------------------------------------------------------------------ session
local S = {}
S.__index = S

-- store: a LuaSettings object (keys: client_id, refresh, access, expires)
function A.new(store) return setmetatable({ store = store }, S) end

function S:clientId() return self.store:readSetting("client_id") end
function S:loggedIn() return self.store:readSetting("refresh") ~= nil end
function S:logout()
    for _, k in ipairs({ "refresh", "access", "expires", "verifier", "me" }) do self.store:delSetting(k) end
    self.store:flush()
end

-- Start a login: remembers the verifier, returns the URL to open on the phone.
function S:beginLogin(client_id)
    client_id = tostring(client_id or ""):gsub("%s", "")
    if not client_id:match("^%x+$") or #client_id < 20 then return nil, "That doesn't look like a Spotify Client ID (32 hex characters)." end
    local v = A.newVerifier()
    self.store:saveSetting("client_id", client_id)
    self.store:saveSetting("verifier", v)
    self.store:flush()
    return A.authorizeURL(client_id, v)
end

local function tokenResult(self, code, body)
    local t = decode(body)
    if code ~= 200 or not t or not t.access_token then
        local msg = t and (t.error_description or t.error) or ("HTTP " .. tostring(code))
        return nil, "Spotify refused: " .. tostring(msg)
    end
    self.store:saveSetting("access", t.access_token)
    self.store:saveSetting("expires", os.time() + (tonumber(t.expires_in) or 3600) - 60)
    if t.refresh_token then self.store:saveSetting("refresh", t.refresh_token) end
    self.store:flush()
    return true
end

-- Finish a login with the code from the redirect address.
function S:finishLogin(text)
    local code, err = A.codeFrom(text)
    if not code then return nil, err end
    local v, cid = self.store:readSetting("verifier"), self:clientId()
    if not v or not cid then return nil, "Start the login again (no pending login on this Kobo)." end
    local c, body = A.request("POST", ACCOUNTS .. "/api/token",
        { ["Content-Type"] = "application/x-www-form-urlencoded" },
        form{ grant_type = "authorization_code", code = code, redirect_uri = A.REDIRECT, client_id = cid, code_verifier = v })
    if not c then return nil, body end
    local ok, e = tokenResult(self, c, body)
    if ok then self.store:delSetting("verifier"); self.store:flush() end
    return ok, e
end

function S:refresh()
    local r, cid = self.store:readSetting("refresh"), self:clientId()
    if not r or not cid then return nil, "not logged in" end
    local c, body = A.request("POST", ACCOUNTS .. "/api/token",
        { ["Content-Type"] = "application/x-www-form-urlencoded" },
        form{ grant_type = "refresh_token", refresh_token = r, client_id = cid })
    if not c then return nil, body end
    if c == 400 then -- refresh token revoked/expired: log out so the user sees the login screen
        local t = decode(body)
        if t and t.error == "invalid_grant" then self:logout(); return nil, "Spotify login expired. Log in again." end
    end
    return tokenResult(self, c, body)
end

-- API call with automatic token refresh. Returns status, decoded body (may be nil) or nil, err.
function S:call(method, path, query, json_body)
    if not self:loggedIn() then return nil, "not logged in" end
    if (self.store:readSetting("expires") or 0) <= os.time() or not self.store:readSetting("access") then
        local ok, err = self:refresh()
        if not ok then return nil, err end
    end
    local url = API .. path
    if query then url = url .. "?" .. form(query) end
    local body = json_body and require("rapidjson").encode(json_body) or nil
    for attempt = 1, 2 do
        local hdrs = { Authorization = "Bearer " .. self.store:readSetting("access") }
        if body then hdrs["Content-Type"] = "application/json" end
        local c, rbody = A.request(method, url, hdrs, body)
        if not c then return nil, rbody end
        if c == 401 and attempt == 1 then
            local ok, err = self:refresh()
            if not ok then return nil, err end
        else
            local t = decode(rbody)
            if c >= 400 then
                local msg = t and t.error and (t.error.message or t.error) or ("HTTP " .. c)
                if c == 403 and tostring(msg):lower():find("premium") then msg = "Playback control needs Spotify Premium." end
                if c == 404 and tostring(msg):lower():find("device") then msg = "No active device: start Spotify on your phone or computer, or pick one under Devices." end
                logger.warn("kt_spotify:", method, path, c, msg)
                return nil, tostring(msg), c
            end
            return c, t
        end
    end
end

-- ------------------------------------------------------------------ player shortcuts
function S:state()
    local c, t = self:call("GET", "/me/player", { additional_types = "track,episode" })
    if not c then return nil, t end      -- t is the error message
    if c == 204 or type(t) ~= "table" then return {} end -- 204: nothing playing anywhere
    return t
end
function S:play(body, device) return self:call("PUT", "/me/player/play", device and { device_id = device } or nil, body) end
function S:pause() return self:call("PUT", "/me/player/pause") end
function S:next() return self:call("POST", "/me/player/next") end
function S:prev() return self:call("POST", "/me/player/previous") end
function S:volume(p) return self:call("PUT", "/me/player/volume", { volume_percent = math.max(0, math.min(100, math.floor(p))) }) end
function S:shuffle(on) return self:call("PUT", "/me/player/shuffle", { state = on and "true" or "false" }) end
function S:setRepeat(mode) return self:call("PUT", "/me/player/repeat", { state = mode }) end
function S:queue() local c, t = self:call("GET", "/me/player/queue"); if not c then return nil, t end; return t and t.queue or {} end
function S:addQueue(uri) return self:call("POST", "/me/player/queue", { uri = uri }) end
function S:seek(ms) return self:call("PUT", "/me/player/seek", { position_ms = math.max(0, math.floor(ms)) }) end
function S:devices() local c, t = self:call("GET", "/me/player/devices"); if not c then return nil, t end; return t and t.devices or {} end
function S:transfer(id, play) return self:call("PUT", "/me/player", nil, { device_ids = { id }, play = play and true or false }) end
-- 50 playlists from offset; also returns the total
function S:playlists(offset)
    local c, t = self:call("GET", "/me/playlists", { limit = 50, offset = offset or 0 })
    if not c then return nil, t end
    return t and t.items or {}, t and tonumber(t.total) or 0
end
-- every playlist (up to 500), for picking one to add a song to
function S:allPlaylists()
    local all = {}
    repeat
        local list, total = self:playlists(#all)
        if not list then return nil, total end
        for _, p in ipairs(list) do all[#all + 1] = p end
    until #list == 0 or #all >= (total or 0) or #all >= 500
    return all
end
-- a playlist's songs (first 100). Since 2026 the path is /items and each entry holds "item";
-- Spotify only lists them for playlists you own or share (403 otherwise).
function S:playlistTracks(id)
    local out = {}
    for page = 0, 1 do
        local c, t, code = self:call("GET", "/playlists/" .. urlencode(id) .. "/items",
            { limit = 50, offset = page * 50, fields = "total,items(item(name,uri,artists(name)),track(name,uri,artists(name)))" })
        if not c and code == 404 and page == 0 then
            c, t, code = self:call("GET", "/playlists/" .. urlencode(id) .. "/tracks",
                { limit = 100, fields = "items(track(name,uri,artists(name)))" })
            if c then return t and t.items or {} end
        end
        if not c then
            if page > 0 then break end
            if code == 403 then return nil, "Spotify only lists the songs of playlists you made or share. ▶ Play still works." end
            return nil, t
        end
        local items = type(t) == "table" and t.items or {}
        for _, e in ipairs(items) do
            if type(e) == "table" then
                local tr = type(e.item) == "table" and e.item or e.track
                out[#out + 1] = { track = tr }
            else out[#out + 1] = { track = false } end
        end
        if #items < 50 or #out >= (tonumber(t.total) or 0) then break end
    end
    return out
end
-- one page of Liked Songs; also returns the total so the list can offer "more"
function S:liked(offset)
    local c, t = self:call("GET", "/me/tracks", { limit = 50, offset = offset or 0 })
    if not c then return nil, t end
    return t and t.items or {}, t and tonumber(t.total) or 0
end
function S:albumTracks(id)
    local c, t = self:call("GET", "/albums/" .. urlencode(id) .. "/tracks", { limit = 50 })
    if not c then return nil, t end
    return t and t.items or {}
end
-- an artist's popular songs. Spotify removed top-tracks for small apps in 2026: then search for
-- songs by that artist instead (search returns the best-known first).
function S:artistTop(id, name)
    local c, t = self:call("GET", "/artists/" .. urlencode(id) .. "/top-tracks", { market = "from_token" })
    if c then return t and t.tracks or {} end
    if not name then return nil, t end
    local out, seen = {}, {}
    for page = 0, 1 do
        local c2, r = self:call("GET", "/search", { q = 'artist:"' .. tostring(name) .. '"', type = "track", limit = 10, offset = page * 10 })
        if not c2 then if page == 0 then return nil, r end break end
        local got = type(r) == "table" and r.tracks and r.tracks.items or {}
        for _, tr in ipairs(got) do
            local mine = false
            for _, a in ipairs(type(tr) == "table" and tr.artists or {}) do if a.id == id then mine = true end end
            if mine and tr.uri and not seen[tostring(tr.name):lower()] then
                seen[tostring(tr.name):lower()] = true
                out[#out + 1] = tr
            end
        end
        if #got < 10 then break end
    end
    return out
end
-- an artist's albums and singles, newest first
function S:artistAlbums(id)
    local c, t = self:call("GET", "/artists/" .. urlencode(id) .. "/albums", { include_groups = "album,single", market = "from_token", limit = 50 })
    if not c then return nil, t end
    return t and t.items or {}
end
-- Spotify returns at most 10 of each kind per request since 2026; page with offset
function S:search(q, types, offset)
    local c, t = self:call("GET", "/search", { q = q, type = types or "track,artist,album,playlist", limit = 10, offset = offset or 0 })
    if not c then return nil, t end
    return t or {}
end
-- Liked Songs: is this track saved, save / remove it. Older logins lack user-library-modify (403).
-- Since 2026 saving goes through /me/library with URIs; older servers still know /me/tracks.
function S:inLibrary(kind, id)
    local c, t, code = self:call("GET", "/me/library/contains", { uris = "spotify:" .. kind .. ":" .. id })
    if not c and (code == 404 or code == 410) then c, t = self:call("GET", "/me/" .. kind .. "s/contains", { ids = id }) end
    if not c then return nil, t end
    return type(t) == "table" and t[1] == true
end
function S:setLibrary(kind, id, on)
    local c, t, code = self:call(on and "PUT" or "DELETE", "/me/library", { uris = "spotify:" .. kind .. ":" .. id })
    if not c and (code == 404 or code == 410) then c, t, code = self:call(on and "PUT" or "DELETE", "/me/" .. kind .. "s", { ids = id }) end
    if not c and code == 403 then return nil, "Saving needs a new permission: log out of Spotify (⋯ menu) and log in again once." end
    return c, t
end
function S:isSaved(id) return self:inLibrary("track", id) end
function S:save(id, on) return self:setLibrary("track", id, on) end
-- saved albums, 50 at a time, with the total
function S:savedAlbums(offset)
    local c, t = self:call("GET", "/me/albums", { limit = 50, offset = offset or 0 })
    if not c then return nil, t end
    return t and t.items or {}, t and tonumber(t.total) or 0
end
-- the last 50 songs played on any device. Older logins lack user-read-recently-played (401/403).
function S:recent()
    local c, t, code = self:call("GET", "/me/player/recently-played", { limit = 50 })
    if not c and (code == 403 or code == 401) then return nil, "Recently played needs a new permission: log out of Spotify (⋯ menu) and log in again once." end
    if not c then return nil, t end
    return t and t.items or {}
end
-- add one song to a playlist. Older logins lack the playlist-modify scopes (403).
function S:addToPlaylist(pid, uri)
    local c, t, code = self:call("POST", "/playlists/" .. pid .. "/items", nil, { uris = { uri } })
    if not c and (code == 404 or code == 410) then c, t, code = self:call("POST", "/playlists/" .. pid .. "/tracks", nil, { uris = { uri } }) end
    if not c and code == 403 then return nil, "Adding to playlists needs a new permission: log out of Spotify (⋯ menu) and log in again once." end
    return c, t
end
-- make a new (private) playlist of your own; returns it
function S:createPlaylist(name)
    local c, t, code = self:call("POST", "/me/playlists", nil, { name = name, public = false, description = "Made on a Kobo" })
    if not c and code == 403 then return nil, "Making playlists needs a new permission: log out of Spotify (⋯ menu) and log in again once." end
    if not c then return nil, t end
    return t
end
-- saved podcasts, and one show's latest episodes (resume points need user-read-playback-position)
function S:shows()
    local c, t = self:call("GET", "/me/shows", { limit = 50 })
    if not c then return nil, t end
    return t and t.items or {}
end
function S:showEpisodes(id, offset)
    local c, t = self:call("GET", "/shows/" .. urlencode(id) .. "/episodes", { limit = 50, offset = offset or 0, market = "from_token" })
    if not c then return nil, t end
    return t and t.items or {}, t and tonumber(t.total) or 0
end
-- artists you follow. Older logins lack user-follow-read (403).
function S:followedArtists()
    local c, t, code = self:call("GET", "/me/following", { type = "artist", limit = 50 })
    if not c and (code == 403 or code == 401) then return nil, "Followed artists need a new permission: log out of Spotify (⋯ menu) and log in again once." end
    if not c then return nil, t end
    return t and t.artists and t.artists.items or {}
end
-- your most played: kind "tracks" or "artists", range "short_term" (4 weeks), "medium_term" (6 months), "long_term"
function S:top(kind, range)
    local c, t, code = self:call("GET", "/me/top/" .. kind, { time_range = range, limit = 50 })
    if not c and (code == 403 or code == 401) then return nil, "Your top songs need a new permission: log out of Spotify (⋯ menu) and log in again once." end
    if not c then return nil, t end
    return t and t.items or {}
end
-- saved albums: is this one in the library, save / remove it
function S:albumSaved(id) return self:inLibrary("album", id) end
function S:saveAlbum(id, on) return self:setLibrary("album", id, on) end
function S:me() local c, t = self:call("GET", "/me"); if not c then return nil, t end; return t end

return A
