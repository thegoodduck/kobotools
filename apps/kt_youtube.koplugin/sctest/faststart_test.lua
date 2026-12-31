-- Tests of the Native engine's fast start (ktyt_player.lua, "Fast start"): saved stream addresses
-- (hit / miss / expired / other quality, saved to a file and read back, dropped when refused), the PC bridge
-- path (no Chromium, offset of a transcode from the middle, seeks, PC off), the fallback to Chromium,
-- captions, and the Settings keys in main.lua. KOReader, Chromium and ktvdec are stand-ins: no process
-- is started. Run from the repo root: luajit apps/kt_youtube.koplugin/sctest/faststart_test.lua
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
local plugin = here .. "/.."
package.path = plugin .. "/?.lua;" .. here .. "/?.lua;" .. package.path
local K = dofile(here .. "/kostubs.lua")
local json = K.json

local checks, failed = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then failed = failed + 1; print("FAIL: " .. tostring(what)) end
    return ok
end

-- ktvdec stand-in: every start is recorded; its status is what the test sets
local V = { starts = {}, state = "playing", pos = 0, dur = 0, err = nil }
local function handle(o)
    local h = { o = o, stopped = false, seeks = {}, paused = false }
    function h:status() return { state = V.state, pos = V.pos, dur = V.dur, err = V.err } end
    function h:stop() self.stopped = true end
    function h:seek(t) self.seeks[#self.seeks + 1] = t end
    function h:pause() self.paused = true end
    function h:resume() self.paused = false end
    function h:volume() end
    return h
end
package.loaded["ktvideo"] = { available = function() return true end, caFile = function() return nil end,
    start = function(o) V.starts[#V.starts + 1] = o; return handle(o) end }
package.loaded["device"] = { screen = { isBGRFrameBuffer = function() return true end } }
package.loaded["ktyt_cache"] = { forNative = function() return nil end, bridge_down_until = 0 }

local P = dofile(plugin .. "/ktyt_player.lua")
local ST = require("ktyt_streams")

local NOW = os.time()
local function gv(id, itag, exp)
    return string.format("https://rr1---sn-x.googlevideo.com/videoplayback?expire=%d&itag=%d&ip=192.0.2.1&clen=1000&dur=60.0&id=%s",
        exp or (NOW + 21540), itag or 18, id)
end
local function store(t)
    t = t or {}
    return { get = function(_, k, d) local v = t[k]; if v == nil then return d end return v end, t = t }
end
local tmpd = os.tmpname(); os.remove(tmpd); os.execute("mkdir -p " .. tmpd)
local cachefile = tmpd .. "/addr-cache.json"

-- a session with Chromium replaced by counters (state "off" until the test says otherwise)
local function session(o)
    o = o or {}
    local s = P.new({ native = true, direct = true, codec = o.codec or "auto", audio = o.audio or false,
        store = store(o.settings), addr_cache = o.file == false and nil or (o.file or cachefile), bridge = o.bridge or false,
        http = o.http })
    s.geo = { vw = 1072, vh = 608, rot = 0, cap = 1 }
    s.nat_fmt = "bgrx"
    s.quality = o.q or "small"
    s.starts_n, s.evals = 0, {}
    s.start = function(self) self.starts_n = self.starts_n + 1; self.state = "starting"; return true end
    s.eval = function(self, e, cb) self.evals[#self.evals + 1] = e; if cb then cb(nil) end end
    s.ticks = {}
    s:on("tick", function(st) s.ticks[#s.ticks + 1] = st end)
    s.died_n = 0
    s:on("died", function() s.died_n = s.died_n + 1 end)
    if o.state then s.state = o.state end
    return s
end
local function hasEval(s, pat) for _, e in ipairs(s.evals) do if e:find(pat, 1, true) then return true end end end

---------------------------------------------------------------------------------------------------
-- pure helpers
---------------------------------------------------------------------------------------------------
check(P.cacheSizeName(500) == "500 MB" and P.cacheSizeName(1000) == "1 GB" and P.cacheSizeName(2048) == "2 GB"
    and P.cacheSizeName(4096) == "4 GB", "storage names")
check(#P.CACHE_SIZES >= 3, "storage choices")
do
    local c = ST.cache(4)
    c:put({ id = "aaaaaaaaaaa", u = gv("aaaaaaaaaaa"), a = "" }, { q = "small" })
    c:put({ id = "bbbbbbbbbbb", u = gv("bbbbbbbbbbb", 18, NOW + 60), a = "" }, { q = "small" }) -- expires in 1 min
    local cues = {}
    P.cuesPut(cues, "aaaaaaaaaaa", { { 0, 1, "x" } })
    local d = P.addrDump(c, cues, NOW)
    check(#d.list == 1 and d.list[1].N.id == "aaaaaaaaaaa", "dump keeps only fresh entries")
    local txt = json.encode(d)
    local c2, cues2 = ST.cache(4), {}
    P.addrLoad(c2, cues2, json.decode(txt), NOW)
    check(c2:get("aaaaaaaaaaa", { q = "small" }, NOW) and c2:get("aaaaaaaaaaa", { q = "small" }, NOW).u == gv("aaaaaaaaaaa"), "dump -> load round trip")
    check(cues2[1] and cues2[1].id == "aaaaaaaaaaa" and cues2[1].c[1][3] == "x", "captions round trip")
    -- a hand-edited / damaged file can't put anything odd on ktvdec's command line
    local bad = { v = 1, list = {
        { N = { id = "ccccccccccc", u = "http://plain/x" }, k = "small|auto|-", e = NOW + 9999 },
        { N = { id = "ddddddddddd", u = "https://x.googlevideo.com/v?a='b" }, k = "small|auto|-", e = NOW + 9999 },
        { N = { id = "../etc", u = gv("e") }, k = "small|auto|-", e = NOW + 9999 },
        { N = { id = "fffffffffff", u = gv("fffffffffff"), a = "https://x.googlevideo.com/a b" }, k = "small|auto|-", e = NOW + 9999 },
        { N = { id = "ggggggggggg", u = gv("ggggggggggg") }, k = "small|auto|-", e = NOW - 5 },
        "junk", { N = "x" } } }
    local c3 = ST.cache(8)
    P.addrLoad(c3, {}, bad, NOW)
    check(#c3.list == 1 and c3.list[1].N.id == "fffffffffff" and c3.list[1].N.a == "", "load refuses bad entries, clears a bad sound address")
    P.addrLoad(c3, {}, { v = 2, list = {} }, NOW)
    P.addrLoad(c3, {}, "x", NOW)
    check(#c3.list == 1, "unknown file versions are ignored")
    local cl = {}
    for i = 1, P.CUES_MAX + 3 do P.cuesPut(cl, "id" .. i, { { 0, 1, "c" .. i } }) end
    check(#cl == P.CUES_MAX and cl[1].id == "id" .. (P.CUES_MAX + 3), "captions: newest first, capped")
    P.cuesPut(cl, "id5", { { 0, 1, "again" } })
    check(cl[1].id == "id5" and #cl == P.CUES_MAX, "captions: replaced, moved to the front")
end

---------------------------------------------------------------------------------------------------
-- saved addresses
---------------------------------------------------------------------------------------------------
os.remove(cachefile)
local ID = "dQw4w9WgXcQ"
do
    local s = session()
    s:load(ID, 0)
    check(#V.starts == 0 and s.starts_n == 1 and not s.fast, "miss (nothing saved): Chromium is started, no ktvdec yet")
    -- the page found the addresses (the normal path)
    s.state = "ready"
    s:natUpdate({ id = ID, q = "small", nat = { n = 1, id = ID, u = gv(ID), a = "", at = 0, itag = 18, m = "video/mp4", h = 240, w = 426 } })
    check(#V.starts == 1 and V.starts[1].url == gv(ID), "page's addresses reach ktvdec")
    local f = io.open(cachefile, "r")
    check(f ~= nil, "addresses saved to the file")
    if f then local t = f:read("*a"); f:close(); check(t:find(ID, 1, true) ~= nil, "file holds the video") end
    -- captions arrive from the page: kept with them
    s.eval = function(self, e, cb) self.evals[#self.evals + 1] = e; if cb then cb('[[1,2,"hi"]]') end end
    s:natUpdate({ id = ID, q = "small", cn = 1, nat = { n = 1, id = ID, u = gv(ID), a = "" } })
    check(s.cues and s.cues[1][3] == "hi", "captions fetched")
end
do
    -- a new session (app restarted): starts from the file at once, without Chromium
    V.starts = {}
    local s = session()
    s:load(ID, 42)
    check(#V.starts == 1 and V.starts[1].url == gv(ID) and V.starts[1].start == 42, "hit: ktvdec started from the saved address at the resume place")
    check(s.starts_n == 0 and s.fast and s.fast.via == "cache", "hit: Chromium not started")
    check(s.cues and s.cues[1][3] == "hi", "hit: saved captions are used")
    -- status ticks without the page
    V.state, V.pos, V.dur = "playing", 45.5, 60
    s.fast_t = nil
    s:poll()
    local st = s.ticks[#s.ticks]
    check(st and st.id == ID and st.s == 1 and st.t == 45.5 and st.d == 60, "fast start: the player gets status ticks")
    -- commands go to ktvdec
    s:cmd("pause")
    check(s.nat.paused, "pause reaches ktvdec")
    s:cmd("seek", 10)
    check(s.nat.seeks[1] == 55.5, "seek reaches ktvdec")
    -- the page's status (Chromium running for something else) doesn't stop it
    s.state = "ready"
    s.cdp = { alive = true, poll = function() end }
    s.eval = function(self, e, cb) self.evals[#self.evals + 1] = e; if cb and e:find("kt.status") then cb('{"api":1,"m":"i","s":-1}') elseif cb then cb(nil) end end
    s.last_status_t = nil
    s:poll()
    check(s.nat and not s.nat.stopped and s.fast, "the page's own status doesn't stop a fast start")
    s.cdp = nil
    -- Chromium dying meanwhile: the video plays on
    s.state = "ready"
    s.cdp = { alive = false, reap = function() end, killNow = function() end, status = 0 }
    s:died("test")
    check(s.nat and s.died_n == 0, "Chromium dying doesn't stop a fast start (no restart of the player)")
    s.cdp = nil
end
do
    -- addresses ktvdec never played (refused) are not saved
    local f5 = tmpd .. "/refused.json"
    V.state = "opening"
    local s = session({ file = f5 })
    s:natUpdate({ id = ID, q = "small", nat = { n = 1, id = ID, u = gv(ID), a = "" } })
    V.state, V.err = "error", "HTTP 403"
    s:natUpdate({ id = ID, q = "small", nat = { n = 1, id = ID, u = gv(ID), a = "" } })
    check(hasEval(s, "kt.natFail("), "refused on the normal path: the page plays it")
    V.state, V.err = "playing", nil
    V.starts = {}
    s = session({ file = f5 })
    s:load(ID, 0)
    check(#V.starts == 0 and not s.fast, "refused addresses were not saved")
end
do
    -- other choices: no hit
    V.starts = {}
    local s = session({ q = "medium" })
    s:load(ID, 0)
    check(#V.starts == 0 and s.starts_n == 1, "other quality: miss")
    s = session({ codec = "h264" })
    s:load(ID, 0)
    check(#V.starts == 0, "other codec choice: miss")
    s = session({ audio = true })
    s:load(ID, 0)
    check(#V.starts == 0, "with sound: miss (the saved ones have no sound)")
    s = session()
    s:load("otherVideo1", 0)
    check(#V.starts == 0, "other video: miss")
    -- engine off: never
    s = session()
    s.opts.native = false
    s:load(ID, 0)
    check(#V.starts == 0, "Chromium engine: no fast start")
end
do
    -- expired: the page's addresses with 1 minute left are not reused
    local f2 = tmpd .. "/exp.json"
    local s = session({ file = f2 })
    s:natUpdate({ id = ID, q = "small", nat = { n = 1, id = ID, u = gv(ID, 18, os.time() + 60), a = "" } })
    V.starts = {}
    local s2 = session({ file = f2 })
    s2:load(ID, 0)
    check(#V.starts == 0 and s2.starts_n == 1, "expired addresses: miss, Chromium")
    -- sound and picture: the earlier expiry counts
    local s3 = session({ file = f2, audio = true })
    s3:natUpdate({ id = ID, q = "small", nat = { n = 2, id = ID, u = gv(ID, 18), a = gv(ID, 140, os.time() + 100) } })
    V.starts = {}
    local s4 = session({ file = f2, audio = true })
    s4:load(ID, 0)
    check(#V.starts == 0, "sound address about to expire: miss")
end
do
    -- refused (ktvdec error, e.g. another network): back to Chromium from the same place, entry dropped
    V.starts, V.state = {}, "playing"
    local s = session()
    s:load(ID, 20)
    check(s.fast and #V.starts == 1, "hit again")
    V.state, V.err, V.pos = "error", "HTTP 403", 3
    s.fast_t = nil
    s:poll()
    check(not s.fast and s.starts_n == 1 and s.want and s.want.id == ID and s.want.start == 20, "error: fallback to Chromium at the same place")
    local f = io.open(cachefile, "r"); local t = f and f:read("*a") or ""; if f then f:close() end
    check(not t:find(gv(ID), 1, true), "error: the refused addresses are dropped from the file")
    V.state, V.err = "playing", nil
    V.starts = {}
    s:load(ID, 0)
    check(#V.starts == 0, "after a fallback that video goes the normal way")
    -- fallback while Chromium is ready: the page loads the video
    s = session({ state = "ready" })
    s:natUpdate({ id = ID, q = "small", nat = { n = 5, id = ID, u = gv(ID), a = "" } })
    local s2 = session({ state = "ready" })
    s2:load(ID, 0)
    check(s2.fast and not hasEval(s2, "kt.load("), "hit with Chromium ready: the page doesn't load the video")
    s2:fastFail("test", 7)
    check(hasEval(s2, 'kt.load("' .. ID .. '", 7)') and s2.starts_n == 0, "fallback with Chromium ready: kt.load at the place")
end
do
    -- quality change while playing saved addresses
    V.starts = {}
    local s = session({ state = "ready" })
    s.quality = "medium"
    s:natUpdate({ id = ID, q = "medium", nat = { n = 9, id = ID, u = gv(ID, 134), a = "" } })
    s.quality = "small"
    s:natUpdate({ id = ID, q = "small", nat = { n = 10, id = ID, u = gv(ID, 133), a = "" } })
    V.starts = {}
    local s2 = session({ state = "ready" })
    s2:load(ID, 0)
    check(#V.starts == 1 and V.starts[1].url == gv(ID, 133), "hit at 240p")
    s2.nat_pos = 30
    s2:setQuality("medium")
    check(#V.starts == 2 and V.starts[2].url == gv(ID, 134) and V.starts[2].start == 30 and s2.fast, "quality change: the saved 360p from the same place")
    s2:setQuality("large")
    check(not s2.fast and hasEval(s2, 'kt.load("' .. ID .. '", 30)'), "quality not saved: the normal way")
    check(s2:addrCache():get(ID, s2:addrOpts("small"), os.time()), "(the saved addresses of the other qualities stay)")
    -- a stream that breaks (player's reload): the normal way, addresses dropped
    local s3 = session({ state = "ready" })
    s3:load(ID, 0)
    check(s3.fast, "hit")
    s3:reload(ID, 12, false)
    check(not s3.fast and hasEval(s3, 'kt.reload("' .. ID .. '", 12)'), "reload during a fast start: Chromium reloads it")
end

---------------------------------------------------------------------------------------------------
-- captions for a fast start
---------------------------------------------------------------------------------------------------
do
    local f3 = tmpd .. "/caps.json"
    local s = session({ file = f3 })
    s:natUpdate({ id = ID, q = "small", nat = { n = 1, id = ID, u = gv(ID), a = "" } })
    local s2 = session({ file = f3 })
    s2:cmd("cc", true)
    s2:load(ID, 0)
    check(s2.fast and s2.starts_n == 0 and not s2.cues, "hit without saved captions")
    V.state = "opening"; s2.fast_t = nil; s2:poll()
    check(s2.starts_n == 0, "no Chromium while the video is still opening")
    V.state = "playing"; s2.fast_t = nil; s2:poll()
    check(s2.starts_n == 1, "captions on: Chromium started late, once the video plays")
    s2.state = "ready"
    s2.fast.caps_asked = nil -- (the poll does this when Chromium gets ready)
    s2:fastCaps()
    check(hasEval(s2, 'kt.capD("' .. ID .. '")'), "Chromium ready: it fetches the captions only")
    local s3 = session({ file = f3 })
    s3:cmd("cc", false)
    s3:load(ID, 0)
    V.state = "playing"; s3.fast_t = nil; s3:poll()
    check(s3.starts_n == 0, "captions off: Chromium never started")
end

---------------------------------------------------------------------------------------------------
-- the PC bridge
---------------------------------------------------------------------------------------------------
local calls = {}
local reply = { code = 200, body = nil }
local function http(url, method, headers, body)
    calls[#calls + 1] = { url = url, method = method, headers = headers, body = body }
    if url:find("/api/yt/status", 1, true) then return 200, '{"state":"transcoding","duration":212}' end
    if reply.code == nil then return nil, "timeout" end
    return reply.code, reply.body
end
local BR = { host = "192.168.1.5", port = 8765, token = "tok" }
do
    V.starts, V.state, V.pos = {}, "opening", 0
    calls = {}
    reply.code, reply.body = 200, '{"sid":"AbCdEfGhIjKlMnOpQrSt","video":"/api/yt/s/AbCdEfGhIjKlMnOpQrSt/v.mp4","audio":null,"state":"transcoding","start":0}'
    local s = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http, file = false })
    s:load(ID, 0)
    check(#V.starts == 1 and V.starts[1].url == "http://192.168.1.5:8765/api/yt/s/AbCdEfGhIjKlMnOpQrSt/v.mp4", "bridge: ktvdec plays the PC's stream")
    check(s.starts_n == 0 and s.fast and s.fast.via == "bridge", "bridge: no Chromium")
    local b = calls[1] and json.decode(calls[1].body) or {}
    check(calls[1] and calls[1].url == "http://192.168.1.5:8765/api/yt/start" and calls[1].headers.Authorization == "Bearer tok"
        and b.id == ID and b.w == 1072 and b.h == 608 and b.wait == 0 and b.sound == 0, "bridge: start request (id, size, token, no wait)")
    V.state, V.pos = "playing", 4
    s.fast_t = nil; s:poll()
    local st = s.ticks[#s.ticks]
    check(st and st.t == 4 and st.d == 212, "bridge: position, and the length from the bridge's status")
    -- a seek in a stream the PC is still writing: a new transcode from there, after the taps stop
    local t = 1000
    K.clock = function() return t end
    s:cmd("seek", 30); t = t + 0.3; s:cmd("seek", 30)
    s:poll()
    check(#V.starts == 1 and s.nat_seek and s.nat_seek.to == 64, "bridge seek: waits for the taps to stop")
    reply.body = '{"sid":"ZyXwVuTsRqPoNmLkJiHg","video":"/api/yt/s/ZyXwVuTsRqPoNmLkJiHg/v.mp4","audio":null,"state":"transcoding","start":64}'
    t = t + 1; s:poll()
    local b2 = calls[#calls] and calls[#calls].body and json.decode(calls[#calls].body) or {}
    check(#V.starts == 2 and b2.t == 64 and V.starts[2].start == 0, "bridge seek: one new transcode from 64 s, ktvdec from its start")
    V.pos = 2; s.fast_t = nil; s:poll()
    st = s.ticks[#s.ticks]
    check(st and st.t == 66, "transcode from the middle: position = its start + ktvdec's")
    K.clock = K.now
    -- a finished transcode is seekable: plain seek
    reply.body = '{"sid":"AbCdEfGhIjKlMnOpQrSt","video":"/api/yt/s/AbCdEfGhIjKlMnOpQrSt/v.mp4","audio":"/api/yt/s/AbCdEfGhIjKlMnOpQrSt/a.m4a","state":"done","start":0,"duration":212}'
    V.starts = {}
    local s2 = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http, file = false })
    s2:load(ID, 50)
    check(#V.starts == 1 and V.starts[1].start == 50 and V.starts[1].audio == nil, "done: ktvdec seeks itself (no sound wanted: none)")
    s2:cmd("seekto", 100)
    check(s2.nat.seeks[1] == 100 and #V.starts == 1, "done: plain seek")
    -- sound
    V.starts = {}
    package.loaded["ktyt_audio"] = { FIFO = "/tmp/fifo" }
    local s3 = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http, file = false, audio = true })
    s3:load(ID, 0)
    check(V.starts[1] and V.starts[1].audio == "http://192.168.1.5:8765/api/yt/s/AbCdEfGhIjKlMnOpQrSt/a.m4a"
        and json.decode(calls[#calls].body).sound == 1, "bridge with sound: the PC's sound stream")
end
do
    -- the PC refuses (no yt-dlp) / answers garbage / doesn't answer: Chromium (or the saved addresses)
    V.starts = {}
    reply.code, reply.body = 400, '{"error":"yt-dlp is not installed on this PC"}'
    local s = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http, file = false })
    s:load(ID, 0)
    check(#V.starts == 0 and s.starts_n == 1 and not s.fast, "bridge refuses: Chromium")
    reply.code, reply.body = 200, '{"sid":"x","video":"http://evil/v.mp4","state":"transcoding"}'
    s = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http, file = false })
    s:load(ID, 0)
    check(#V.starts == 0, "bridge's odd answer is not played")
    reply.code = nil
    calls = {}
    local f4 = tmpd .. "/br.json"
    local sc = session({ file = f4 })
    sc:natUpdate({ id = ID, q = "small", nat = { n = 1, id = ID, u = gv(ID), a = "" } })
    V.starts = {}
    s = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http, file = f4 })
    s:load(ID, 0)
    check(#calls == 1 and #V.starts == 1 and V.starts[1].url == gv(ID) and s.fast.via == "cache", "PC off: the saved addresses instead")
    s = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http, file = false })
    s:load("otherVideo1", 0)
    check(#calls == 1 and s.starts_n == 1, "PC off: not asked again for a minute")
    P.bridge_down_until = 0
    -- ktvdec fails on the bridge's stream (yt-dlp failed on the PC): Chromium, the bridge not asked again for it
    reply.code, reply.body = 200, '{"sid":"AbCdEfGhIjKlMnOpQrSt","video":"/api/yt/s/AbCdEfGhIjKlMnOpQrSt/v.mp4","state":"transcoding","start":0}'
    V.starts, V.state = {}, "playing"
    s = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http, file = false })
    s:load(ID, 9)
    V.state, V.err = "error", "HTTP 502"
    s.fast_t = nil; s:poll()
    check(not s.fast and s.starts_n == 1 and s.nobridge[ID], "bridge stream fails: Chromium, bridge off for this video")
    V.state, V.err = "playing", nil
    s.state = "ready"
    calls = {}
    s:natUpdate({ id = ID, q = "small", nat = { n = 3, id = ID, u = gv(ID), a = "" } })
    check(#calls == 0 and V.starts[#V.starts].url == gv(ID), "then YouTube's own addresses, without asking the bridge")
    -- the page's addresses with PC transcode on: the bridge is used (the old hook's place), offset applied
    reply.body = '{"sid":"AbCdEfGhIjKlMnOpQrSt","video":"/api/yt/s/AbCdEfGhIjKlMnOpQrSt/v.mp4","state":"transcoding","start":15}'
    s = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http, file = false, state = "ready" })
    s.nofast[ID] = true
    s:natUpdate({ id = ID, q = "small", nat = { n = 4, id = ID, u = gv(ID), a = "", at = 15 } })
    check(V.starts[#V.starts].url:find("/api/yt/s/", 1, true) and V.starts[#V.starts].start == 0 and s.nat_off == 15,
        "page's addresses + PC transcode: the bridge, from its transcode's start")
    -- no bridge configured: never asked
    calls = {}
    s = session({ settings = { yt_pc_transcode = true }, bridge = false, http = http, file = false })
    s:load("otherVideo2", 0)
    check(#calls == 0 and s.starts_n == 1, "no bridge set up: Chromium")
end

---------------------------------------------------------------------------------------------------
-- the PC bridge's session: captions, `replaces` on a restart, stop when the video is closed
-- (ktyt_cache's real startBridge-side helpers: stopBridge, bridgeCaptions)
---------------------------------------------------------------------------------------------------
do
    local RC = dofile(plugin .. "/ktyt_cache.lua")
    local stub = package.loaded["ktyt_cache"]
    stub.stopBridge, stub.bridgeCaptions = RC.stopBridge, RC.bridgeCaptions
    local SID1, SID2, SID3 = "AAAAAAAAAAAAAAAAAAAA", "BBBBBBBBBBBBBBBBBBBB", "CCCCCCCCCCCCCCCCCCCC"
    local bcalls, nextsid, vtt = {}, SID1, nil
    local stopped = {}
    local function bhttp(url, method, headers, body)
        bcalls[#bcalls + 1] = { url = url, method = method, body = body }
        if url:find("/api/yt/start", 1, true) then
            local sid = nextsid
            return 200, json.encode({ sid = sid, video = "/api/yt/s/" .. sid .. "/v.mp4", state = "transcoding",
                start = json.decode(body).t or 0 })
        elseif url:find("/api/yt/stop", 1, true) then
            stopped[#stopped + 1] = json.decode(body).sid
            return 200, '{"ok":true,"stopped":true}'
        elseif url:find("/cc.vtt", 1, true) then
            if vtt == "down" then return nil, "timeout" end
            if not vtt then return 404, '{"error":"no captions"}' end
            return 200, vtt
        elseif url:find("/api/yt/status", 1, true) then return 200, '{"state":"transcoding","duration":300}' end
        return 404, "{}"
    end
    local function starts() local t = {}; for _, c in ipairs(bcalls) do if c.url:find("/api/yt/start", 1, true) then t[#t + 1] = json.decode(c.body) end end; return t end
    local function ccGets() local n = 0; for _, c in ipairs(bcalls) do if c.url:find("/cc.vtt", 1, true) then n = n + 1 end end; return n end
    P.bridge_down_until, stub.bridge_down_until = 0, 0
    V.starts, V.state, V.pos, V.err = {}, "playing", 0, nil
    local f6 = tmpd .. "/bcc.json"
    local nfile = 0
    local function bs(o)
        o = o or {}
        nfile = nfile + 1 -- (a fresh address file each: no captions saved by the tests above)
        local s = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = bhttp, file = o.file or (tmpd .. "/bs" .. nfile .. ".json") })
        s.cc = o.cc
        return s
    end
    -- captions on: the start asks for the track; once playing, the PC's track is used without Chromium
    vtt = "WEBVTT\n\n00:00:01.000 --> 00:00:03.500\n<c>Hello</c> &amp; welcome\n\n00:00:04.000 --> 00:00:04.010\nrepeat\n\n00:00:05.000 --> 00:00:07.000\nsecond line\n"
    local s = bs({ cc = true, file = f6 })
    s:load(ID, 0)
    local st1 = starts()
    check(#st1 == 1 and st1[1].cc == "en" and st1[1].replaces == nil, "bridge + captions on: the start asks for the English track, no replaces")
    check(s.fast and s.fast.via == "bridge" and s.nat_src.sid == SID1, "bridge session kept")
    V.state = "playing"; s.fast_t = nil; s:poll()
    check(s.cues and #s.cues == 2 and s.cues[1][1] == 1 and s.cues[1][2] == 3.5 and s.cues[1][3] == "Hello & welcome"
        and s.cues[2][3] == "second line", "captions from the PC bridge, cue shape {start, end, text}")
    check(s.starts_n == 0 and not hasEval(s, "kt.capD"), "captions from the bridge: Chromium not started")
    check(s:cueAt(2) == "Hello & welcome", "the bridge's cues are shown at their time")
    local f = io.open(f6, "r"); local txt = f and f:read("*a") or ""; if f then f:close() end
    check(txt:find("second line", 1, true) ~= nil, "the bridge's captions are saved like the page's")
    -- a seek in the stream the PC is still writing: the new start replaces the old session, not stopped
    local t = 2000
    K.clock = function() return t end
    nextsid = SID2
    s:cmd("seek", 40)
    t = t + 1; s:poll()
    local st2 = starts()
    check(#st2 == 2 and st2[2].replaces == SID1 and st2[2].cc == "en" and st2[2].t == 40, "seek: the restart sends replaces = the old sid")
    check(#stopped == 0 and s.nat_src.sid == SID2, "seek: nothing stopped (the PC drops the replaced session itself)")
    -- a restart at a new size (natRestart -> natStop + natStart): replaces, no stop
    nextsid = SID3
    s:natRestart()
    local st3 = starts()
    check(#st3 == 3 and st3[3].replaces == SID2 and #stopped == 0, "restart: replaces the old sid, natStop alone stops nothing on the PC")
    s:natStop()
    check(#stopped == 0, "natStop does not stop the bridge session")
    K.clock = K.now
    -- another video: the old session is stopped
    nextsid = SID1
    local other = "otherVideo3"
    s:load(other, 0)
    check(stopped[1] == SID3, "another video: the PC stops the old session")
    local st4 = starts()
    check(st4[#st4].id == other and st4[#st4].replaces == nil, "another video: its start replaces nothing")
    -- the player closes the video: stopped, once
    s:natClose()
    check(stopped[2] == SID1 and not s.nat and not s.fast, "close: ktvdec and the PC's session stop")
    s:natClose(); s:stop()
    check(#stopped == 2, "stopped only once")
    -- captions off: no cc asked, no track fetched
    stopped, bcalls = {}, {}
    s = bs({ cc = false })
    s:load(ID, 0)
    V.state = "playing"; s.fast_t = nil; s:poll()
    check(starts()[1].cc == nil and ccGets() == 0 and s.starts_n == 0, "captions off: no track asked or fetched")
    -- the PC has no captions (404): Chromium fetches them as before (asked once)
    bcalls, vtt = {}, nil
    s = bs({ cc = true })
    s:load(ID, 0)
    V.state = "playing"; s.fast_t = nil; s:poll()
    check(ccGets() == 1 and s.starts_n == 1 and not s.cues, "PC has no captions: Chromium started for them")
    s.fast_t = nil; s:poll()
    check(ccGets() == 1, "the PC is not asked again")
    -- the PC doesn't answer the caption request: asked again on later ticks (3 tries), then Chromium
    bcalls, vtt = {}, "down"
    s = bs({ cc = true })
    s:load(ID, 0)
    local tt = os.time()
    for i = 1, 5 do
        local now = tt + i
        local ot = os.time
        os.time = function() return now end
        s.fast_t = nil; s:poll()
        os.time = ot
    end
    check(ccGets() == 3 and s.starts_n == 1, "PC silent on captions: 3 tries, then Chromium")
    -- a fast start that fails over to Chromium (ktvdec error): the PC's session stops
    stopped, bcalls, vtt = {}, {}, nil
    nextsid = SID2
    s = bs({ cc = false })
    s:load(ID, 0)
    V.state, V.err = "error", "HTTP 502"
    s.fast_t = nil; s:poll()
    check(not s.fast and stopped[1] == SID2, "fast start fails: the PC's session stops")
    V.state, V.err = "playing", nil
    -- the Chromium shutdown (app closing) stops it too
    stopped = {}
    nextsid = SID3
    s = bs({ cc = false })
    s:load(ID, 0)
    s:stop()
    check(stopped[1] == SID3, "player stop: the PC's session stops")
    -- an odd sid from the PC is never sent back
    stopped = {}
    nextsid = "short"
    s = bs({ cc = false })
    s:load(ID, 0)
    s:natClose()
    check(#stopped == 0, "a sid that is not one of the PC's is not sent back")
    nextsid = SID1
end

---------------------------------------------------------------------------------------------------
-- the bridge's captions and status without blocking the frame loop: the real P.httpAsync (non-blocking
-- socket) against a slow PC (slow_cc.py on 127.0.0.1); each poll of the player must stay short
---------------------------------------------------------------------------------------------------
do
    -- the HTTP reader
    check(select(2, P.httpParse("HTTP/1.0 200 OK\r\nContent-Length: 5\r\n\r\nhello+junk")) == "hello", "httpParse: Content-Length")
    check(select(2, P.httpParse("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2;x\r\nde\r\n0\r\n\r\n")) == "abcde", "httpParse: chunked")
    check(P.httpParse("HTTP/1.0 200 OK\r\nContent-Length: 9\r\n\r\nshort") == nil, "httpParse: a cut answer is no answer")
    check(P.httpParse("garbage") == nil and P.httpParse("HTTP/1.0 404 Not Found\r\n\r\n") == 404, "httpParse: junk / empty body")
    check(select(3, P.httpAsync("https://x/y"):poll()) == "bad address" and select(3, P.httpAsync("ftp://x"):poll()) == "bad address",
        "httpAsync: plain http only")

    local RC = dofile(plugin .. "/ktyt_cache.lua")
    local stub = package.loaded["ktyt_cache"]
    stub.stopBridge, stub.bridgeCaptions = RC.stopBridge, RC.bridgeCaptions
    local d = tmpd .. "/slowcc"
    os.execute("mkdir -p " .. d)
    local srv = io.popen(string.format("python3 -I %q %q > %q/port 2>%q/err", here .. "/slow_cc.py", d .. "/log", d, d), "w")
    local port
    for _ = 1, 100 do
        local f = io.open(d .. "/port", "r")
        local l = f and f:read("*l"); if f then f:close() end
        port = l and tonumber(l:match("^PORT (%d+)"))
        if port then break end
        K.sleep(0.05)
    end
    check(port, "slow_cc.py serves")
    local function logCount(pat)
        local n, f = 0, io.open(d .. "/log", "r")
        if f then for l in f:lines() do if l:find(pat, 1, true) then n = n + 1 end end; f:close() end
        return n
    end
    local nsess = 0
    local function slowSession(sid, o)
        o = o or {}
        nsess = nsess + 1
        local function starthttp(url, method, headers, body)
            if url:find("/api/yt/start", 1, true) then
                return 200, json.encode({ sid = sid, video = "/api/yt/s/" .. sid .. "/v.mp4", state = "transcoding", start = 0 })
            end
            return 200, '{"ok":true}'
        end
        P.bridge_down_until, stub.bridge_down_until = 0, 0
        local s = session({ settings = { yt_pc_transcode = true }, bridge = { host = "127.0.0.1", port = o.port or port, token = "tok" },
            http = starthttp, file = d .. "/addr" .. nsess .. ".json" })
        s.opts.http_async = o.http_async or P.httpAsync
        s.cc = true
        V.starts, V.state, V.pos, V.err = {}, "playing", 0, nil
        s:load(ID, 0)
        return s
    end
    -- the app's poll loop (every 20 ms) until done() or `secs`: -> longest poll in s, time taken
    local function loop(s, secs, done)
        local t0, maxd = K.now(), 0
        while K.now() - t0 < secs and not done() do
            local a = K.now()
            s:poll()
            maxd = math.max(maxd, K.now() - a)
            K.sleep(0.02)
        end
        return maxd, K.now() - t0
    end
    if port then
        local SLOW, HANG, NONE = "SLOWSLOWSLOWSLOWSLOW", "HANGHANGHANGHANGHANG", "NONENONENONENONENONE"
        -- a PC that takes 1.5 s for the track (and 1 s for the status): the picture never waits for it
        local s = slowSession(SLOW)
        check(s.fast and s.fast.via == "bridge" and s.nat_src.sid == SLOW, "slow PC: bridge session")
        local maxd, took = loop(s, 6, function() return s.cues and s.nat_src and s.nat_src.dur end)
        if os.getenv("KT_SHOW") then print(string.format("slow: longest poll %.2f ms, captions after %.2f s", maxd * 1000, took)) end
        check(maxd < 0.05, string.format("slow PC: no poll blocks (longest %.1f ms, limit 50)", maxd * 1000))
        check(s.cues and #s.cues == 2 and s.cues[1][3] == "slow hello" and s.cues[2][3] == "slow second",
            "slow PC: the captions still arrive")
        check(took >= 1.4 and took < 4, string.format("slow PC: after the PC's 1.5 s (%.1f s)", took))
        check(s.nat_src and s.nat_src.dur == 321, "slow PC: the video's length from the status, without waiting")
        check(s.starts_n == 0 and logCount("/" .. SLOW .. "/cc.vtt") == 1, "slow PC: asked once, Chromium not started")
        local f = io.open(d .. "/addr" .. nsess .. ".json", "r")
        local txt = f and f:read("*a") or ""; if f then f:close() end
        check(txt:find("slow second", 1, true) ~= nil, "slow PC: the captions are saved like the page's")
        s:natClose()
        check(next(P.http_open) == nil, "no socket left open")
        -- the same PC with the old way (the fetch waited for the answer): the poll stops for the PC's 1.5 s
        local s0 = slowSession(SLOW, { http_async = function(...)
            local r = P.httpAsync(...)
            local done, code, b = r:poll()
            while not done do K.sleep(0.005); done, code, b = r:poll() end
            return { poll = function() return true, code, b end, close = function() end }
        end })
        local maxd0 = loop(s0, 6, function() return s0.cues and s0.nat_src and s0.nat_src.dur end)
        if os.getenv("KT_SHOW") then print(string.format("blocking: longest poll %.0f ms", maxd0 * 1000)) end
        check(maxd0 > 1.0, string.format("(a blocking fetch stops the poll: %.0f ms; the test sees it)", maxd0 * 1000))
        s0:natClose()
        -- a PC that never answers in time: 3 tries (P.CC_TIMEOUT each), then Chromium; still no poll blocks
        local oldt = P.CC_TIMEOUT
        P.CC_TIMEOUT = 0.4
        local s2 = slowSession(HANG)
        local maxd2, took2 = loop(s2, 8, function() return s2.starts_n > 0 end)
        if os.getenv("KT_SHOW") then print(string.format("silent: longest poll %.2f ms, Chromium after %.2f s", maxd2 * 1000, took2)) end
        check(maxd2 < 0.05, string.format("silent PC: no poll blocks (longest %.1f ms)", maxd2 * 1000))
        check(s2.starts_n == 1 and not s2.cues and logCount("/" .. HANG .. "/cc.vtt") == 3,
            string.format("silent PC: 3 tries, then Chromium (%.1f s, %d asked)", took2, logCount("/" .. HANG .. "/cc.vtt")))
        s2:natClose()
        check(next(P.http_open) == nil, "silent PC: its sockets are closed")
        P.CC_TIMEOUT = oldt
        -- the PC has no track (404): Chromium at once, asked once
        local s3 = slowSession(NONE)
        local maxd3 = loop(s3, 3, function() return s3.starts_n > 0 end)
        check(s3.starts_n == 1 and logCount("/" .. NONE .. "/cc.vtt") == 1 and maxd3 < 0.05, "PC without captions: Chromium, asked once")
        s3:natClose()
        -- nothing listens (the PC went away): like no answer, 3 tries then Chromium
        local s4 = slowSession(SLOW, { port = 1 })
        local maxd4 = loop(s4, 6, function() return s4.starts_n > 0 end)
        check(s4.starts_n == 1 and s4.fast and s4.fast.bridge_cc_tries == 3 and maxd4 < 0.05, "PC gone: 3 tries, then Chromium")
        s4:natClose()
    end
    if srv then srv:close() end
end

---------------------------------------------------------------------------------------------------
-- Settings: main.lua writes the keys that the hook / ktyt_cache read
---------------------------------------------------------------------------------------------------
do
    local function src(p) local f = io.open(p, "r"); local t = f and f:read("*a") or ""; if f then f:close() end; return t end
    local m, c = src(plugin .. "/main.lua"), src(plugin .. "/ktyt_cache.lua")
    check(m:find('s:set("yt_cache", s:get("yt_cache", "off") == "ahead" and "off" or "ahead")', 1, true), "menu: Download ahead toggles yt_cache off/ahead")
    check(m:find('s:set("yt_cache_mb", PL.CACHE_SIZES[i])', 1, true), "menu: storage writes yt_cache_mb")
    check(m:find('s:set("yt_pc_transcode", not s:get("yt_pc_transcode", false))', 1, true), "menu: PC transcode toggles yt_pc_transcode")
    check(m:find('addr_cache = K.dataDir("youtube")', 1, true), "the address cache lives in the app's data dir")
    check(c:find('get("yt_cache", "off") == "ahead"', 1, true) and c:find('get("yt_cache_mb", 2048)', 1, true), "ktyt_cache reads the same keys and defaults")
    check(m:find("Download ahead (Native)", 1, true) and m:find("PC transcode (Native)", 1, true), "menu rows")
    check(m:find('s:set("flow_merge", s:get("flow_merge", "cost") == "legacy" and "cost" or "legacy")', 1, true)
        and m:find("Flow rectangles: ", 1, true), "menu: Flow rectangles toggles flow_merge cost/legacy")
    check(m:find("S:natClose()", 1, true) and m:find('S.cc = App.store:get("cc", true)', 1, true), "player close stops the bridge session; captions known before the load")
end

os.execute("rm -rf " .. tmpd)
print(checks .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
