-- kt_youtube data layer: official sources only.
--   * Channel/playlist RSS feeds (no key, no quota)      https://www.youtube.com/feeds/videos.xml
--   * YouTube Data API v3 with an API key or OAuth token https://www.googleapis.com/youtube/v3
--   * Google OAuth 2.0 "TV and limited-input device" flow (google.com/device + code)
-- Items are normalised to: { id, title, channel, channel_id, published (unix), views, duration (s),
--   short (bool), desc, thumb }.
local logger = require("logger")
local rapidjson = require("rapidjson")
local lfs = require("libs/libkoreader-lfs")

local A = {}
A.DEFAULT_CHANNELS = {
    { id = "UCX6OQ3DkcsbYNE6H8uQQuVA", name = "MrBeast" },
    { id = "UCHnyfMqiRRG1u-2MsSQLbXA", name = "Veritasium" },
    { id = "UCsXVk37bltHxD1rDPwtNM8Q", name = "Kurzgesagt" },
    { id = "UCY1kMZp36IQSyNx_9h4mpCg", name = "Mark Rober" },
    { id = "UCBJycsmduvYEL83R_U4JriQ", name = "Marques Brownlee" },
    { id = "UCYO_jab_esuFRV4b17AJtAw", name = "3Blue1Brown" },
    { id = "UC6nSFpj9HTCZ5t-N3Rm3-HA", name = "Vsauce" },
    { id = "UCpVm7bg6pXKo1Pr6k5kxG9A", name = "National Geographic" },
    { id = "UCAuUUnT6oDeKwE6v1NGQxug", name = "TED" },
    { id = "UCLA_DiR1FfKNvjuUpBHmylQ", name = "NASA" },
    { id = "UCBa659QWEk1AI4Tg--mrJ2A", name = "Tom Scott" },
    { id = "UCiDJtJKMICpb9B1qf7qjEOA", name = "Adam Savage's Tested" },
}
local API = "https://www.googleapis.com/youtube/v3/"
local SCOPE = "https://www.googleapis.com/auth/youtube"
local UA = "Mozilla/5.0 (Linux; Kobo) kobotools-youtube/1.0"

---------------------------------------------------------------------------------------------------
-- helpers
---------------------------------------------------------------------------------------------------
local function clean(v, depth)
    depth = depth or 0
    if v == rapidjson.null then return nil end
    if type(v) == "table" and depth < 16 then
        for k, x in pairs(v) do v[k] = clean(x, depth + 1) end
    end
    return v
end

function A.urlencode(s)
    return (tostring(s):gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end
local function form(t)
    local p = {}
    for k, v in pairs(t) do p[#p + 1] = A.urlencode(k) .. "=" .. A.urlencode(v) end
    table.sort(p)
    return table.concat(p, "&")
end
A.form = form

-- Blocking HTTP request. Returns body, code, headers (body nil on transport errors; never throws).
function A.http(method, url, headers, body, timeouts)
    local ok, b, code, rh = pcall(function()
        local socketutil = require("socketutil")
        local ltn12 = require("ltn12")
        local hdrs = {}
        for k, v in pairs(headers or {}) do hdrs[k] = v end
        hdrs["User-Agent"] = hdrs["User-Agent"] or UA
        local want_gzip = hdrs["Accept-Encoding"] == "gzip" and require("ktyt_net").canGunzip()
        hdrs["Accept-Encoding"] = want_gzip and "gzip" or "identity"
        for _hop = 1, 5 do
            local transport = url:find("^https") and require("ssl.https") or require("socket.http")
            local sink = {}
            local req = { url = url, method = method, headers = hdrs, sink = socketutil.table_sink(sink) }
            if body then
                req.source = ltn12.source.string(body)
                hdrs["Content-Length"] = tostring(#body)
            end
            socketutil:set_timeout((timeouts and timeouts[1]) or 10, (timeouts and timeouts[2]) or 30)
            local r, c, h = transport.request(req)
            socketutil:reset_timeout()
            if r == nil then return nil, "network error: " .. tostring(c) end
            if type(c) == "number" and c >= 300 and c < 400 and h and h.location and method == "GET" then
                local loc = h.location
                if loc:find("^//") then loc = url:match("^(https?:)") .. loc
                elseif loc:find("^/") then loc = url:match("^(https?://[^/]+)") .. loc end
                url = loc
            else
                local data = table.concat(sink)
                if h and h["content-encoding"] == "gzip" then
                    local plain = require("ktyt_net").gunzip(data)
                    if not plain then return nil, "could not decompress the response" end
                    data = plain
                end
                return data, c, h
            end
        end
        return nil, "too many redirects"
    end)
    if not ok then
        pcall(function() require("socketutil"):reset_timeout() end)
        return nil, tostring(b)
    end
    return b, code, rh
end

local function decodeJSON(body)
    if not body or body == "" then return nil end
    local ok, d = pcall(rapidjson.decode, body)
    if ok and type(d) == "table" then return clean(d) end
    return nil
end
A.decodeJSON = decodeJSON

local ENT = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " " }
function A.unescape(s)
    if not s then return "" end
    local util = require("util")
    s = s:gsub("&#[xX](%x+);", function(h) return util.unicodeCodepointToUtf8(tonumber(h, 16)) or "" end)
    s = s:gsub("&#(%d+);", function(d) return util.unicodeCodepointToUtf8(tonumber(d)) or "" end)
    return (s:gsub("&(%a+);", function(e) return ENT[e] or ("&" .. e .. ";") end))
end

-- "2026-10-31T16:00:00+00:00" / "...Z" -> unix time (UTC)
local utc_offset
function A.isoTime(s)
    if not s then return nil end
    local y, mo, d, h, mi, se = s:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
    if not y then return nil end
    if not utc_offset then
        local now = os.time()
        utc_offset = os.difftime(now, os.time(os.date("!*t", now)))
    end
    local t = os.time{ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h),
        min = tonumber(mi), sec = tonumber(se), isdst = false }
    local sign, oh, om = s:match("([%+%-])(%d%d):?(%d%d)$")
    local tz = 0
    if sign then tz = (tonumber(oh) * 3600 + tonumber(om) * 60) * (sign == "-" and -1 or 1) end
    return t + utc_offset - tz
end

-- "PT1H2M3S" -> 3723
function A.isoDuration(s)
    if not s then return nil end
    local d = s:match("(%d+)D") or 0
    local h = s:match("T.-(%d+)H") or 0
    local m = s:match("T.-(%d+)M") or 0
    local sec = s:match("T.-(%d+)S") or 0
    return tonumber(d) * 86400 + tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(sec)
end

function A.ago(t)
    if not t then return "" end
    local s = os.time() - t
    if s < 3600 then return math.max(1, math.floor(s / 60)) .. " min ago" end
    if s < 86400 then local n = math.floor(s / 3600); return n .. (n == 1 and " hour ago" or " hours ago") end
    if s < 86400 * 30 then local n = math.floor(s / 86400); return n .. (n == 1 and " day ago" or " days ago") end
    if s < 86400 * 365 then local n = math.floor(s / (86400 * 30)); return n .. (n == 1 and " month ago" or " months ago") end
    local n = math.floor(s / (86400 * 365)); return n .. (n == 1 and " year ago" or " years ago")
end

function A.views(n)
    n = tonumber(n)
    if not n then return "" end
    if n >= 1e9 then return string.format("%.1fB views", n / 1e9):gsub("%.0B", "B") end
    if n >= 1e6 then return string.format("%.1fM views", n / 1e6):gsub("%.0M", "M") end
    if n >= 1e3 then return string.format("%.0fK views", n / 1e3) end
    return n .. " views"
end

function A.clock(s)
    s = math.floor(tonumber(s) or 0)
    if s >= 3600 then return string.format("%d:%02d:%02d", math.floor(s / 3600), math.floor((s % 3600) / 60), s % 60) end
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

-- Accepts a video id, watch/shorts/youtu.be URL -> id, is_short
function A.parseVideoRef(s)
    s = (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local id = s:match("shorts/([%w_%-]+)")
    if id then return id, true end
    id = s:match("[?&]v=([%w_%-]+)") or s:match("youtu%.be/([%w_%-]+)") or s:match("embed/([%w_%-]+)")
        or s:match("live/([%w_%-]+)")
    if id then return id, false end
    if s:match("^[%w_%-]+$") and #s == 11 then return s, false end
    return nil
end
-- Channel URL / id -> UC id (handles need the API: returns nil, handle)
function A.parseChannelRef(s)
    s = (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local id = s:match("(UC[%w_%-]+)")
    if id and #id == 24 then return id end
    local handle = s:match("@([%w%._%-]+)")
    return nil, handle or (s ~= "" and s:gsub("%s", "") or nil)
end

---------------------------------------------------------------------------------------------------
-- RSS (keyless)
---------------------------------------------------------------------------------------------------
function A.parseRSS(xml)
    local items = {}
    local feed_title = A.unescape(xml:match("<title>(.-)</title>") or "")
    for e in xml:gmatch("<entry>(.-)</entry>") do
        local id = e:match("<yt:videoId>(.-)</yt:videoId>")
        if id then
            local link = e:match('<link rel="alternate" href="(.-)"') or ""
            local ch = e:match("<yt:channelId>(.-)</yt:channelId>") or ""
            if #ch == 22 and not ch:find("^UC") then ch = "UC" .. ch end
            items[#items + 1] = {
                id = id,
                title = A.unescape(e:match("<title>(.-)</title>") or ""),
                channel = A.unescape(e:match("<author>%s*<name>(.-)</name>") or ""),
                channel_id = ch,
                published = A.isoTime(e:match("<published>(.-)</published>")),
                views = tonumber(e:match('<media:statistics views="(%d+)"') or ""),
                short = link:find("/shorts/", 1, true) ~= nil,
                desc = A.unescape(e:match("<media:description>(.-)</media:description>") or ""),
            }
        end
    end
    return items, feed_title
end

function A.channelRSS(cid)
    local body, code = A.http("GET", "https://www.youtube.com/feeds/videos.xml?channel_id=" .. cid)
    if not body or code ~= 200 then return nil, body and ("HTTP " .. tostring(code)) or code end
    return A.parseRSS(body)
end
function A.playlistRSS(pid)
    local body, code = A.http("GET", "https://www.youtube.com/feeds/videos.xml?playlist_id=" .. pid)
    if not body or code ~= 200 then return nil, body and ("HTTP " .. tostring(code)) or code end
    return A.parseRSS(body)
end

---------------------------------------------------------------------------------------------------
-- Store: account, settings, subscriptions, history, saved
---------------------------------------------------------------------------------------------------
local Store = {}
Store.__index = Store
A.Store = Store

function Store.open(dir)
    local LuaSettings = require("luasettings")
    local s = setmetatable({ dir = dir, ls = LuaSettings:open(dir .. "/state.lua") }, Store)
    return s
end
function Store:get(k, d) local v = self.ls:readSetting(k); if v == nil then return d end return v end
function Store:set(k, v) self.ls:saveSetting(k, v) end
function Store:flush() pcall(function() self.ls:flush() end) end

function Store:subs() return self:get("subs", {}) end
function Store:isSub(cid)
    for _, c in ipairs(self:subs()) do if c.id == cid then return true end end
    return false
end
function Store:addSub(cid, name)
    if not cid or self:isSub(cid) then return false end
    local s = self:subs()
    table.insert(s, 1, { id = cid, name = name or cid })
    self:set("subs", s); self:set("feed_cache", nil); self:flush()
    return true
end
function Store:removeSub(cid)
    local s, out = self:subs(), {}
    for _, c in ipairs(s) do if c.id ~= cid then out[#out + 1] = c end end
    self:set("subs", out); self:set("feed_cache", nil); self:flush()
end

local function slim(v)
    return { id = v.id, title = v.title, channel = v.channel, channel_id = v.channel_id, short = v.short,
        published = v.published, duration = v.duration, views = v.views }
end
A.slim = slim
local function pushList(self, key, v, max)
    local l, out = self:get(key, {}), { slim(v) }
    for _, x in ipairs(l) do
        if x.id ~= v.id and #out < max then out[#out + 1] = x end
    end
    self:set(key, out)
end
function Store:addHistory(v) pushList(self, "history", v, 200); self:flush() end
function Store:toggleSaved(v)
    local l = self:get("saved", {})
    for i, x in ipairs(l) do
        if x.id == v.id then table.remove(l, i); self:set("saved", l); self:flush(); return false end
    end
    pushList(self, "saved", v, 500); self:flush()
    return true
end
function Store:isSaved(id)
    for _, x in ipairs(self:get("saved", {})) do if x.id == id then return true end end
    return false
end
function Store:resumePos(id) return (self:get("resume", {}))[id] end
function Store:setResume(id, t, dur)
    local r = self:get("resume", {})
    if t and dur and dur > 0 and (t < 15 or t > dur - 20) then r[id] = nil else r[id] = t and math.floor(t) or nil end
    -- keep the table small
    local n = 0
    for _ in pairs(r) do n = n + 1 end
    if n > 300 then r = {} end
    self:set("resume", r)
end

-- Google Cloud OAuth client: settings, or a client_secret*.json dropped into the data dir over USB.
function Store:oauthClient()
    local id, secret = self:get("client_id"), self:get("client_secret")
    if id and id ~= "" then return id, secret end
    for f in lfs.dir(self.dir) do
        if f:match("^client_secret.*%.json$") or f == "google-oauth.json" then
            local fh = io.open(self.dir .. "/" .. f, "rb")
            if fh then
                local d = decodeJSON(fh:read("*a")); fh:close()
                local c = d and (d.installed or d.web or d)
                if c and c.client_id then return c.client_id, c.client_secret end
            end
        end
    end
    return nil
end
function Store:apiKey()
    local k = self:get("api_key")
    if k and k ~= "" then return k end
    local fh = io.open(self.dir .. "/api_key.txt", "rb")
    if fh then
        k = (fh:read("*l") or ""):gsub("%s", ""); fh:close()
        if k ~= "" then return k end
    end
    return nil
end
function Store:signedIn() return self:get("refresh_token") ~= nil end
function Store:hasAPI() return self:signedIn() or self:apiKey() ~= nil end

---------------------------------------------------------------------------------------------------
-- OAuth device flow
---------------------------------------------------------------------------------------------------
function A.deviceCode(store)
    local cid = store:oauthClient()
    if not cid then return nil, "no OAuth client configured" end
    local body, code = A.http("POST", "https://oauth2.googleapis.com/device/code",
        { ["Content-Type"] = "application/x-www-form-urlencoded" }, form{ client_id = cid, scope = SCOPE })
    local d = decodeJSON(body)
    if code ~= 200 or not d or not d.device_code then
        return nil, (d and (d.error_description or d.error)) or ("HTTP " .. tostring(code) .. " " .. tostring(body))
    end
    return d
end

-- -> "ok" | "pending" | "slow_down" | nil, err
function A.pollToken(store, device_code)
    local cid, secret = store:oauthClient()
    local body, code = A.http("POST", "https://oauth2.googleapis.com/token",
        { ["Content-Type"] = "application/x-www-form-urlencoded" },
        form{ client_id = cid, client_secret = secret or "", device_code = device_code,
              grant_type = "urn:ietf:params:oauth:grant-type:device_code" })
    local d = decodeJSON(body)
    if not d then return nil, "HTTP " .. tostring(code) end
    if d.access_token then
        store:set("access_token", d.access_token)
        store:set("token_expiry", os.time() + (tonumber(d.expires_in) or 3600) - 60)
        if d.refresh_token then store:set("refresh_token", d.refresh_token) end
        store:flush()
        return "ok"
    end
    if d.error == "authorization_pending" then return "pending" end
    if d.error == "slow_down" then return "slow_down" end
    return nil, d.error_description or d.error or "unknown error"
end

function A.accessToken(store)
    local rt = store:get("refresh_token")
    if not rt then return nil end
    local at, exp = store:get("access_token"), store:get("token_expiry", 0)
    if at and os.time() < exp then return at end
    local cid, secret = store:oauthClient()
    if not cid then return nil, "OAuth client missing" end
    local body, code = A.http("POST", "https://oauth2.googleapis.com/token",
        { ["Content-Type"] = "application/x-www-form-urlencoded" },
        form{ client_id = cid, client_secret = secret or "", refresh_token = rt, grant_type = "refresh_token" })
    local d = decodeJSON(body)
    if d and d.access_token then
        store:set("access_token", d.access_token)
        store:set("token_expiry", os.time() + (tonumber(d.expires_in) or 3600) - 60)
        store:flush()
        return d.access_token
    end
    if d and d.error == "invalid_grant" then
        store:set("refresh_token", nil); store:set("access_token", nil); store:flush()
        return nil, "Google sign-in expired or was revoked; sign in again"
    end
    return nil, (d and (d.error_description or d.error)) or ("token refresh failed: HTTP " .. tostring(code))
end

function A.signOut(store)
    local rt = store:get("refresh_token")
    if rt then A.http("POST", "https://oauth2.googleapis.com/revoke?token=" .. A.urlencode(rt), {}, "") end
    for _, k in ipairs({ "refresh_token", "access_token", "token_expiry", "me" }) do store:set(k, nil) end
    store:flush()
end

---------------------------------------------------------------------------------------------------
-- Data API v3
---------------------------------------------------------------------------------------------------
-- method "GET"/"POST"/"DELETE"; auth: "user" (needs sign-in) or nil (key or token)
function A.api(store, method, path, params, body, need_user)
    params = params or {}
    local headers = {}
    local tok = A.accessToken(store)
    if tok then
        headers.Authorization = "Bearer " .. tok
    elseif need_user then
        return nil, "Sign in with Google first (Library → Account)"
    else
        local key = store:apiKey()
        if not key then return nil, "Needs a Google sign-in or an API key (Library → Account)" end
        params.key = key
    end
    local url = API .. path .. "?" .. form(params)
    if body then headers["Content-Type"] = "application/json" end
    local res, code = A.http(method, url, headers, body and rapidjson.encode(body) or (method ~= "GET" and "" or nil))
    if not res then return nil, code end
    local d = decodeJSON(res)
    if type(code) == "number" and code >= 300 then
        local msg = d and d.error and (d.error.message or d.error.status) or res:sub(1, 200)
        if type(msg) == "string" then msg = msg:gsub("<[^>]+>", "") end
        return nil, "YouTube API: " .. tostring(msg)
    end
    return d or {}
end

local function bestThumb(sn)
    local t = sn and sn.thumbnails
    if not t then return nil end
    return (t.medium or t.high or t.default or {}).url
end

local function fromVideoResource(v)
    local sn = v.snippet or {}
    local cd = v.contentDetails or {}
    local st = v.statistics or {}
    local dur = A.isoDuration(cd.duration)
    return {
        id = v.id, title = A.unescape(sn.title or ""), channel = sn.channelTitle or "", channel_id = sn.channelId,
        published = A.isoTime(sn.publishedAt), views = tonumber(st.viewCount), duration = dur,
        short = false,
        desc = sn.description, thumb = bestThumb(sn), likes = tonumber(st.likeCount),
    }
end

-- Fill duration/views for a list of items (1 quota unit per 50 ids).
function A.enrich(store, items)
    local ids, by = {}, {}
    for _, it in ipairs(items) do if it.id and not it.duration then ids[#ids + 1] = it.id; by[it.id] = it end end
    for i = 1, #ids, 50 do
        local chunk = table.concat(ids, ",", i, math.min(#ids, i + 49))
        local d = A.api(store, "GET", "videos", { part = "contentDetails,statistics", id = chunk, maxResults = 50 })
        for _, v in ipairs(d and d.items or {}) do
            local it = by[v.id]
            if it then
                it.duration = A.isoDuration(v.contentDetails and v.contentDetails.duration)
                it.views = it.views or tonumber(v.statistics and v.statistics.viewCount)
            end
        end
    end
    return items
end

function A.search(store, q, opts)
    opts = opts or {}
    local p = { part = "snippet", type = "video", q = q, maxResults = opts.max or 25, safeSearch = "moderate" }
    if opts.short then p.videoDuration = "short" end
    if opts.order then p.order = opts.order end
    if opts.after then p.publishedAfter = opts.after end
    if opts.region then p.regionCode = opts.region end
    if opts.page then p.pageToken = opts.page end
    local d, err = A.api(store, "GET", "search", p)
    if not d then return nil, err end
    local items = {}
    for _, r in ipairs(d.items or {}) do
        local sn = r.snippet or {}
        local vid = r.id and r.id.videoId
        if vid and (sn.liveBroadcastContent or "none") == "none" then
            items[#items + 1] = { id = vid, title = A.unescape(sn.title or ""), channel = sn.channelTitle or "",
                channel_id = sn.channelId, published = A.isoTime(sn.publishedAt), desc = sn.description,
                thumb = bestThumb(sn), short = opts.short or nil }
        end
    end
    A.enrich(store, items)
    if opts.short then
        local out = {}
        for _, it in ipairs(items) do if not it.duration or it.duration <= 180 then it.short = true; out[#out + 1] = it end end
        items = out
    end
    return items, d.nextPageToken
end

function A.searchChannels(store, q)
    local d, err = A.api(store, "GET", "search", { part = "snippet", type = "channel", q = q, maxResults = 15 })
    if not d then return nil, err end
    local out = {}
    for _, r in ipairs(d.items or {}) do
        local sn = r.snippet or {}
        if r.id and r.id.channelId then
            out[#out + 1] = { id = r.id.channelId, name = A.unescape(sn.channelTitle or sn.title or ""), desc = sn.description }
        end
    end
    return out
end

function A.channelForHandle(store, handle)
    local d, err = A.api(store, "GET", "channels", { part = "snippet", forHandle = "@" .. handle:gsub("^@", "") })
    if not d then return nil, err end
    local c = d.items and d.items[1]
    if not c then return nil, "channel @" .. handle .. " not found" end
    return { id = c.id, name = c.snippet and c.snippet.title or handle }
end

function A.trending(store, region, cat)
    local p = { part = "snippet,contentDetails,statistics", chart = "mostPopular", regionCode = region or "US", maxResults = 30 }
    if cat then p.videoCategoryId = cat end
    local d, err = A.api(store, "GET", "videos", p)
    if not d then return nil, err end
    local out = {}
    for _, v in ipairs(d.items or {}) do out[#out + 1] = fromVideoResource(v) end
    return out
end

function A.videoInfo(store, id)
    local d = A.api(store, "GET", "videos", { part = "snippet,contentDetails,statistics", id = id })
    local v = d and d.items and d.items[1]
    return v and fromVideoResource(v) or nil
end

function A.liked(store)
    local d, err = A.api(store, "GET", "videos", { part = "snippet,contentDetails,statistics", myRating = "like", maxResults = 50 }, nil, true)
    if not d then return nil, err end
    local out = {}
    for _, v in ipairs(d.items or {}) do out[#out + 1] = fromVideoResource(v) end
    return out
end

function A.myPlaylists(store)
    local d, err = A.api(store, "GET", "playlists", { part = "snippet,contentDetails", mine = true, maxResults = 50 }, nil, true)
    if not d then return nil, err end
    local out = {}
    for _, p in ipairs(d.items or {}) do
        out[#out + 1] = { id = p.id, name = A.unescape(p.snippet and p.snippet.title or p.id),
            count = p.contentDetails and p.contentDetails.itemCount }
    end
    return out
end

function A.playlistItems(store, pid, max)
    local out, page = {}, nil
    repeat
        local d, err = A.api(store, "GET", "playlistItems", { part = "snippet,contentDetails", playlistId = pid, maxResults = 50, pageToken = page })
        if not d then
            if #out > 0 then break end
            return nil, err
        end
        for _, r in ipairs(d.items or {}) do
            local sn = r.snippet or {}
            local vid = (r.contentDetails and r.contentDetails.videoId) or (sn.resourceId and sn.resourceId.videoId)
            if vid and sn.title ~= "Private video" and sn.title ~= "Deleted video" then
                out[#out + 1] = { id = vid, title = A.unescape(sn.title or ""),
                    channel = sn.videoOwnerChannelTitle or sn.channelTitle or "", channel_id = sn.videoOwnerChannelId,
                    published = A.isoTime((r.contentDetails and r.contentDetails.videoPublishedAt) or sn.publishedAt),
                    desc = sn.description, thumb = bestThumb(sn) }
            end
        end
        page = d.nextPageToken
    until not page or #out >= (max or 50)
    return out
end

-- Channel uploads: API ("UU" playlist; "UUSH" = shorts only) when available, RSS otherwise.
function A.channelVideos(store, cid, shorts_only)
    if store:hasAPI() then
        local pid = (shorts_only and "UUSH" or "UU") .. cid:sub(3)
        local items = A.playlistItems(store, pid, 50)
        if items and #items > 0 then
            A.enrich(store, items)
            for _, it in ipairs(items) do
                if shorts_only then it.short = true end
            end
            return items
        end
    end
    local items, err = A.channelRSS(cid)
    if not items then return nil, err end
    if shorts_only then
        local out = {}
        for _, it in ipairs(items) do if it.short then out[#out + 1] = it end end
        return out
    end
    return items
end

function A.mySubscriptions(store)
    local out, page = {}, nil
    repeat
        local d, err = A.api(store, "GET", "subscriptions", { part = "snippet", mine = true, maxResults = 50, order = "relevance", pageToken = page }, nil, true)
        if not d then
            if #out > 0 then break end
            return nil, err
        end
        for _, s in ipairs(d.items or {}) do
            local sn = s.snippet or {}
            local cid = sn.resourceId and sn.resourceId.channelId
            if cid then out[#out + 1] = { id = cid, name = A.unescape(sn.title or cid), sub_id = s.id } end
        end
        page = d.nextPageToken
    until not page or #out >= 500
    return out
end

function A.me(store)
    local d, err = A.api(store, "GET", "channels", { part = "snippet", mine = true }, nil, true)
    if not d then return nil, err end
    local c = d.items and d.items[1]
    return { id = c and c.id, name = c and c.snippet and c.snippet.title or "your Google account" }
end

function A.rate(store, id, rating)
    local _, err = A.api(store, "POST", "videos/rate", { id = id, rating = rating }, nil, true)
    if err then return nil, err end
    return true
end
function A.getRating(store, id)
    local d = A.api(store, "GET", "videos/getRating", { id = id }, nil, true)
    local r = d and d.items and d.items[1]
    return r and r.rating
end
function A.subscribe(store, cid)
    return A.api(store, "POST", "subscriptions", { part = "snippet" },
        { snippet = { resourceId = { kind = "youtube#channel", channelId = cid } } }, true)
end

---------------------------------------------------------------------------------------------------
-- Feeds (cached): merged uploads of the subscribed (or default) channels
---------------------------------------------------------------------------------------------------
-- progress(i, n, name) is called between channel fetches.
function A.subsFeed(store, force, progress)
    local cache = store:get("feed_cache")
    if not force and cache and cache.t and os.time() - cache.t < 1800 and cache.items then return cache.items, true end
    local chans = store:subs()
    local defaults = #chans == 0
    if defaults then chans = A.DEFAULT_CHANNELS end
    local max_ch = store:get("feed_channels", 40)
    local all, seen, failed = {}, {}, 0
    for i, c in ipairs(chans) do
        if i > max_ch then break end
        if progress then progress(i, math.min(#chans, max_ch), c.name) end
        local items = A.channelRSS(c.id)
        if items then
            for _, it in ipairs(items) do
                if not seen[it.id] then seen[it.id] = true; all[#all + 1] = it end
            end
        else
            failed = failed + 1
        end
    end
    table.sort(all, function(a, b) return (a.published or 0) > (b.published or 0) end)
    if #all > 400 then for i = #all, 401, -1 do all[i] = nil end end
    for _, it in ipairs(all) do it.desc = it.desc and it.desc:sub(1, 600) end
    if #all > 0 then store:set("feed_cache", { t = os.time(), items = all, defaults = defaults }); store:flush() end
    if #all == 0 and failed > 0 then return nil, "could not load feeds (offline?)" end
    return all, false
end

function A.split(items)
    local vids, shorts = {}, {}
    for _, it in ipairs(items or {}) do
        if it.short then shorts[#shorts + 1] = it else vids[#vids + 1] = it end
    end
    return vids, shorts
end

---------------------------------------------------------------------------------------------------
-- Thumbnails (disk cache in tmpfs)
---------------------------------------------------------------------------------------------------
A.THUMB_DIR = "/tmp/kt-youtube-thumbs"
function A.thumbPath(id, kind) return A.THUMB_DIR .. "/" .. id .. "_" .. kind .. ".jpg" end
function A.fetchThumb(id, kind, url)
    if lfs.attributes(A.THUMB_DIR, "mode") ~= "directory" then lfs.mkdir(A.THUMB_DIR) end
    local path = A.thumbPath(id, kind)
    if lfs.attributes(path, "mode") == "file" then return path end
    local urls
    if url then urls = { url }
    elseif kind == "short" then urls = { "https://i.ytimg.com/vi/" .. id .. "/oardefault.jpg", "https://i.ytimg.com/vi/" .. id .. "/hqdefault.jpg" }
    else urls = { "https://i.ytimg.com/vi/" .. id .. "/mqdefault.jpg" } end
    for _, u in ipairs(urls) do
        local body, code = A.http("GET", u, nil, nil, { 6, 12 })
        if body and code == 200 and #body > 1200 then
            local f = io.open(path, "wb")
            if f then f:write(body); f:close(); return path end
        end
    end
    return nil
end

return A
