-- kt_youtube stream sources: build an InnerTube /player request, read its answer (or yt-dlp's -J output)
-- and choose the stream the Kobo's native engine (ktvdec) should play. Pure Lua, no network, no KOReader
-- widgets: the caller does the HTTP and the JSON decode (or passes the raw JSON text and rapidjson is used).
--
-- Today the page in Chromium does this in JavaScript (kt.fetchD / kt.useD / kt.pick in ktyt_player.lua)
-- and publishes kt.N = {u, a, at, itag, m, h, w}. This module produces the same shape from Lua, so a
-- source that is not Chromium (a PC helper running yt-dlp, a saved answer, or a direct request if that
-- ever works from the Kobo; see research_notes/YouTube stream sources/stream_sources.md) can start the
-- native engine without Chromium. The one hook for the player:
--
--   local N, why = require("ktyt_streams").resolve(answer, { id = vid, q = "small", codec = "auto",
--                                                           sound = true, at = 0, client = "ios_producer" })
--   if N then self:natStart(N, N.at) else -- fall back to Chromium; `why` says what was wrong
--
-- `answer` is the /player JSON (text or decoded table) or yt-dlp's -J JSON (detected by its "formats").
--
--   S.request(spec, id, vd)    -> { url, method, headers = {{name=, value=}...}, body }   (same as serve())
--   S.parse(answer, client)    -> result: { ok, status, reason, retry, video, audio, caps, dur, exp, ... }
--   S.fromYtdlp(answer)        -> the same result shape from yt-dlp -J
--   S.pick(list, kind, opts)   -> best format of a parsed list ("v" or "a"), same rules as the page's kt.pick
--   S.native(result, opts)     -> N (kt.N's shape) or nil, why
--   S.urlInfo(u)               -> { expire, ip, clen, dur, c, n } read from a googlevideo address
--   S.ranges(u, size, chunk)   -> list of "&range=a-b" addresses (yt-dlp fetches YouTube in 10 MiB pieces)
--   S.bytes(fmt, dur)          -> size in bytes (contentLength, else bitrate x duration)
--   S.cache(max)               -> :put(N, opts) / :get(id, opts, now) / :drop(id): reuse fresh addresses
local S = {}

-- Same clients as P.CLIENTS in ktyt_player.lua (test.lua checks the versions match). The player's own
-- table is the one in use; this copy is only for callers that have no spec at hand.
S.CLIENTS = {
    visionos = { name = "VISIONOS", version = "1.02", id = 101, vd = true, caps = true,
        ua = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
        client = { deviceMake = "Apple", deviceModel = "RealityDevice17,1", osName = "visionOS", osVersion = "26.5.23O471" } },
    ios_producer = { name = "IOS_PRODUCER", version = "0.147.945", id = 92,
        ua = "com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
        client = { deviceMake = "Apple", deviceModel = "iPhone16,2", osName = "iPhone", osVersion = "18.3.2.22D82" } },
}
S.PLAYER_URL = "https://www.youtube.com/youtubei/v1/player?prettyPrint=false"
S.HEIGHT = { tiny = 144, small = 240, medium = 360, large = 480, hd720 = 720 } -- kt.HEIGHT
S.CHUNK = 10 * 1024 * 1024 -- yt-dlp's CHUNK_SIZE ("Youtube throttles chunks >~10M")
-- what ktvdec's static FFmpeg decodes (native/ktvdec/build-arm.sh: h264, vp9, aac, opus)
S.DECODES = { avc1 = true, vp9 = true, mp4a = true, opus = true }

local function jsonDecode(s)
    local ok, rj = pcall(require, "rapidjson")
    if not ok then return nil, "no JSON decoder" end
    local ok2, t = pcall(rj.decode, s)
    if not ok2 or type(t) ~= "table" then return nil, "bad JSON" end
    return t
end
local function jsonEncode(t)
    local rj = require("rapidjson")
    return rj.encode(t)
end
-- rapidjson.null is a light userdata: only plain types count as values
local function tab(v) return type(v) == "table" and v or nil end
local function str(v) return type(v) == "string" and v or nil end
local function num(v)
    if type(v) == "number" then return v end
    if type(v) == "string" then return tonumber(v) end
    return nil
end

local function urldecode(s)
    return (s:gsub("%+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end
local function query(u)
    local q = {}
    for k, v in ((u or ""):match("%?(.*)$") or ""):gmatch("([^&=]+)=([^&]*)") do q[urldecode(k)] = urldecode(v) end
    return q
end
S.query = query

---------------------------------------------------------------------------------------------------
-- the request (identical to ktyt_player.lua's serve() for "yti/player")
---------------------------------------------------------------------------------------------------
function S.request(spec, id, vd, encode)
    if type(spec) == "string" then spec = S.CLIENTS[spec] end
    if not spec then return nil, "unknown client" end
    id, vd = id or "", vd or ""
    if not id:match("^[%w_%-]+$") or #id > 20 then return nil, "bad video id" end
    if #vd > 1000 or vd:find("[^%w_%-=+/%%]") then return nil, "bad visitor data" end
    local client = { clientName = spec.name, clientVersion = spec.version, userAgent = spec.ua, hl = "en", gl = "US",
        timeZone = "UTC", utcOffsetMinutes = 0 }
    for k, v in pairs(spec.client or {}) do client[k] = v end
    if vd ~= "" then client.visitorData = vd end
    local body = (encode or jsonEncode)({ context = { client = client }, videoId = id, contentCheckOk = true, racyCheckOk = true,
        playbackContext = { contentPlaybackContext = { html5Preference = "HTML5_PREF_WANTS" } } })
    local headers = {
        { name = "Content-Type", value = "application/json" },
        { name = "User-Agent", value = spec.ua },
        { name = "X-YouTube-Client-Name", value = tostring(spec.id) },
        { name = "X-YouTube-Client-Version", value = spec.version },
        { name = "Origin", value = "https://www.youtube.com" },
    }
    if vd ~= "" then headers[#headers + 1] = { name = "X-Goog-Visitor-Id", value = vd } end
    return { url = S.PLAYER_URL, method = "POST", headers = headers, body = body }
end
-- {{name=, value=}} -> { [name] = value } for LuaSocket
function S.headerMap(list)
    local m = {}
    for _, h in ipairs(list or {}) do m[h.name] = h.value end
    return m
end

---------------------------------------------------------------------------------------------------
-- reading formats
---------------------------------------------------------------------------------------------------
-- 'video/mp4; codecs="avc1.4d400d"' -> "video", "mp4", "avc1", "avc1.4d400d"
function S.mime(m)
    m = str(m) or ""
    local kind, cont = m:match("^(%a+)/([%w%-]+)")
    local codecs = m:match('codecs="([^"]*)"') or m:match("codecs=([^;%s]+)") or ""
    local first = codecs:match("^%s*([^,%s]+)") or ""
    local fam = first:match("^([^.]+)") or ""
    fam = fam:lower()
    if fam == "vp09" or fam == "vp9" then fam = "vp9"
    elseif fam == "avc1" or fam == "avc3" then fam = "avc1"
    elseif fam == "av01" then fam = "av01"
    elseif fam == "mp4a" then fam = "mp4a"
    elseif fam == "opus" then fam = "opus" end
    return kind or "", cont or "", fam, first
end

-- a googlevideo address carries its own expiry, the IP it was issued for, its length and the client
function S.urlInfo(u)
    local q = query(str(u) or "")
    return { expire = tonumber(q.expire), ip = q.ip, clen = tonumber(q.clen), dur = tonumber(q.dur), c = q.c,
        n = q.n ~= nil, itag = tonumber(q.itag), sabr = q.sabr == "1" }
end

local function conv(f, client)
    local kind, cont, fam, codec = S.mime(f.mimeType)
    local u = str(f.url)
    local cipher = (str(f.signatureCipher) or str(f.cipher)) and not u
    local x = {
        u = u, itag = num(f.itag), m = str(f.mimeType) or "", kind = kind, cont = cont, fam = fam, codec = codec,
        w = num(f.width) or 0, h = num(f.height) or 0, fps = num(f.fps) or 30,
        br = num(f.bitrate) or num(f.averageBitrate) or 0, abr = num(f.averageBitrate),
        size = num(f.contentLength), q = str(f.qualityLabel) or "",
        dur = num(f.approxDurationMs) and num(f.approxDurationMs) / 1000 or nil,
        cipher = cipher and true or false,
        drm = tab(f.drmFamilies) ~= nil and #f.drmFamilies > 0,
        otf = f.type == "FORMAT_STREAM_TYPE_OTF",
        dflt = true, lang = nil, client = client,
    }
    local at = tab(f.audioTrack)
    if at then x.dflt = at.audioIsDefault == true; x.lang = str(at.id) end
    if u then
        local i = S.urlInfo(u)
        x.n = i.n
        if not x.size then x.size = i.clen end
    end
    return x
end

-- why a format can't go to ktvdec (nil = it can)
function S.unusable(f)
    if not f.u then return f.cipher and "cipher" or "no url" end
    if f.drm then return "drm" end
    if f.otf then return "otf" end
    if not S.DECODES[f.fam] then return "codec " .. (f.fam ~= "" and f.fam or "?") end
    return nil
end

---------------------------------------------------------------------------------------------------
-- the /player answer
---------------------------------------------------------------------------------------------------
-- retry: "next" (another client may work), "live" (hand to the embed / HLS), "fatal" (no client will help)
local FATAL = { ERROR = true }
function S.parse(answer, client)
    local j = answer
    if type(j) == "string" then
        local err
        j, err = jsonDecode(j)
        if not j then return { ok = false, status = "BAD", reason = err, retry = "next", video = {}, audio = {} } end
    end
    if type(j) ~= "table" then return { ok = false, status = "BAD", reason = "no answer", retry = "next", video = {}, audio = {} } end
    local ps = tab(j.playabilityStatus) or {}
    local sd = tab(j.streamingData)
    local vd = tab(j.videoDetails) or {}
    local r = { ok = false, client = client, status = str(ps.status) or "NONE", video = {}, audio = {}, skipped = {},
        title = str(vd.title) or "", author = str(vd.author) or "", id = str(vd.videoId),
        dur = num(vd.lengthSeconds) or 0, live = vd.isLive == true or vd.isPostLiveDvr == true }
    local reason = str(ps.reason)
    if not reason and tab(ps.messages) then reason = str(ps.messages[1]) end
    local es = tab(ps.errorScreen)
    local pem = es and tab(es.playerErrorMessageRenderer)
    if pem and tab(pem.subreason) then
        local sr = pem.subreason
        local t = str(sr.simpleText)
        if not t and tab(sr.runs) then
            local p = {}
            for _, run in ipairs(sr.runs) do p[#p + 1] = str(tab(run) and run.text) or "" end
            t = table.concat(p)
        end
        r.subreason = t
    end
    r.reason = reason or ""
    r.bot = r.status == "LOGIN_REQUIRED" and (r.reason:find("not a bot", 1, true) ~= nil)
    r.age = r.status == "AGE_CHECK_REQUIRED" or r.status == "AGE_VERIFICATION_REQUIRED"
        or (r.status == "LOGIN_REQUIRED" and r.reason:find("age", 1, true) ~= nil)
    -- captions (the iOS client has none; the page then asks visionos only for these)
    local cap = tab(j.captions)
    local pctr = cap and tab(cap.playerCaptionsTracklistRenderer)
    local ct = pctr and tab(pctr.captionTracks)
    if ct and #ct > 0 then
        r.caps = {}
        for _, t in ipairs(ct) do
            if tab(t) and str(t.baseUrl) then
                r.caps[#r.caps + 1] = { u = t.baseUrl, l = str(t.languageCode) or "", asr = t.kind == "asr", tr = t.isTranslatable == true }
            end
        end
    end
    if r.status ~= "OK" or not sd then
        r.retry = FATAL[r.status] and "fatal" or "next"
        if r.status == "OK" then r.reason = "no streamingData" end
        return r
    end
    if r.live then r.retry = "live"; r.hls = str(sd.hlsManifestUrl); return r end
    r.exp = num(sd.expiresInSeconds) or 21000
    r.sabr = str(sd.serverAbrStreamingUrl) ~= nil
    local list = tab(sd.adaptiveFormats) or {}
    local cipher = 0
    for _, f in ipairs(list) do
        if tab(f) then
            local x = conv(f, client)
            local why = S.unusable(x)
            if x.cipher then cipher = cipher + 1 end
            if why then
                r.skipped[#r.skipped + 1] = { itag = x.itag, why = why }
            elseif x.kind == "video" then r.video[#r.video + 1] = x
            elseif x.kind == "audio" then r.audio[#r.audio + 1] = x end
        end
    end
    r.cipher = cipher
    -- combined (video + sound) formats, e.g. itag 18: a last resort with one address for both
    r.muxed = {}
    for _, f in ipairs(tab(sd.formats) or {}) do
        if tab(f) then
            local x = conv(f, client)
            if not S.unusable(x) then r.muxed[#r.muxed + 1] = x end
        end
    end
    -- only the default sound track (dubbed videos list one per language)
    local dflt = {}
    for _, a in ipairs(r.audio) do if a.dflt then dflt[#dflt + 1] = a end end
    if #dflt > 0 then r.audio = dflt end
    if #r.video == 0 then
        r.retry = "next"
        r.reason = cipher > 0 and "only ciphered streams (needs YouTube's player JS)"
            or (r.sabr and "only SABR streams") or "no streams"
        return r
    end
    r.ok = true
    return r
end

---------------------------------------------------------------------------------------------------
-- yt-dlp -J (e.g. run by a PC helper): the same result shape
---------------------------------------------------------------------------------------------------
local YT_FAM = { avc1 = "avc1", avc3 = "avc1", vp09 = "vp9", vp9 = "vp9", av01 = "av01", mp4a = "mp4a", opus = "opus" }
local function ytFam(c)
    c = str(c)
    if not c or c == "none" then return nil end
    local f = c:match("^([^.]+)")
    return f and YT_FAM[f:lower()] or (f and f:lower()) or "?"
end
function S.fromYtdlp(answer)
    local j = answer
    if type(j) == "string" then
        local err
        j, err = jsonDecode(j)
        if not j then return { ok = false, status = "BAD", reason = err, retry = "next", video = {}, audio = {} } end
    end
    local r = { ok = false, status = "OK", reason = "", video = {}, audio = {}, muxed = {}, skipped = {}, client = "yt-dlp",
        title = str(j.title) or "", author = str(j.uploader) or str(j.channel) or "", id = str(j.id),
        dur = num(j.duration) or 0, live = j.is_live == true }
    if r.live then r.retry = "live"; return r end
    for _, f in ipairs(tab(j.formats) or {}) do
        if tab(f) then
            local vf, af = ytFam(f.vcodec), ytFam(f.acodec)
            local proto = str(f.protocol) or "https"
            local u = str(f.url) or str(f.fragment_base_url)
            local x = { u = u, itag = tonumber(str(f.format_id) or "") or num(f.format_id), m = (str(f.ext) or "") ..
                " " .. (str(f.vcodec) or "") .. "/" .. (str(f.acodec) or ""), cont = str(f.ext) or "",
                w = num(f.width) or 0, h = num(f.height) or 0, fps = num(f.fps) or 30,
                br = (num(f.tbr) or num(f.vbr) or num(f.abr) or 0) * 1000,
                size = num(f.filesize) or num(f.filesize_approx), q = str(f.format_note) or "",
                codec = (vf and str(f.vcodec)) or str(f.acodec) or "",
                drm = f.has_drm == true, dflt = (num(f.language_preference) or 0) >= 0, client = "yt-dlp" }
            local why
            if proto ~= "https" and proto ~= "http" and proto ~= "http_dash_segments" then why = "protocol " .. proto end
            if vf and af then x.kind, x.fam = "muxed", vf
            elseif vf then x.kind, x.fam = "video", vf
            elseif af then x.kind, x.fam = "audio", af
            else why = why or "storyboard" end
            if x.kind == "video" then x.m = 'video/' .. x.cont .. '; codecs="' .. (str(f.vcodec) or "") .. '"'
            elseif x.kind == "audio" then x.m = 'audio/' .. x.cont .. '; codecs="' .. (str(f.acodec) or "") .. '"' end
            if u then x.n = S.urlInfo(u).n; x.size = x.size or S.urlInfo(u).clen end
            why = why or S.unusable(x)
            if why then r.skipped[#r.skipped + 1] = { itag = x.itag, why = why }
            elseif x.kind == "video" then r.video[#r.video + 1] = x
            elseif x.kind == "audio" then r.audio[#r.audio + 1] = x
            else r.muxed[#r.muxed + 1] = x end
        end
    end
    local dflt = {}
    for _, a in ipairs(r.audio) do if a.dflt then dflt[#dflt + 1] = a end end
    if #dflt > 0 then r.audio = dflt end
    -- yt-dlp's addresses expire like the app's (~6 h); read the expiry from the first one
    local first = r.video[1] or r.muxed[1]
    local e = first and S.urlInfo(first.u).expire
    if e then r.expire_at = e end
    if #r.video == 0 and #r.muxed == 0 then r.retry = "next"; r.reason = "no streams"; return r end
    r.ok = true
    return r
end

---------------------------------------------------------------------------------------------------
-- choosing (the page's kt.pick, in Lua)
---------------------------------------------------------------------------------------------------
-- kind "v": the height nearest the wanted one from below (else the smallest above), 30 fps before 60,
-- then the codec order; equal ones: the lower bitrate. kind "a": AAC-LC, then Opus, nearest 128 kbit/s.
function S.pick(list, kind, opts)
    opts = opts or {}
    local ok = {}
    for _, f in ipairs(list or {}) do
        if not S.unusable(f) then ok[#ok + 1] = f end
    end
    if #ok == 0 then return nil end
    if kind == "a" then
        table.sort(ok, function(a, b)
            local ra, rb = S.akey(a), S.akey(b)
            if ra ~= rb then return ra < rb end
            return (a.itag or 0) < (b.itag or 0)
        end)
        return ok[1]
    end
    table.sort(ok, function(a, b)
        local ka, kb = S.vkey(a, opts), S.vkey(b, opts)
        if ka ~= kb then return ka < kb end
        if a.br ~= b.br then return a.br < b.br end
        return (a.itag or 0) < (b.itag or 0)
    end)
    return ok[1]
end
-- sort keys of kt.pick (lower is better)
function S.akey(f)
    local c = (f.codec or ""):match("^mp4a%.40%.2") and 0 or (f.fam == "opus" and 1 or 2)
    return c * 1e6 + math.abs(((f.br or 0) ~= 0 and f.br or 128000) - 128000) / 1000
end
function S.vkey(f, opts)
    opts = opts or {}
    local want = opts.height or S.HEIGHT[opts.q or "small"] or 240
    local pref = opts.codec == "h264" and { "avc1", "vp9", "av01" } or { "vp9", "avc1", "av01" }
    if type(opts.prefer) == "table" then pref = opts.prefer end
    local c = 9
    for i, p in ipairs(pref) do if f.fam == p then c = i - 1; break end end
    local h = math.min(f.w ~= 0 and f.w or f.h, f.h)
    if h == 0 then h = f.h end
    local hr = h <= want and (want - h) or (1000 + h - want)
    return hr * 100 + ((f.fps > 30) and 10 or 0) + c
end

-- kt.N's shape: {id, u, a, at, itag, m, h, w} (+ fps, size, asize, client, expire_at)
-- opts: id, q, codec, sound, at, height, now (os.time() by default), prefer
function S.native(r, opts)
    opts = opts or {}
    if not r or not r.ok then return nil, r and (r.status .. (r.reason ~= "" and (": " .. r.reason) or "")) or "no answer" end
    local v = S.pick(r.video, "v", opts)
    local a = opts.sound and S.pick(r.audio, "a", opts) or nil
    if not v then
        -- nothing separate: a combined format (one address, its own sound)
        v = S.pick(r.muxed or {}, "v", opts)
        if not v then return nil, "no playable video format" end
        a = nil
    end
    local now = opts.now or os.time()
    local expire_at = r.expire_at or S.urlInfo(v.u).expire or (now + (r.exp or 21000))
    if expire_at - 120 <= now then return nil, "stream addresses expired" end
    return {
        id = opts.id or r.id, u = v.u, a = a and a.u or "", at = opts.at or 0, itag = v.itag, m = v.m,
        h = v.h, w = v.w, fps = v.fps, size = v.size, asize = a and a.size or nil, aitag = a and a.itag or nil,
        client = r.client, expire_at = expire_at, dur = r.dur,
    }
end

-- one call: answer (text or table, /player or yt-dlp -J) -> N, why, result
function S.resolve(answer, opts)
    opts = opts or {}
    local j = answer
    if type(j) == "string" then
        local err
        j, err = jsonDecode(j)
        if not j then return nil, err end
    end
    local r
    if type(j) == "table" and tab(j.formats) and not tab(j.streamingData) then r = S.fromYtdlp(j)
    else r = S.parse(j, opts.client) end
    local N, why = S.native(r, opts)
    return N, why, r
end

---------------------------------------------------------------------------------------------------
-- address cache: Chromium's (or a helper's) addresses stay valid ~6 h on the same home IP, so playing
-- the same video again (resume, restart, "Try again") needs no Chromium while they are fresh.
--   local C = S.cache(8); C:put(N); local N2 = C:get(id, { q = "small", sound = true })
-- An entry is reused only for the same quality, codec and sound choice, and not within 2 min of expiry.
---------------------------------------------------------------------------------------------------
local Cache = {}
Cache.__index = Cache
function S.cache(max) return setmetatable({ max = max or 8, list = {} }, Cache) end
local function ckey(o) return (o.q or "small") .. "|" .. (o.codec or "auto") .. "|" .. (o.sound and "s" or "-") end
function Cache:put(N, opts)
    if not N or not N.id or not N.u then return end
    local e = N.expire_at or S.urlInfo(N.u).expire
    if not e then return end
    local k = ckey(opts or {})
    for i = #self.list, 1, -1 do
        if self.list[i].N.id == N.id and self.list[i].k == k then table.remove(self.list, i) end
    end
    table.insert(self.list, 1, { N = N, k = k, e = e })
    while #self.list > self.max do table.remove(self.list) end
end
function Cache:get(id, opts, now)
    now = now or os.time()
    local k = ckey(opts or {})
    for i, c in ipairs(self.list) do
        if c.N.id == id and c.k == k then
            if c.e - 120 <= now then table.remove(self.list, i); return nil end
            local N = {}
            for x, v in pairs(c.N) do N[x] = v end
            N.at = opts and opts.at or 0
            return N
        end
    end
    return nil
end
function Cache:drop(id)
    for i = #self.list, 1, -1 do if self.list[i].N.id == id then table.remove(self.list, i) end end
end

---------------------------------------------------------------------------------------------------
-- download-ahead helpers
---------------------------------------------------------------------------------------------------
function S.bytes(f, dur)
    if not f then return 0 end
    if f.size and f.size > 0 then return f.size end
    local d = dur or f.dur or 0
    return math.floor((f.abr or f.br or 0) * d / 8)
end

-- the address cut into byte ranges (googlevideo takes &range=a-b in the query, as yt-dlp uses it)
function S.ranges(u, size, chunk)
    chunk = chunk or S.CHUNK
    local out = {}
    if not u or not size or size <= 0 then return out end
    local sep = u:find("?", 1, true) and "&" or "?"
    local a = 0
    while a < size do
        local b = math.min(a + chunk, size) - 1
        out[#out + 1] = u .. sep .. "range=" .. a .. "-" .. b
        a = b + 1
    end
    return out
end

return S
