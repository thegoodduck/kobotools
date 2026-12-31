-- kt_youtube: tests for ktyt_streams.lua (InnerTube request, /player answer and yt-dlp -J parsing, the
-- Kobo's stream choice). The answers below are fabricated: they follow the /player response schema
-- (playabilityStatus, streamingData.formats/adaptiveFormats, videoDetails, captions) but every address,
-- id and IP is made up (203.0.113.0/24 is a documentation range). No network is used.
-- If node is installed, the choice is also checked against the page's own kt.pick (JavaScript, taken
-- from ktyt_player.lua) on 400 random format lists. Run from the repo root:
--   luajit apps/kt_youtube.koplugin/streams_test.lua
local DIR = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "apps/kt_youtube.koplugin"

---------------------------------------------------------------------------------------------------
-- a small JSON stand-in for rapidjson (null -> a sentinel userdata, like rapidjson.null; \uXXXX -> UTF-8)
---------------------------------------------------------------------------------------------------
local NULL = newproxy(false)
local json = { null = NULL }
local function utf8(cp)
    if cp < 0x80 then return string.char(cp) end
    if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) end
    return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end
function json.decode(s)
    local pos = 1
    local function ws() pos = s:find("[^%s]", pos) or #s + 1 end
    local function err(m) error("json: " .. m .. " at " .. pos) end
    local val
    local function str()
        local out, i = {}, pos + 1
        while true do
            local c = s:sub(i, i)
            if c == "" then err("unterminated string") end
            if c == '"' then pos = i + 1; return table.concat(out) end
            if c == "\\" then
                local n = s:sub(i + 1, i + 1)
                if n == "u" then
                    out[#out + 1] = utf8(tonumber(s:sub(i + 2, i + 5), 16)); i = i + 6
                else
                    out[#out + 1] = ({ n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" })[n] or n; i = i + 2
                end
            else out[#out + 1] = c; i = i + 1 end
        end
    end
    function val()
        ws()
        local c = s:sub(pos, pos)
        if c == "{" then
            pos = pos + 1; local o = {}; ws()
            if s:sub(pos, pos) == "}" then pos = pos + 1; return o end
            while true do
                ws(); if s:sub(pos, pos) ~= '"' then err("key") end
                local k = str(); ws(); if s:sub(pos, pos) ~= ":" then err(":") end
                pos = pos + 1; o[k] = val(); ws()
                local d = s:sub(pos, pos); pos = pos + 1
                if d == "}" then return o elseif d ~= "," then err(",") end
            end
        elseif c == "[" then
            pos = pos + 1; local a = {}; ws()
            if s:sub(pos, pos) == "]" then pos = pos + 1; return a end
            while true do
                a[#a + 1] = val(); ws()
                local d = s:sub(pos, pos); pos = pos + 1
                if d == "]" then return a elseif d ~= "," then err(",") end
            end
        elseif c == '"' then return str()
        elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
        elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
        elseif s:sub(pos, pos + 3) == "null" then pos = pos + 4; return NULL
        else
            local n = s:match("^-?%d+%.?%d*[eE]?[-+]?%d*", pos)
            if not n or n == "" then err("value") end
            pos = pos + #n; return tonumber(n)
        end
    end
    local v = val(); ws()
    if pos <= #s then err("trailing data") end
    return v
end
local function jesc(s) return '"' .. s:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"' end
function json.encode(v)
    local t = type(v)
    if t == "nil" or v == NULL then return "null"
    elseif t == "boolean" or t == "number" then return tostring(v)
    elseif t == "string" then return jesc(v)
    elseif t == "table" then
        if #v > 0 then local p = {}; for i = 1, #v do p[i] = json.encode(v[i]) end; return "[" .. table.concat(p, ",") .. "]" end
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = tostring(k) end
        table.sort(keys)
        local p = {}
        for _, k in ipairs(keys) do p[#p + 1] = jesc(k) .. ":" .. json.encode(v[k]) end
        return "{" .. table.concat(p, ",") .. "}"
    end
    return "null"
end
package.preload["rapidjson"] = function() return json end
package.path = DIR .. "/?.lua;" .. package.path
local S = require("ktyt_streams")

local checks, failed = 0, 0
local function check(cond, msg)
    checks = checks + 1
    if not cond then failed = failed + 1; print("FAIL: " .. msg) end
end
local function eq(a, b, msg) check(a == b, msg .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

---------------------------------------------------------------------------------------------------
-- fixtures
---------------------------------------------------------------------------------------------------
local NOW = 1798700000 -- 2026-12-31
local EXP = NOW + 21540
local function gv(itag, clen, mime, extra)
    -- a googlevideo-style address; & written as \u0026 the way YouTube's JSON does
    return string.format("https://rr3---sn-fake01.googlevideo.com/videoplayback?expire=%d\\u0026ei=FAKEei\\u0026ip=203.0.113.7" ..
        "\\u0026id=o-FAKEid\\u0026itag=%d\\u0026source=youtube\\u0026requiressl=yes\\u0026mime=%s\\u0026gir=yes\\u0026clen=%d" ..
        "\\u0026dur=212.045\\u0026lmt=1700000000000000\\u0026c=IOS_PRODUCER%s\\u0026sig=FAKEsig", EXP, itag, mime, clen, extra or "")
end
local function vfmt(itag, codec, w, h, fps, br, clen, cont, extra)
    cont = cont or "mp4"
    return string.format('{"itag":%d,"url":"%s","mimeType":"video/%s; codecs=\\"%s\\"","bitrate":%d,"width":%d,"height":%d,' ..
        '"initRange":{"start":"0","end":"738"},"indexRange":{"start":"739","end":"1250"},"lastModified":"1700000000000000",' ..
        '"contentLength":"%d","quality":"small","fps":%d,"qualityLabel":"%dp","projectionType":"RECTANGULAR",' ..
        '"averageBitrate":%d,"approxDurationMs":"212045"%s}',
        itag, gv(itag, clen, "video%2F" .. cont), cont, codec, br, w, h, clen, fps, math.min(w, h), math.floor(br * 0.8), extra or "")
end
local function afmt(itag, codec, br, clen, cont, extra)
    cont = cont or "mp4"
    return string.format('{"itag":%d,"url":"%s","mimeType":"audio/%s; codecs=\\"%s\\"","bitrate":%d,' ..
        '"lastModified":"1700000000000000","contentLength":"%d","quality":"tiny","projectionType":"RECTANGULAR",' ..
        '"averageBitrate":%d,"audioQuality":"AUDIO_QUALITY_MEDIUM","approxDurationMs":"212091","audioSampleRate":"48000",' ..
        '"audioChannels":2,"loudnessDb":-3.2%s}', itag, gv(itag, clen, "audio%2F" .. cont), cont, codec, br, clen, math.floor(br * 0.95), extra or "")
end
local function answer(status, sd, extra)
    return '{"responseContext":{"visitorData":"CgtGQUtFdmlzaXRvcg%3D%3D","serviceTrackingParams":[]},' ..
        '"playabilityStatus":' .. status .. (sd and (',"streamingData":' .. sd) or "") ..
        ',"videoDetails":{"videoId":"kTfIxtUre01","title":"A fabricated video \\u00e9t\\u00e9","lengthSeconds":"212",' ..
        '"channelId":"UCfake","isOwnerViewing":false,"shortDescription":"","isCrawlable":true,"author":"Test Channel",' ..
        '"isPrivate":false,"isUnpluggedCorpus":false,"isLiveContent":false' .. (extra and extra.vd or "") .. '}' ..
        (extra and extra.tail or "") .. '}'
end
local OKST = '{"status":"OK","playableInEmbed":true,"contextParams":"Q0FFU0FnZ0I="}'

-- ios_producer: H.264 + AAC only, no captions (as measured 2026-12-12)
local IOS = answer(OKST, '{"expiresInSeconds":"21540","formats":[' ..
    '{"itag":18,"url":"' .. gv(18, 13000000, "video%2Fmp4") .. '","mimeType":"video/mp4; codecs=\\"avc1.42001E, mp4a.40.2\\"",' ..
    '"bitrate":503000,"width":640,"height":360,"quality":"medium","fps":30,"qualityLabel":"360p","audioQuality":"AUDIO_QUALITY_LOW",' ..
    '"approxDurationMs":"212091","audioSampleRate":"44100","audioChannels":2}],"adaptiveFormats":[' ..
    table.concat({
        vfmt(136, "avc1.4d401f", 1280, 720, 30, 1500000, 26000000),
        vfmt(298, "avc1.4d4020", 1280, 720, 60, 2400000, 41000000),
        vfmt(135, "avc1.4d401e", 854, 480, 30, 650000, 11000000),
        vfmt(134, "avc1.4d401e", 640, 360, 30, 400000, 7000000),
        vfmt(133, "avc1.4d4015", 426, 240, 30, 220000, 3700000),
        vfmt(160, "avc1.4d400c", 256, 144, 30, 110000, 1900000),
        afmt(140, "mp4a.40.2", 130000, 3437000),
        afmt(139, "mp4a.40.5", 49000, 1300000),
    }, ",") .. '],"hlsManifestUrl":"https://manifest.googlevideo.com/api/manifest/hls_variant/fake/file/index.m3u8"}')

-- visionos: VP9 + AV1 + H.264, Opus + AAC, a dubbed second sound track, captions, a null field
local VIS = answer(OKST, '{"expiresInSeconds":"21540","adaptiveFormats":[' ..
    table.concat({
        vfmt(394, "av01.0.00M.08", 256, 144, 30, 80000, 1500000),
        vfmt(395, "av01.0.00M.08", 426, 240, 30, 150000, 2600000),
        vfmt(278, "vp9", 256, 144, 30, 95000, 1700000, "webm"),
        vfmt(242, "vp9", 426, 240, 30, 180000, 3100000, "webm"),
        vfmt(243, "vp9", 640, 360, 30, 330000, 5800000, "webm"),
        vfmt(133, "avc1.4d4015", 426, 240, 30, 220000, 3700000),
        vfmt(134, "avc1.4d401e", 640, 360, 30, 400000, 7000000),
        afmt(249, "opus", 52000, 1400000, "webm"),
        afmt(251, "opus", 135000, 3600000, "webm",
            ',"audioTrack":{"displayName":"English original","id":"en.4","audioIsDefault":true}'),
        afmt(251, "opus", 134000, 3590000, "webm",
            ',"audioTrack":{"displayName":"French","id":"fr.3","audioIsDefault":false},"drmFamilies":null'),
        afmt(140, "mp4a.40.2", 130000, 3437000, "mp4",
            ',"audioTrack":{"displayName":"English original","id":"en.4","audioIsDefault":true}'),
    }, ",") .. ']}', { tail = ',"captions":{"playerCaptionsTracklistRenderer":{"captionTracks":[' ..
        '{"baseUrl":"https://www.youtube.com/api/timedtext?v=kTfIxtUre01\\u0026lang=en","name":{"simpleText":"English"},' ..
        '"vssId":".en","languageCode":"en","isTranslatable":true},' ..
        '{"baseUrl":"https://www.youtube.com/api/timedtext?v=kTfIxtUre01\\u0026lang=fr\\u0026kind=asr","vssId":"a.fr",' ..
        '"languageCode":"fr","kind":"asr","isTranslatable":true}],"audioTracks":[]}}' })

local BOT = answer('{"status":"LOGIN_REQUIRED","reason":"Sign in to confirm you\\u2019re not a bot",' ..
    '"errorScreen":{"playerErrorMessageRenderer":{"subreason":{"runs":[{"text":"This helps protect our community. "},' ..
    '{"text":"Learn more"}]},"reason":{"simpleText":"Sign in to confirm you\\u2019re not a bot"}}},"skip":{}}')
local AGE = answer('{"status":"LOGIN_REQUIRED","reason":"Sign in to confirm your age","messages":["This video may be inappropriate for some users."]}')
local GONE = answer('{"status":"ERROR","reason":"Video unavailable","errorScreen":{"playerErrorMessageRenderer":' ..
    '{"subreason":{"simpleText":"This video has been removed by the uploader"}}}}')
local UNPL = answer('{"status":"UNPLAYABLE","reason":"This video is not available"}')
-- a web-like answer: every address needs YouTube's player JS (signatureCipher)
local CIPH = answer(OKST, '{"expiresInSeconds":"21540","adaptiveFormats":[' ..
    '{"itag":133,"mimeType":"video/mp4; codecs=\\"avc1.4d4015\\"","bitrate":220000,"width":426,"height":240,"fps":30,' ..
    '"signatureCipher":"s=FAKE%3Dsig\\u0026sp=sig\\u0026url=https://rr3---sn-fake01.googlevideo.com/videoplayback%3Fitag%3D133"},' ..
    '{"itag":140,"mimeType":"audio/mp4; codecs=\\"mp4a.40.2\\"","bitrate":130000,' ..
    '"signatureCipher":"s=FAKE%3Dsig\\u0026sp=sig\\u0026url=https://rr3---sn-fake01.googlevideo.com/videoplayback%3Fitag%3D140"}]}')
-- SABR only: formats listed without addresses, one streaming address for all
local SABR = answer(OKST, '{"expiresInSeconds":"21540","serverAbrStreamingUrl":"https://rr3---sn-fake01.googlevideo.com/videoplayback?sabr=1",' ..
    '"adaptiveFormats":[{"itag":133,"mimeType":"video/mp4; codecs=\\"avc1.4d4015\\"","bitrate":220000,"width":426,"height":240,"fps":30}]}')
local LIVE = answer(OKST, '{"expiresInSeconds":"21540","hlsManifestUrl":"https://manifest.googlevideo.com/api/manifest/hls_variant/fake.m3u8",' ..
    '"adaptiveFormats":[]}', { vd = ',"isLive":true' })
-- DRM and OTF formats are skipped; one plain format is left
local MIXED = answer(OKST, '{"expiresInSeconds":"21540","adaptiveFormats":[' ..
    vfmt(133, "avc1.4d4015", 426, 240, 30, 220000, 3700000, "mp4", ',"drmFamilies":["WIDEVINE"]') .. "," ..
    vfmt(160, "avc1.4d400c", 256, 144, 30, 110000, 1900000, "mp4", ',"type":"FORMAT_STREAM_TYPE_OTF"') .. "," ..
    vfmt(242, "vp9", 426, 240, 30, 180000, 3100000, "webm") .. "," ..
    afmt(140, "mp4a.40.2", 130000, 3437000) .. ']}')
-- a Short: portrait 240p (w 240, h 426)
local SHORT = answer(OKST, '{"expiresInSeconds":"21540","adaptiveFormats":[' ..
    vfmt(133, "avc1.4d4015", 240, 426, 30, 200000, 900000) .. "," .. vfmt(134, "avc1.4d401e", 360, 640, 30, 380000, 1700000) .. "," ..
    vfmt(160, "avc1.4d400c", 144, 256, 30, 100000, 450000) .. ']}')

-- yt-dlp -J (shape of yt-dlp's info dict; abridged)
local YTDLP = [[{"id":"kTfIxtUre01","title":"A fabricated video","uploader":"Test Channel","duration":212,"is_live":false,
"formats":[
 {"format_id":"sb0","format_note":"storyboard","ext":"mhtml","protocol":"mhtml","vcodec":"none","acodec":"none","url":"https://i.ytimg.com/sb/fake/storyboard3_L0/default.jpg"},
 {"format_id":"139","format_note":"low","ext":"m4a","protocol":"https","acodec":"mp4a.40.5","vcodec":"none","abr":48.8,"tbr":48.8,"filesize":1300000,"language_preference":10,
  "url":"https://rr3---sn-fake01.googlevideo.com/videoplayback?expire=]] .. EXP .. [[&ip=203.0.113.7&itag=139&clen=1300000&c=VISIONOS&sig=FAKE"},
 {"format_id":"140","format_note":"medium","ext":"m4a","protocol":"https","acodec":"mp4a.40.2","vcodec":"none","abr":129.5,"tbr":129.5,"filesize":3437000,"language_preference":10,
  "url":"https://rr3---sn-fake01.googlevideo.com/videoplayback?expire=]] .. EXP .. [[&ip=203.0.113.7&itag=140&clen=3437000&c=VISIONOS&sig=FAKE"},
 {"format_id":"140-1","format_note":"French","ext":"m4a","protocol":"https","acodec":"mp4a.40.2","vcodec":"none","abr":129.5,"filesize":3437000,"language_preference":-1,
  "url":"https://rr3---sn-fake01.googlevideo.com/videoplayback?expire=]] .. EXP .. [[&ip=203.0.113.7&itag=140&xtags=lang%3Dfr&c=VISIONOS&sig=FAKE"},
 {"format_id":"160","format_note":"144p","ext":"mp4","protocol":"https","vcodec":"avc1.4d400c","acodec":"none","width":256,"height":144,"fps":30,"tbr":88.1,"filesize":1900000,
  "url":"https://rr3---sn-fake01.googlevideo.com/videoplayback?expire=]] .. EXP .. [[&ip=203.0.113.7&itag=160&clen=1900000&c=VISIONOS&sig=FAKE"},
 {"format_id":"242","format_note":"240p","ext":"webm","protocol":"https","vcodec":"vp09.00.20.08","acodec":"none","width":426,"height":240,"fps":30,"tbr":151.2,"filesize":3100000,
  "url":"https://rr3---sn-fake01.googlevideo.com/videoplayback?expire=]] .. EXP .. [[&ip=203.0.113.7&itag=242&clen=3100000&c=VISIONOS&sig=FAKE"},
 {"format_id":"395","format_note":"240p","ext":"mp4","protocol":"https","vcodec":"av01.0.00M.08","acodec":"none","width":426,"height":240,"fps":30,"tbr":120.0,"filesize":2600000,
  "url":"https://rr3---sn-fake01.googlevideo.com/videoplayback?expire=]] .. EXP .. [[&ip=203.0.113.7&itag=395&c=VISIONOS&sig=FAKE"},
 {"format_id":"133","format_note":"240p","ext":"mp4","protocol":"https","vcodec":"avc1.4d4015","acodec":"none","width":426,"height":240,"fps":30,"tbr":201.0,"filesize":3700000,
  "url":"https://rr3---sn-fake01.googlevideo.com/videoplayback?expire=]] .. EXP .. [[&ip=203.0.113.7&itag=133&clen=3700000&c=VISIONOS&sig=FAKE"},
 {"format_id":"91","format_note":"144p","ext":"mp4","protocol":"m3u8_native","vcodec":"avc1.4D400C","acodec":"mp4a.40.5","width":256,"height":144,"fps":30,"tbr":200,
  "url":"https://manifest.googlevideo.com/api/manifest/hls_playlist/fake/itag/91/index.m3u8"},
 {"format_id":"18","format_note":"360p","ext":"mp4","protocol":"https","vcodec":"avc1.42001E","acodec":"mp4a.40.2","width":640,"height":360,"fps":30,"tbr":503,"filesize_approx":13000000,
  "url":"https://rr3---sn-fake01.googlevideo.com/videoplayback?expire=]] .. EXP .. [[&ip=203.0.113.7&itag=18&c=VISIONOS&sig=FAKE"}
]}]]

---------------------------------------------------------------------------------------------------
-- 1. the request is the one the player sends (serve() in ktyt_player.lua)
---------------------------------------------------------------------------------------------------
do
    local R = S.request("ios_producer", "kTfIxtUre01", "")
    eq(R.url, "https://www.youtube.com/youtubei/v1/player?prettyPrint=false", "request url")
    eq(R.method, "POST", "request method")
    local H = S.headerMap(R.headers)
    eq(H["X-YouTube-Client-Name"], "92", "client name header")
    eq(H["X-YouTube-Client-Version"], "0.147.945", "client version header")
    eq(H["Content-Type"], "application/json", "content type")
    eq(H["X-Goog-Visitor-Id"], nil, "no visitor header without visitor data")
    local b = json.decode(R.body)
    eq(b.videoId, "kTfIxtUre01", "body video id")
    eq(b.context.client.clientName, "IOS_PRODUCER", "body client name")
    eq(b.context.client.deviceModel, "iPhone16,2", "body device model")
    eq(b.context.client.visitorData, nil, "body no visitor data")
    eq(b.contentCheckOk, true, "body contentCheckOk")
    eq(b.playbackContext.contentPlaybackContext.html5Preference, "HTML5_PREF_WANTS", "body html5Preference")
    local R2 = S.request(S.CLIENTS.visionos, "abc_DEF-123", "CgtGQUtF%3D%3D")
    eq(S.headerMap(R2.headers)["X-Goog-Visitor-Id"], "CgtGQUtF%3D%3D", "visitor header")
    eq(json.decode(R2.body).context.client.visitorData, "CgtGQUtF%3D%3D", "body visitor data")
    check(S.request("ios_producer", "bad id!", "") == nil, "bad id refused")
    check(S.request("ios_producer", string.rep("a", 21), "") == nil, "long id refused")
    check(S.request("ios_producer", "abc", "x\"y") == nil, "bad visitor data refused")
    check(S.request("nope", "abc", "") == nil, "unknown client refused")
    -- the copy of the client table matches the player's (so the two can't drift apart)
    local f = io.open(DIR .. "/ktyt_player.lua", "r")
    if f then
        local src = f:read("*a"); f:close()
        for key, c in pairs(S.CLIENTS) do
            local block = src:match("\n    " .. key .. " = (%b{})")
            check(block ~= nil, "player has client " .. key)
            if block then
                eq(block:match('version = "([^"]+)"'), c.version, key .. " version matches the player")
                eq(tonumber(block:match("id = (%d+)")), c.id, key .. " id matches the player")
                eq(block:match('name = "([^"]+)"'), c.name, key .. " name matches the player")
                check(block:find(c.ua, 1, true) ~= nil, key .. " user agent matches the player")
                for k, v in pairs(c.client) do check(block:find(k .. ' = "' .. v .. '"', 1, true) ~= nil, key .. " " .. k .. " matches") end
            end
        end
        check(src:find("contentCheckOk = true, racyCheckOk = true", 1, true) ~= nil, "player body has the same flags")
        check(src:find('html5Preference = "HTML5_PREF_WANTS"', 1, true) ~= nil, "player body has html5Preference")
    else
        check(false, "ktyt_player.lua readable")
    end
end

---------------------------------------------------------------------------------------------------
-- 2. ios_producer answer
---------------------------------------------------------------------------------------------------
do
    local r = S.parse(IOS, "ios_producer")
    check(r.ok, "ios ok")
    eq(r.status, "OK", "ios status")
    eq(#r.video, 6, "ios video formats")
    eq(#r.audio, 2, "ios audio formats")
    eq(#r.muxed, 1, "ios muxed formats (itag 18)")
    eq(r.caps, nil, "ios has no captions")
    eq(r.exp, 21540, "ios expiresInSeconds")
    eq(r.dur, 212, "ios duration")
    eq(r.title, "A fabricated video \195\169t\195\169", "ios title (\\u escapes)")
    eq(r.cipher, 0, "ios no cipher")
    local v133 = nil
    for _, v in ipairs(r.video) do if v.itag == 133 then v133 = v end end
    eq(v133.fam, "avc1", "133 codec family")
    eq(v133.codec, "avc1.4d4015", "133 codec")
    eq(v133.size, 3700000, "133 contentLength (string in the JSON)")
    eq(v133.w, 426, "133 width"); eq(v133.h, 240, "133 height")
    check(v133.u:find("&ip=203.0.113.7&", 1, true) ~= nil, "\\u0026 decoded to &")
    local i = S.urlInfo(v133.u)
    eq(i.expire, EXP, "urlInfo expire"); eq(i.ip, "203.0.113.7", "urlInfo ip"); eq(i.clen, 3700000, "urlInfo clen")
    eq(i.c, "IOS_PRODUCER", "urlInfo client"); eq(i.n, false, "urlInfo no n parameter"); eq(i.dur, 212.045, "urlInfo dur")
    local want = { tiny = 160, small = 133, medium = 134, large = 135, hd720 = 136 }
    for q, itag in pairs(want) do eq(S.pick(r.video, "v", { q = q }).itag, itag, "ios pick " .. q) end
    eq(S.pick(r.video, "v", { height = 300 }).itag, 133, "ios pick 300 -> 240p (from below)")
    eq(S.pick(r.video, "v", { height = 100 }).itag, 160, "ios pick 100 -> smallest above")
    eq(S.pick(r.audio, "a").itag, 140, "ios audio AAC-LC 128k before HE-AAC")
    local N, why = S.native(r, { id = "kTfIxtUre01", q = "small", sound = true, at = 12.5, now = NOW })
    check(N ~= nil, "native N: " .. tostring(why))
    eq(N.itag, 133, "N itag"); eq(N.h, 240, "N h"); eq(N.w, 426, "N w"); eq(N.at, 12.5, "N at")
    eq(N.m, 'video/mp4; codecs="avc1.4d4015"', "N mime")
    check(N.a:find("itag=140", 1, true) ~= nil, "N audio is 140")
    eq(N.expire_at, EXP, "N expiry from the address"); eq(N.id, "kTfIxtUre01", "N id"); eq(N.client, "ios_producer", "N client")
    local N2 = S.native(r, { q = "small", sound = false, now = NOW })
    eq(N2.a, "", "no sound -> empty audio address (as kt.N)")
    local N3, why3 = S.native(r, { q = "small", now = EXP })
    eq(N3, nil, "expired addresses refused"); eq(why3, "stream addresses expired", "expired why")
    -- bytes per minute of what download-ahead would fetch
    eq(S.bytes(v133), 3700000, "bytes from contentLength")
    eq(S.bytes({ br = 240000 }, 60), 1800000, "bytes from bitrate x duration")
    -- the hook in one call, from the raw text
    local Nr, whyr, rr = S.resolve(IOS, { q = "tiny", sound = true, now = NOW, client = "ios_producer" })
    eq(Nr and Nr.itag, 160, "resolve tiny " .. tostring(whyr)); eq(rr.client, "ios_producer", "resolve keeps the client")
end

---------------------------------------------------------------------------------------------------
-- 3. visionos answer: codecs, AV1 left out, dubbed track, captions, null field
---------------------------------------------------------------------------------------------------
do
    local r = S.parse(VIS, "visionos")
    check(r.ok, "visionos ok")
    eq(#r.video, 5, "visionos video formats (AV1 skipped: ktvdec has no AV1 decoder)")
    eq(#r.audio, 3, "visionos default sound tracks only (249, 251 en, 140 en; not 251 fr)")
    eq(S.pick(r.video, "v", { q = "small" }).itag, 242, "auto codec 240p -> VP9 242 (as kt.pick)")
    eq(S.pick(r.video, "v", { q = "small", codec = "h264" }).itag, 133, "h264 240p -> 133")
    eq(S.pick(r.video, "v", { q = "tiny" }).itag, 278, "auto 144p -> VP9 278 (never AV1 394)")
    eq(S.pick(r.video, "v", { q = "medium" }).itag, 243, "auto 360p -> 243")
    eq(S.pick(r.video, "v", { q = "small", prefer = { "avc1", "vp9" } }).itag, 133, "prefer list")
    eq(S.pick(r.audio, "a").itag, 140, "AAC before Opus")
    local noaac = {}
    for _, a in ipairs(r.audio) do if a.fam ~= "mp4a" then noaac[#noaac + 1] = a end end
    eq(S.pick(noaac, "a").itag, 251, "Opus nearest 128k")
    for _, a in ipairs(r.audio) do check(a.lang ~= "fr.3", "French dub filtered out") end
    check(r.caps ~= nil and #r.caps == 2, "captions read")
    eq(r.caps[1].l, "en", "caption language"); eq(r.caps[2].asr, true, "asr track"); eq(r.caps[1].tr, true, "translatable")
    check(r.caps[1].u:find("&lang=en", 1, true) ~= nil, "caption url decoded")
end

---------------------------------------------------------------------------------------------------
-- 4. refusals and odd answers
---------------------------------------------------------------------------------------------------
do
    local r = S.parse(BOT, "ios_producer")
    eq(r.ok, false, "bot not ok"); eq(r.status, "LOGIN_REQUIRED", "bot status"); eq(r.bot, true, "bot flagged")
    eq(r.retry, "next", "bot -> next client"); eq(r.subreason, "This helps protect our community. Learn more", "subreason runs")
    local N, why = S.native(r, {})
    eq(N, nil, "bot no N"); check(why:find("not a bot", 1, true) ~= nil, "bot why: " .. tostring(why))
    r = S.parse(AGE)
    eq(r.age, true, "age flagged"); eq(r.bot, false, "age not bot"); eq(r.reason, "Sign in to confirm your age", "age reason")
    r = S.parse(GONE)
    eq(r.retry, "fatal", "removed video -> fatal"); eq(r.subreason, "This video has been removed by the uploader", "simpleText subreason")
    r = S.parse(UNPL)
    eq(r.retry, "next", "unplayable -> next client"); eq(r.reason, "This video is not available", "unplayable reason")
    r = S.parse(CIPH, "web")
    eq(r.ok, false, "cipher-only not ok"); eq(r.cipher, 2, "cipher count")
    check(r.reason:find("ciphered", 1, true) ~= nil, "cipher reason"); eq(r.skipped[1].why, "cipher", "skip reason cipher")
    r = S.parse(SABR)
    eq(r.ok, false, "sabr not ok"); eq(r.sabr, true, "sabr flagged"); eq(r.reason, "only SABR streams", "sabr reason")
    r = S.parse(LIVE)
    eq(r.retry, "live", "live -> embed"); check(r.hls ~= nil, "live hls address kept"); eq(r.live, true, "live flag")
    r = S.parse(MIXED)
    eq(#r.video, 1, "drm and otf skipped"); eq(r.video[1].itag, 242, "plain one kept")
    local why = {}
    for _, s in ipairs(r.skipped) do why[s.itag] = s.why end
    eq(why[133], "drm", "drm reason"); eq(why[160], "otf", "otf reason")
    r = S.parse(SHORT)
    eq(S.pick(r.video, "v", { q = "small" }).itag, 133, "portrait short: 240 wide counts as 240p")
    eq(S.pick(r.video, "v", { q = "medium" }).itag, 134, "portrait short 360p")
    r = S.parse("not json")
    eq(r.ok, false, "garbage not ok"); eq(r.status, "BAD", "garbage status")
    r = S.parse('{"playabilityStatus":{"status":"OK"}}')
    eq(r.retry, "next", "OK without streams -> next"); eq(r.reason, "no streamingData", "no streamingData reason")
    r = S.parse('{"playabilityStatus":null,"streamingData":null,"videoDetails":null}')
    eq(r.ok, false, "all-null answer handled")
    local N, w2 = S.resolve("{", {})
    eq(N, nil, "resolve garbage"); eq(w2, "bad JSON", "resolve garbage why")
    -- only a combined format left: N uses it, with no separate sound
    local only18 = S.parse(answer(OKST, '{"expiresInSeconds":"21540","formats":[{"itag":18,"url":"' .. gv(18, 13000000, "video%2Fmp4") ..
        '","mimeType":"video/mp4; codecs=\\"avc1.42001E, mp4a.40.2\\"","bitrate":503000,"width":640,"height":360,"fps":30}],' ..
        '"adaptiveFormats":[]}'))
    eq(only18.ok, false, "no adaptive -> not ok (the page also needs adaptive)")
    only18.ok = true
    local N18 = S.native(only18, { sound = true, now = NOW })
    eq(N18 and N18.itag, 18, "muxed fallback"); eq(N18 and N18.a, "", "muxed has its own sound")
end

---------------------------------------------------------------------------------------------------
-- 5. yt-dlp -J (a PC helper's answer)
---------------------------------------------------------------------------------------------------
do
    local N, why, r = S.resolve(YTDLP, { q = "small", sound = true, now = NOW })
    check(N ~= nil, "yt-dlp N: " .. tostring(why))
    eq(r.client, "yt-dlp", "yt-dlp detected")
    eq(#r.video, 3, "yt-dlp video formats (160, 242, 133; AV1 395 skipped)")
    eq(#r.audio, 2, "yt-dlp default sound only (139, 140)")
    eq(#r.muxed, 1, "yt-dlp muxed https (18; HLS 91 skipped)")
    eq(N.itag, 242, "yt-dlp pick 240p auto -> VP9")
    check(N.a:find("itag=140", 1, true) ~= nil, "yt-dlp audio 140")
    eq(N.expire_at, EXP, "yt-dlp expiry from address")
    local w = {}
    for _, s in ipairs(r.skipped) do w[tostring(s.itag)] = s.why end
    eq(w["91"], "protocol m3u8_native", "HLS skipped"); check(w["nil"] == "protocol mhtml" or w["nil"] == "storyboard", "storyboard skipped")
    local Nh = S.resolve(YTDLP, { q = "small", codec = "h264", now = NOW })
    eq(Nh.itag, 133, "yt-dlp h264"); eq(Nh.a, "", "yt-dlp no sound")
    eq(S.resolve(YTDLP, { q = "tiny", now = NOW }).itag, 160, "yt-dlp tiny (AV1 never)")
end

---------------------------------------------------------------------------------------------------
-- 6. byte ranges for download-ahead
---------------------------------------------------------------------------------------------------
do
    local u = "https://rr3---sn-fake01.googlevideo.com/videoplayback?itag=133"
    local rs = S.ranges(u, 25 * 1024 * 1024)
    eq(#rs, 3, "25 MiB in 10 MiB pieces")
    eq(rs[1], u .. "&range=0-10485759", "first range")
    eq(rs[3], u .. "&range=20971520-26214399", "last range ends at size-1")
    eq(#S.ranges(u, 10 * 1024 * 1024), 1, "exactly one piece")
    eq(#S.ranges(u, 0), 0, "nothing for size 0")
    eq(S.ranges("https://x.test/v", 5, 2)[3], "https://x.test/v?range=4-4", "? when the address has no query")
end

---------------------------------------------------------------------------------------------------
-- 6b. address cache
---------------------------------------------------------------------------------------------------
do
    local r = S.parse(IOS, "ios_producer")
    local o = { q = "small", sound = true }
    local N = S.native(r, { id = "kTfIxtUre01", q = "small", sound = true, at = 30, now = NOW })
    local C = S.cache(2)
    C:put(N, o)
    local G = C:get("kTfIxtUre01", { q = "small", sound = true, at = 99 }, NOW + 3600)
    eq(G and G.itag, 133, "cache hit within the expiry"); eq(G and G.at, 99, "cache hit takes the new start")
    eq(N.at, 30, "cached entry not changed by a hit")
    eq(C:get("kTfIxtUre01", { q = "medium", sound = true }, NOW), nil, "other quality: miss")
    eq(C:get("kTfIxtUre01", { q = "small", sound = false }, NOW), nil, "other sound choice: miss")
    eq(C:get("kTfIxtUre01", o, EXP - 60), nil, "within 2 min of expiry: miss")
    eq(#C.list, 0, "expired entry dropped")
    C:put(N, o)
    C:put({ id = "b", u = "https://x/videoplayback?expire=" .. EXP }, o)
    C:put({ id = "c", u = "https://x/videoplayback?expire=" .. EXP }, o)
    eq(#C.list, 2, "cache keeps at most max entries")
    eq(C:get("kTfIxtUre01", o, NOW), nil, "oldest entry evicted")
    check(C:get("c", o, NOW) ~= nil, "newest entry kept")
    C:drop("c"); eq(C:get("c", o, NOW), nil, "drop")
    C:put({ id = "d", u = "https://x/no-expiry" }, o); eq(C:get("d", o, NOW), nil, "address without expiry not cached")
end

---------------------------------------------------------------------------------------------------
-- 7. same choice as the page's kt.pick (JavaScript), if node is installed
---------------------------------------------------------------------------------------------------
do
    local f = io.open(DIR .. "/ktyt_player.lua", "r")
    local src = f and f:read("*a") or ""
    if f then f:close() end
    local js = src:match("(kt%.pick = function%(list, kind%){.-\n};)\nkt%.curT")
    local okNode = os.execute("node --version >/dev/null 2>&1")
    if okNode == true or okNode == 0 then okNode = true else okNode = false end
    check(js ~= nil, "kt.pick found in ktyt_player.lua")
    if js and okNode then
        local seed = 12345
        local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return math.floor(seed / 65536) % n end
        local FAM = { { "avc1", 'video/mp4; codecs="avc1.4d401e"' }, { "vp9", 'video/webm; codecs="vp9"' },
            { "vp9", 'video/webm; codecs="vp09.00.20.08"' }, { "av01", 'video/mp4; codecs="av01.0.00M.08"' } }
        local AFAM = { { "mp4a", 'audio/mp4; codecs="mp4a.40.2"', "mp4a.40.2" }, { "mp4a", 'audio/mp4; codecs="mp4a.40.5"', "mp4a.40.5" },
            { "opus", 'audio/webm; codecs="opus"', "opus" } }
        local HS = { 144, 240, 360, 480, 720, 1080 }
        local Q = { "tiny", "small", "medium", "large", "hd720" }
        local cases = {}
        for c = 1, 400 do
            local n, list, alist = 1 + rnd(8), {}, {}
            for k = 1, n do
                local fm, h = FAM[1 + rnd(#FAM)], HS[1 + rnd(#HS)]
                local portrait = rnd(5) == 0
                local w = math.floor(h * 16 / 9)
                list[k] = { itag = c * 100 + k, m = fm[2], fam = fm[1], codec = fm[2]:match('codecs="([^"]+)"'), u = "x",
                    w = portrait and h or w, h = portrait and w or h, fps = rnd(4) == 0 and 60 or 30, br = 1000 * (50 + rnd(2000)) }
            end
            for k = 1, 1 + rnd(4) do
                local fm = AFAM[1 + rnd(#AFAM)]
                alist[k] = { itag = c * 100 + 50 + k, m = fm[2], fam = fm[1], codec = fm[3], u = "x", w = 0, h = 0, fps = 30,
                    br = rnd(6) == 0 and 0 or 1000 * (30 + rnd(200)) }
            end
            cases[c] = { v = list, a = alist, q = Q[1 + rnd(#Q)], codec = rnd(2) == 0 and "h264" or "auto" }
        end
        local tmp = os.tmpname()
        local fj = io.open(tmp .. ".json", "w"); fj:write(json.encode(cases)); fj:close()
        local script = "var fs=require('fs');var cases=JSON.parse(fs.readFileSync(" .. string.format("%q", tmp .. ".json") .. "));\n" ..
            "var kt={native:1,D:{id:'x'},noN:{},HEIGHT:{tiny:144,small:240,medium:360,large:480,hd720:720},V:{canPlayType:function(){return 'probably';}}};\n" ..
            js .. "\nvar out=[];cases.forEach(function(c){kt.q=c.q;kt.codec=c.codec;\n" ..
            "var pv=kt.pick(c.v.map(function(f){return {m:f.m,h:f.h,w:f.w,fps:f.fps,br:f.br,itag:f.itag};}),'v');\n" ..
            "var pa=kt.pick(c.a.map(function(f){return {m:f.m,h:0,w:0,fps:30,br:f.br,itag:f.itag};}),'a');\n" ..
            "out.push([pv?pv.itag:0,pa?pa.itag:0]);});console.log(JSON.stringify(out));\n"
        local fs = io.open(tmp .. ".js", "w"); fs:write(script); fs:close()
        local p = io.popen("node " .. tmp .. ".js 2>&1")
        local res = p:read("*a"); p:close()
        os.remove(tmp .. ".js"); os.remove(tmp .. ".json"); os.remove(tmp)
        local ok, out = pcall(json.decode, res)
        check(ok and type(out) == "table" and #out == #cases, "node ran kt.pick: " .. res:sub(1, 200))
        if ok and type(out) == "table" then
            local vsame, asame = 0, 0
            for c, case in ipairs(cases) do
                local opts = { q = case.q, codec = case.codec }
                local lv, la = S.pick(case.v, "v", opts), S.pick(case.a, "a", opts)
                local byitag = {}
                for _, x in ipairs(case.v) do byitag[x.itag] = x end
                for _, x in ipairs(case.a) do byitag[x.itag] = x end
                local jv, ja = byitag[out[c][1]], byitag[out[c][2]]
                -- the same rank (kt.pick has no tie-break; ours takes the lower bitrate among equals)
                local okv = (jv == nil and lv == nil) or (jv and lv and (S.vkey(jv, opts) == S.vkey(lv, opts) and
                    (jv.fam == lv.fam or (jv.fam == "vp9" and lv.fam == "vp9"))))
                if okv then vsame = vsame + 1 else
                    print(string.format("  case %d: js %s lua %s", c, tostring(jv and jv.itag), tostring(lv and lv.itag)))
                end
                local oka = (ja == nil and la == nil) or (ja and la and S.akey(ja) == S.akey(la))
                if oka then asame = asame + 1 end
            end
            eq(vsame, #cases, "video choice equals kt.pick's in every random case")
            eq(asame, #cases, "sound choice equals kt.pick's in every random case")
        end
    elseif not okNode then
        print("(node not found: skipping the comparison with the page's kt.pick)")
    end
end

print(string.format("%d checks, %d failed", checks, failed))
os.exit(failed == 0 and 0 or 1)
