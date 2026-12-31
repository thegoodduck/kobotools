-- Tests of ktyt_cache.lua (download-ahead for the Native engine). Run from the repo root:
--   luajit apps/kt_youtube.koplugin/ktyt_cache_test.lua [VIDEO AUDIO]
-- Pure rules always; with python3 + curl also the real worker against a local Range-capable HTTP server
-- (and HTTPS with a self-signed certificate when openssl is there) serving VIDEO / AUDIO (default: the
-- clips in /home/claude/kt-swarm/media). KT_TEST_KTVDEC="qemu-arm-static /path/ktvdec" also plays the
-- worker's stream with ktvdec --bench. No request leaves the machine.
local HERE = (arg and arg[0] or ""):match("^(.*)/[^/]*$") or "."
package.path = HERE .. "/?.lua;" .. package.path
local C = dofile(HERE .. "/ktyt_cache.lua")

local checks, failed = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then failed = failed + 1; print("FAIL: " .. tostring(what)) end
    return ok
end

-- urls, keys, heads
local clen, dur, itag = C.urlInfo("https://rr1.googlevideo.com/videoplayback?expire=1&itag=135&clen=8692933&dur=60.000&mime=video%2Fmp4")
check(clen == 8692933 and dur == 60 and itag == 135, "urlInfo")
check(C.urlInfo("https://x/y") == nil, "urlInfo without clen")
check(C.key("dQw4w9WgXcQ", 135) == "dQw4w9WgXcQ_135", "key")
check(C.key("../../etc", "1;rm") == "etc_1rm", "key keeps only safe characters")
local s, h, p, path = C.parseUrl("https://rr1.googlevideo.com/videoplayback?a=1&b=2")
check(s == "https" and h == "rr1.googlevideo.com" and p == 443 and path == "/videoplayback?a=1&b=2", "parseUrl https")
s, h, p, path = C.parseUrl("http://127.0.0.1:8080")
check(s == "http" and h == "127.0.0.1" and p == 8080 and path == "/", "parseUrl with port, no path")
check(C.parseUrl("ftp://x/y") == nil and C.parseUrl("http://user@evil/x") == nil, "parseUrl refuses others")
local first, hd = C.parseHead("HTTP/1.1 206 Partial Content\r\nContent-Range: bytes 0-99/1000\r\nContent-Length: 100\r\n\r\n")
check(C.status(first) == 206 and hd["content-length"] == "100", "parseHead")
local a, b, t = C.contentRange(hd["content-range"])
check(a == 0 and b == 99 and t == 1000, "contentRange")
check(select(3, C.contentRange("bytes 5-9/*")) == nil, "contentRange with unknown total")
local m, pth, rs, re = C.parseRequest("GET /abc/v HTTP/1.1\r\nRange: bytes=100-\r\nHost: x\r\n\r\n")
check(m == "GET" and pth == "/abc/v" and rs == 100 and re == nil, "parseRequest open range")
m, pth, rs, re = C.parseRequest("GET /abc/a HTTP/1.1\r\nRange: bytes=0-1\r\n\r\n")
check(rs == 0 and re == 1, "parseRequest closed range")
check(C.parseRequest("garbage\r\n\r\n") == nil, "parseRequest garbage")

-- the front download: chunks, window ahead, relay rule, buffered seconds, ready rule
local CH = C.CHUNK
local cs, ce = C.nextChunk(0, 10 * CH, nil, CH)
check(cs == 0 and ce == CH - 1, "first chunk")
cs, ce = C.nextChunk(9 * CH + 5, 10 * CH, nil, CH)
check(cs == 9 * CH + 5 and ce == 10 * CH - 1, "last chunk stops at the end")
check(C.nextChunk(10 * CH, 10 * CH, nil, CH) == nil, "nothing after the end")
cs, ce = C.nextChunk(0, nil, nil, CH)
check(cs == 0 and ce == CH - 1, "unknown total: a chunk")
check(C.nextChunk(5 * CH, 10 * CH, 5 * CH, CH) == nil, "window full: wait")
cs, ce = C.nextChunk(5 * CH, 10 * CH, 5 * CH + 10, CH)
check(cs == 5 * CH and ce == 5 * CH + 9, "chunk cut at the window")
-- 60 MB over 600 s = 100 KB/s; 180 s ahead of byte 1 MB -> 1 MB + 18 MB
check(C.aheadLimit(1e6, 60e6, 600, 180) == 1e6 + 18e6, "window ahead in bytes")
check(C.aheadLimit(0, 60e6, 600, 1) == 2 * CH, "window at least two chunks")
check(C.aheadLimit(0, 60e6, 600, 0) == nil and C.aheadLimit(0, nil, 600, 180) == nil, "no window: whole / unknown")
check(C.relay(5 * CH, 1 * CH, 10 * CH) == true and C.relay(CH + 100, CH, 10 * CH) == false, "relay only far past the end")
check(C.relay(10 * CH, 0, 10 * CH) == false, "past the end: no relay (416)")
check(math.abs(C.bufferedAhead(30e6, 60e6, 600, 100) - 200) < 1e-6, "buffered seconds ahead")
check(C.bufferedAhead(60e6, 60e6, 600, 100) == math.huge, "complete: everything buffered")
check(C.ready({ have = 60e6, total = 60e6, dur = 600 }, 0) == true, "ready: complete")
check(C.ready({ have = 1e6, total = 60e6, dur = 600, rate = 1e6 }, 0, 8) == true, "ready: 10 s ahead, fast link")
check(C.ready({ have = 1e6, total = 60e6, dur = 600, rate = 1e5 }, 0, 8) == false, "not ready: link as slow as playback")
check(C.ready({ have = 0.5e6, total = 60e6, dur = 600, rate = 1e6 }, 0, 8) == false, "not ready: 5 s ahead")
-- eviction
local E = { { name = "old", size = 500, used = 1 }, { name = "mid", size = 500, used = 5 },
            { name = "new", size = 500, used = 9 }, { name = "busy", size = 500, used = 0, busy = true } }
local ev = C.evictList(E, 2000, 0)
check(#ev == 0, "under the cap: nothing evicted")
ev = C.evictList(E, 2000, 600)
check(#ev == 2 and ev[1] == "old" and ev[2] == "mid", "oldest played first, until the new one fits: " .. table.concat(ev, ","))
ev = C.evictList(E, 100, 0)
check(#ev == 3 and ev[3] == "new", "never the busy one")
-- tables on disk
local tmpd = os.tmpname(); os.remove(tmpd); os.execute("mkdir -p " .. tmpd)
C.writeTable(tmpd .. "/t.lua", { a = 1, b = "x\"y\n", c = { true, 2.5 } })
local rt = C.readTable(tmpd .. "/t.lua")
check(rt and rt.a == 1 and rt.b == "x\"y\n" and rt.c[1] == true and rt.c[2] == 2.5, "writeTable / readTable")
local f = io.open(tmpd .. "/evil.lua", "w"); f:write("return os.exit(3)"); f:close()
check(C.readTable(tmpd .. "/evil.lua") == nil, "readTable runs nothing (empty environment)")
-- forNative: settings off -> nil; ahead with a fake worker start
local store = { v = {} }
function store:get(k, d) local v = self.v[k]; if v == nil then return d end return v end
check(C.forNative({ u = "https://x/v", a = "", id = "abcdefghijk" }, { store = store }) == nil, "hook off by default")

-- bridge config: ccremote settings first, bridge.txt second
os.execute("mkdir -p " .. tmpd .. "/cc")
f = io.open(tmpd .. "/cc/bridge.txt", "w"); f:write("host=192.168.1.5\nport=9000\ntoken=abc\n"); f:close()
local bc = C.bridgeConfig(tmpd .. "/cc")
check(bc and bc.host == "192.168.1.5" and bc.port == 9000 and bc.token == "abc", "bridge.txt read")
C.writeTable(tmpd .. "/cc/settings.lua", { bridge = { host = "10.0.0.2", port = 8765, token = "t" } })
bc = C.bridgeConfig(tmpd .. "/cc")
check(bc and bc.host == "10.0.0.2", "ccremote's saved settings win")

---------------------------------------------------------------------------------------------------
-- the hook in ktyt_player.lua's S:natStart, with KOReader stubbed: what reaches ktvdec
---------------------------------------------------------------------------------------------------
do
    local started, evals = {}, {}
    local stub = {
        ["ui/uimanager"] = {}, ["ffi/util"] = {}, ["ffi/posix_h"] = true, ["libs/libkoreader-lfs"] = {}, rapidjson = {},
        logger = { info = function() end, warn = function() end, dbg = function() end, err = function() end },
        device = { screen = {} },
        ktvideo = { available = function() return true end, caFile = function() return "/ca.crt" end,
                    start = function(o) started[#started + 1] = o; return { stop = function() end } end },
    }
    local saved = {}
    for k, v in pairs(stub) do saved[k] = package.loaded[k]; package.loaded[k] = v end
    local realCache = package.loaded["ktyt_cache"]
    local okP, P = pcall(dofile, HERE .. "/ktyt_player.lua")
    if check(okP and type(P) == "table", "ktyt_player.lua loads with stubs: " .. tostring(not okP and P or "")) then
        local s = P.new({ audio = false, store = nil })
        s.geo = { vw = 1072, vh = 604, rot = 0 }
        s.eval = function(_, e) evals[#evals + 1] = e end
        local N = { u = "https://yt/v", a = "https://yt/a", id = "abcdefghijk", itag = 135 }
        local seen
        package.loaded["ktyt_cache"] = { forNative = function(n, o) seen = o; return nil end }
        s:natStart(N, 12)
        check(started[1] and started[1].url == "https://yt/v" and started[1].start == 12, "hook off: YouTube's address as before")
        check(seen and seen.w == 1072 and seen.h == 604 and seen.at == 12 and seen.ca == "/ca.crt", "hook gets size, position, CA")
        package.loaded["ktyt_cache"] = { forNative = function(n) return { u = "http://127.0.0.1:1/t/v", a = "http://127.0.0.1:1/t/a", via = "ahead" } end }
        s:natStart(N, 0)
        check(started[2] and started[2].url == "http://127.0.0.1:1/t/v", "hook on: the local address reaches ktvdec")
        check(s.nat_N == N, "the page's stream description is kept for restarts")
        package.loaded["ktyt_cache"] = { forNative = function() error("boom") end }
        s:natStart(N, 0)
        check(started[3] and started[3].url == "https://yt/v" and #evals == 0, "hook error: plays YouTube's address, no fallback to Chromium")
    end
    for k in pairs(stub) do package.loaded[k] = saved[k] end
    package.loaded["ktyt_cache"] = realCache
end

---------------------------------------------------------------------------------------------------
-- the real worker against a local server
---------------------------------------------------------------------------------------------------
local function sh(cmd)
    local pf = io.popen("(" .. cmd .. ") 2>&1")
    local out = pf:read("*a")
    pf:close()
    return out
end
local function has(bin) return sh("command -v " .. bin) ~= "" end
local function readAll(p) local fh = io.open(p, "rb"); if not fh then return nil end local d = fh:read("*a"); fh:close(); return d end
local function sleep(s) os.execute("sleep " .. s) end
local MEDIA = "/home/claude/kt-swarm/media"
local VIDEO = arg[1] or (MEDIA .. "/h264_480p.mp4")
local AUDIO = arg[2]

if not (has("python3") and has("curl")) or not readAll(VIDEO) then
    print("(no python3 / curl / clip: worker tests skipped)")
else
    local srvpy = tmpd .. "/rangesrv.py"
    f = io.open(srvpy, "w")
    f:write([[
import http.server, os, re, sys, time, ssl
root, rate, log = sys.argv[1], float(sys.argv[2]), sys.argv[3]
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        with open(log, "a") as f: f.write("%s %s\n" % (self.path, self.headers.get("Range", "-")))
        if self.path.startswith("/r/"):
            self.send_response(302); self.send_header("Location", "/" + self.path[3:]); self.send_header("Content-Length", "0"); self.end_headers(); return
        p = os.path.join(root, os.path.basename(self.path.split("?")[0]))
        if not os.path.isfile(p): self.send_response(404); self.send_header("Content-Length", "0"); self.end_headers(); return
        size = os.path.getsize(p); s, e = 0, size - 1
        m = re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range", ""))
        if m:
            s = int(m.group(1)); e = min(int(m.group(2)), size - 1) if m.group(2) else size - 1
            self.send_response(206); self.send_header("Content-Range", "bytes %d-%d/%d" % (s, e, size))
        else: self.send_response(200)
        self.send_header("Content-Length", str(e - s + 1)); self.end_headers()
        with open(p, "rb") as f:
            f.seek(s); left = e - s + 1
            try:
                while left > 0:
                    d = f.read(min(left, 65536)); self.wfile.write(d); left -= len(d)
                    if rate > 0: time.sleep(len(d) / rate)
            except OSError: pass
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), H)
if len(sys.argv) > 5:
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); ctx.load_cert_chain(sys.argv[4], sys.argv[5])
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
open(log + ".port", "w").write(str(srv.server_address[1]))
srv.serve_forever()
]])
    f:close()
    local media = tmpd .. "/media"
    os.execute("mkdir -p " .. media)
    os.execute(string.format("cp %q %s/v.mp4", VIDEO, media))
    if AUDIO then os.execute(string.format("cp %q %s/a.m4a", AUDIO, media)) end
    local vdata = readAll(media .. "/v.mp4")
    local adata = AUDIO and readAll(media .. "/a.m4a")
    local servers = {}
    local function server(rate, cert, key)
        local log = tmpd .. "/req" .. (#servers + 1) .. ".log"
        os.execute(string.format("python3 -I %q %q %d %q %s %s >%q.out 2>&1 & echo $! > %q.pid", srvpy, media, rate, log,
            cert or "", key or "", log, log))
        for _ = 1, 50 do if readAll(log .. ".port") then break end sleep(0.1) end
        local port = tonumber(readAll(log .. ".port") or "")
        servers[#servers + 1] = log
        return port, log
    end
    local function stopServers()
        for _, log in ipairs(servers) do local pid = readAll(log .. ".pid"); if pid then os.execute("kill " .. pid:gsub("%s", "") .. " 2>/dev/null") end end
    end
    local cache = tmpd .. "/cache"
    os.execute("mkdir -p " .. cache)
    local LUAJIT = "luajit"
    local function startWorker(job)
        local jf = cache .. "/" .. job.key .. ".job"
        os.remove(cache .. "/" .. job.key .. ".st")
        C.writeTable(jf, job)
        os.execute(string.format("%s %q worker %q >>%q 2>&1 &", LUAJIT, HERE .. "/ktyt_cache.lua", jf, cache .. "/worker.log"))
        local st
        for _ = 1, 50 do sleep(0.05); st = C.workerStatus(cache, job.key); if st then break end end
        return st
    end
    local function waitGone(key, secs)
        for _ = 1, secs * 10 do if not C.workerStatus(cache, key) then return true end sleep(0.1) end
        return false
    end
    local function curl(url, range)
        return sh(string.format("curl -s --max-time 30 %s %q", range and ("-r " .. range) or "", url))
    end

    -- 1. fast server: whole download, served to curl as it comes, file complete afterwards
    local port, log = server(0)
    check(port, "test server up")
    local job = { dir = cache, key = "vid1_135", linger = 2, tok = "tok1", ua = "KT-test", ahead = 0, dur = 60, whole = false,
                  streams = { v = { url = string.format("http://127.0.0.1:%d/v.mp4", port) } } }
    if AUDIO then job.streams.a = { url = string.format("http://127.0.0.1:%d/a.m4a", port) } end
    local t0 = C.now()
    local st = startWorker(job)
    check(st and st.port and st.tok == "tok1", "worker started and listening (" .. tostring(st and st.port) .. ")")
    if st then
        local base = string.format("http://127.0.0.1:%d/tok1/", st.port)
        local got = curl(base .. "v")
        local t_all = C.now() - t0
        check(#got == #vdata and got == vdata, string.format("whole video through the worker (%d of %d bytes)", #got, #vdata))
        print(string.format("worker: start + whole %d-byte stream in %.2f s", #got, t_all))
        local part = curl(base .. "v", "1000-1999")
        check(part == vdata:sub(1001, 2000), "Range through the worker")
        check(curl(base .. "x") == "not found" and curl(string.format("http://127.0.0.1:%d/bad/v", st.port)) == "not found",
            "wrong token / stream -> 404")
        if AUDIO then check(curl(base .. "a") == adata, "sound through the worker") end
        local reqs = readAll(log) or ""
        local nreq = select(2, reqs:gsub("\n", ""))
        check(nreq >= math.ceil(#vdata / C.CHUNK) and reqs:find("bytes=0%-" .. (C.CHUNK - 1)), "downloaded in Range chunks (" .. nreq .. " requests)")
        check(waitGone("vid1_135", 12), "worker quits after the last player left (no window: whole download)")
        local fin = readAll(cache .. "/vid1_135.mp4")
        check(fin == vdata and not readAll(cache .. "/vid1_135.mp4.part"), "complete file renamed from .part, byte for byte")
        if AUDIO then check(readAll(cache .. "/vid1_135_a.m4a") == adata, "complete sound file") end
        -- startAhead now plays the files themselves
        local r = C.startAhead({ id = "vid1", itag = 135, u = "http://unused/", a = AUDIO and "http://unused/a" or "" }, { dir = cache })
        check(r and r.local_file and r.u == cache .. "/vid1_135.mp4", "complete: startAhead gives the file")
    end

    -- the hook: settings switched on, a stream that isn't cached yet -> the worker's addresses
    local N = { id = "vidH", itag = 135, u = string.format("http://127.0.0.1:%d/v.mp4?clen=%d&dur=60", port, #vdata),
                a = AUDIO and string.format("http://127.0.0.1:%d/a.m4a", port) or "", at = 0 }
    local hs = { v = { yt_cache = "ahead", yt_pc_transcode = true } }
    function hs:get(k, d) local v = self.v[k]; if v == nil then return d end return v end
    local M = C.forNative(N, { store = hs, ua = "KT-test", dir = cache, luajit = LUAJIT, linger = 2, bridge = false })
    check(M and M.via == "ahead" and M.u:match("^http://127%.0%.0%.1:%d+/%x+/v$"), "hook: local server address (" .. tostring(M and M.u) .. ")")
    check(N.u:find("v.mp4"), "hook: the page's description is left alone")
    check(not AUDIO or (M and M.a:match("/a$")), "hook: sound through the local server too")
    local M2 = C.forNative(N, { store = hs, ua = "KT-test", dir = cache, luajit = LUAJIT, linger = 2 })
    check(M2 and M and (M2.u == M.u or M2.via == "file"), "hook again (restart): same worker (or the file, if already complete)")
    check(M and curl(M.u) == vdata, "hook's address serves the video")
    check(waitGone("vidH_135", 12), "hook's worker quits")
    local M3 = C.forNative(N, { store = hs, ua = "KT-test", dir = cache, luajit = LUAJIT, linger = 2 })
    check(M3 and M3.via == "file" and M3.u == cache .. "/vidH_135.mp4", "hook after the download: the file itself (" .. tostring(M3 and M3.via) .. " " .. sh("ls " .. cache):gsub("\n", " ") .. ")")

    -- 2. slow server (500 KB/s): the player starts before the download ends; window ahead; resume; relay
    local port2, log2 = server(500 * 1024)
    -- chunks and the relay distance scaled to the clip (defaults: 4 MB and 3 MB)
    local CK = math.min(C.CHUNK, math.floor(#vdata / 16))
    local job2 = { dir = cache, key = "vid2_135", linger = 2, tok = "tok2", ua = "KT-test", ahead = 5, dur = 60, whole = false,
                   chunk = CK, jump = math.floor(CK * 3 / 4),
                   streams = { v = { url = string.format("http://127.0.0.1:%d/r/v.mp4", port2), total = #vdata } } }
    t0 = C.now()
    st = startWorker(job2)
    check(st, "worker 2 started")
    if st then
        local base = string.format("http://127.0.0.1:%d/tok2/", st.port)
        local head = curl(base .. "v", "0-65535")
        local t_first = C.now() - t0
        check(head == vdata:sub(1, 65536), "first 64 KB before the download is done")
        print(string.format("worker (500 KB/s link): first 64 KB served %.2f s after start", t_first))
        check(t_first < 1.5, "first bytes come at once, not after the whole file")
        sleep(1.5)
        local s1 = C.readTable(cache .. "/vid2_135.st")
        local have1 = s1 and s1.streams.v.have or 0
        -- the window: 5 s of the 60 s the job claims, at least 2 chunks; then it stops, not at the end
        local win = math.max(math.floor(5 * #vdata / 60), 2 * CK)
        check(have1 <= win + CK and have1 > 0, "download held at the window ahead (" .. have1 .. " bytes, window " .. win .. ")")
        -- far seek: relayed, not saved
        local off = math.floor(#vdata / 2)
        local tail = curl(base .. "v", off .. "-" .. (off + CK - 1))
        check(tail == vdata:sub(off + 1, off + CK), "far seek relayed from the server: right bytes")
        local reqs = readAll(log2) or ""
        check(reqs:find("bytes=" .. off .. "%-" .. (off + CK - 1)), "relay asked the server for exactly that range")
        check(reqs:find("^/r/v.mp4") and reqs:find("\n/v.mp4"), "redirect followed")
        sleep(1.5)
        local s2 = C.readTable(cache .. "/vid2_135.st")
        local have = s2 and s2.streams.v.have or 0
        check(have > have1 and have <= off + CK + win + CK and have < #vdata,
            "after the far seek the download went on towards it, then held (" .. have .. " bytes)")
        check((s2 and s2.streams.v.rate or 0) > 100 * 1024, "download rate reported (" .. tostring(s2 and math.floor(s2.streams.v.rate)) .. " B/s)")
        check(waitGone("vid2_135", 12), "worker 2 quits after the player left")
        local parthave = #(readAll(cache .. "/vid2_135.mp4.part") or "")
        check(parthave > 0 and parthave < #vdata, "partial file kept (" .. parthave .. " bytes)")
        check(vdata:sub(1, parthave) == readAll(cache .. "/vid2_135.mp4.part"), "partial file = the start of the video, no holes")
        -- resume: whole download from where it stopped
        job2.ahead, job2.whole = 0, true
        local nlines = select(2, (readAll(log2) or ""):gsub("\n", ""))
        st = startWorker(job2)
        check(st, "worker 2 restarted")
        check(waitGone("vid2_135", 60), "resumed download finished")
        check(readAll(cache .. "/vid2_135.mp4") == vdata, "resumed file complete and right")
        local newreqs = {}
        local i = 0
        for line in (readAll(log2) or ""):gmatch("[^\n]+") do i = i + 1; if i > nlines then newreqs[#newreqs + 1] = line end end
        check(newreqs[1] and newreqs[1]:find("bytes=" .. parthave .. "%-"), "resume asks from the partial file's end: " .. tostring(newreqs[1]))
    end

    -- 3. ktvdec plays the worker's stream (optional, slow under qemu)
    local kt = os.getenv("KT_TEST_KTVDEC")
    if kt then
        local port3 = server(2 * 1024 * 1024)
        local job3 = { dir = cache, key = "vid3_135", linger = 2, tok = "tok3", ua = "KT-test", ahead = 180, dur = 60,
                       streams = { v = { url = string.format("http://127.0.0.1:%d/v.mp4", port3) } } }
        st = startWorker(job3)
        if check(st, "worker 3 started") then
            local out = sh(string.format("timeout 600 %s --bench -t 1 -w 1072 -h 604 --fps 15 -f bgrx http://127.0.0.1:%d/tok3/v", kt, st.port))
            print("ktvdec through the worker: " .. out:gsub("\n", " | "))
            check(out:find("frames %d+"), "ktvdec decodes the worker's stream")
            local n = tonumber(out:match("frames (%d+)") or 0)
            local want = tonumber(sh(string.format("ffprobe -v error -count_packets -select_streams v -show_entries stream=nb_read_packets -of csv=p=0 %q", VIDEO)):match("%d+") or -1)
            check(n == want, string.format("every frame (%d of %d)", n, want))
        end
    end

    -- 4. HTTPS with certificate checks (self-signed CA made here)
    if has("openssl") and C.loadSSL() then
        local d = tmpd .. "/tls"
        os.execute("mkdir -p " .. d)
        sh(string.format("cd %q && openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 2 -subj /CN=kt-test-ca && " ..
            "openssl req -newkey rsa:2048 -nodes -keyout srv.key -out srv.csr -subj /CN=localhost && " ..
            "printf 'subjectAltName=DNS:localhost\\n' > ext.cnf && " ..
            "openssl x509 -req -in srv.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out srv.pem -days 2 -extfile ext.cnf", d))
        local port4 = server(0, d .. "/srv.pem", d .. "/srv.key")
        local job4 = { dir = cache, key = "vid4_135", linger = 2, tok = "tok4", ua = "KT-test", ca = d .. "/ca.pem", ahead = 0, dur = 60,
                       streams = { v = { url = string.format("https://localhost:%d/v.mp4", port4) } } }
        st = startWorker(job4)
        if check(st, "worker 4 (https) started") then
            local got = curl(string.format("http://127.0.0.1:%d/tok4/v", st.port))
            check(got == vdata, "HTTPS download verified against the CA and served (" .. #got .. " bytes)")
        end
        -- the same server under another name: the certificate check must refuse it
        local job5 = { dir = cache, key = "vid5_135", linger = 2, tok = "tok5", ua = "KT-test", ca = d .. "/ca.pem", ahead = 0, dur = 60,
                       streams = { v = { url = string.format("https://127.0.0.1:%d/v.mp4", port4) } } }
        st = startWorker(job5)
        if check(st, "worker 5 started") then
            local got = curl(string.format("http://127.0.0.1:%d/tok5/v", st.port))
            check(#got < 100, "certificate for another host refused (got " .. #got .. " bytes)")
            sleep(3)
            local s5 = C.readTable(cache .. "/vid5_135.st")
            check(s5 and s5.streams.v.err and s5.streams.v.err:find("TLS"), "TLS error reported: " .. tostring(s5 and s5.streams.v.err))
        end
        waitGone("vid4_135", 12)
        waitGone("vid5_135", 12)
    else
        print("(no openssl / libssl: HTTPS test skipped)")
    end
    stopServers()
end
---------------------------------------------------------------------------------------------------
-- the PC bridge's session: startBridge / stopBridge / bridgeCaptions / parseVtt
---------------------------------------------------------------------------------------------------
-- a small JSON for the tests (KOReader has rapidjson; plain LuaJIT doesn't)
local J = {}
do
    local function enc(v)
        local t = type(v)
        if t == "string" then return '"' .. v:gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"' end
        if t == "number" then return (v == math.floor(v)) and string.format("%d", v) or string.format("%.6f", v) end
        if t == "boolean" then return tostring(v) end
        if t == "table" then
            local parts = {}
            for k, x in pairs(v) do parts[#parts + 1] = enc(tostring(k)) .. ":" .. enc(x) end
            table.sort(parts)
            return "{" .. table.concat(parts, ",") .. "}"
        end
        return "null"
    end
    J.encode = enc
    function J.decode(str)
        local pos = 1
        local function ws() pos = str:find("[^%s]", pos) or #str + 1 end
        local val
        local function strv()
            local out, i = {}, pos + 1
            while true do
                local c = str:sub(i, i)
                if c == "" then error("eof") end
                if c == '"' then pos = i + 1; return table.concat(out) end
                if c == "\\" then
                    local n = str:sub(i + 1, i + 1)
                    if n == "u" then out[#out + 1] = string.char(tonumber(str:sub(i + 2, i + 5), 16) % 256); i = i + 6
                    else out[#out + 1] = ({ n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" })[n] or n; i = i + 2 end
                else out[#out + 1] = c; i = i + 1 end
            end
        end
        function val()
            ws()
            local c = str:sub(pos, pos)
            if c == "{" then
                local t = {}; pos = pos + 1; ws()
                if str:sub(pos, pos) == "}" then pos = pos + 1; return t end
                while true do
                    ws(); local k = strv(); ws(); pos = pos + 1 -- :
                    t[k] = val(); ws()
                    local d = str:sub(pos, pos); pos = pos + 1
                    if d == "}" then return t end
                end
            elseif c == "[" then
                local t = {}; pos = pos + 1; ws()
                if str:sub(pos, pos) == "]" then pos = pos + 1; return t end
                while true do
                    t[#t + 1] = val(); ws()
                    local d = str:sub(pos, pos); pos = pos + 1
                    if d == "]" then return t end
                end
            elseif c == '"' then return strv()
            elseif str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
            elseif str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
            elseif str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil
            else
                local n = str:match("^-?[%d.eE+-]+", pos)
                if not n then error("bad json at " .. pos) end
                pos = pos + #n
                return tonumber(n)
            end
        end
        return val()
    end
end
check(J.decode(J.encode({ a = "x\"y", b = 2, c = true })).a == 'x"y', "test JSON round trip")

-- parseVtt: YouTube's automatic captions (each line typed in with <c> tags, then repeated in a 10 ms cue)
local AUTO = "WEBVTT\nKind: captions\nLanguage: en\n\n00:00:00.000 --> 00:00:02.330 align:start position:0%\n \n" ..
    "hello<00:00:00.320><c> world</c>\n\n00:00:02.330 --> 00:00:02.340 align:start position:0%\nhello world\n \n\n" ..
    "00:00:02.340 --> 00:00:05.000 align:start position:0%\nhello world\nthis<00:00:02.500><c> is</c><c> &amp; fine</c>\n\n" ..
    "00:00:05.000 --> 00:00:05.010 align:start position:0%\nthis is &amp; fine\n \n"
local cues = C.parseVtt(AUTO)
check(#cues == 2 and cues[1][1] == 0 and cues[1][2] == 2.33 and cues[1][3] == "hello world" and cues[2][1] == 2.34
      and cues[2][3] == "hello world\nthis is & fine", "parseVtt: automatic captions cleaned")
cues = C.parseVtt("WEBVTT\r\n\r\n1\r\n00:00:01.000 --> 00:00:03.000\r\n<i>Bonjour</i> &lt;tout&gt;\r\n\r\n01:02.5 --> 01:04.000\r\nSecond\r\nline\r\n")
check(#cues == 2 and cues[1][3] == "Bonjour <tout>" and cues[2][1] == 62.5 and cues[2][3] == "Second\nline", "parseVtt: CRLF, ids, mm:ss")
check(#C.parseVtt("WEBVTT\n\n00:00:01.000 --> 00:00:01.040\nblink\n\nNOTE x\n\nx --> y\nz\n") == 0, "parseVtt: tiny cues and garbage skipped")
check(#C.parseVtt(nil) == 0 and #C.parseVtt("") == 0, "parseVtt: nothing")
cues = C.parseVtt("WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nsame\n\n00:00:02.000 --> 00:00:03.000\nsame\n")
check(#cues == 1 and cues[1][2] == 3, "parseVtt: the same line twice in a row is one cue")

-- startBridge with a fake HTTP: what is asked, what comes back
do
    local sent = {}
    local answer = { 200, '{"sid":"AbCdEfGhIjKlMnOpQrSt","state":"transcoding","video":"/api/yt/s/AbCdEfGhIjKlMnOpQrSt/v.mp4",' ..
        '"audio":"/api/yt/s/AbCdEfGhIjKlMnOpQrSt/a.m4a","start":30,"duration":212.5,"format":"mp4",' ..
        '"cc":"/api/yt/s/AbCdEfGhIjKlMnOpQrSt/cc.vtt","cc_lang":"en-orig","cc_auto":true}' }
    local function http(url, method, headers, body, timeout)
        sent[#sent + 1] = { url = url, method = method, headers = headers, body = body and J.decode(body), timeout = timeout }
        return answer[1], answer[2]
    end
    local B0 = { host = "192.168.1.5", port = 9000, token = "tok" }
    local src, why = C.startBridge({ id = "dQw4w9WgXcQ", a = "x" }, { bridge = B0, http = http, json = J, w = 1072, h = 604,
        at = 30.06, cc = "en", replaces = "OldSessionId12345678" })
    local q = sent[1]
    check(q and q.url == "http://192.168.1.5:9000/api/yt/start" and q.method == "POST" and q.headers.Authorization == "Bearer tok",
          "startBridge: POST /api/yt/start with the token")
    check(q and q.body.id == "dQw4w9WgXcQ" and q.body.w == 1072 and q.body.h == 604 and q.body.t == 30 and q.body.sound == 1
          and q.body.wait == 0 and q.body.fps == 10 and q.body.cc == "en" and q.body.replaces == "OldSessionId12345678"
          and q.body.format == nil, "startBridge: size, start, sound, cc, replaces asked")
    check(src and src.u == "http://192.168.1.5:9000/api/yt/s/AbCdEfGhIjKlMnOpQrSt/v.mp4" and src.a:match("/a%.m4a$")
          and src.bridge and src.via == "bridge", "startBridge: the old fields (u, a, bridge) " .. tostring(why))
    check(src and src.start == 30 and src.dur == 212.5 and src.growing == true and src.sid == "AbCdEfGhIjKlMnOpQrSt"
          and src.token == "tok" and src.cc == "/api/yt/s/AbCdEfGhIjKlMnOpQrSt/cc.vtt" and src.cc_lang == "en-orig"
          and src.cc_auto == true, "startBridge: start, duration, growing, sid, captions returned")
    sent = {}
    C.startBridge({ id = "dQw4w9WgXcQ", a = "" }, { bridge = B0, http = http, json = J, w = 536, h = 302, format = "ktvr-bw",
        cc = "en; rm", replaces = "../x" })
    q = sent[1]
    check(q and q.body.sound == 0 and q.body.fps == 8 and q.body.format == "ktvr-bw" and q.body.cc == nil and q.body.replaces == nil,
          "startBridge: ktvr-bw at 8 fps; bad cc / replaces not sent")
    check(select(2, C.startBridge({ id = "dQw4w9WgXcQ" }, { bridge = B0, http = http, json = J, format = "ktvr-bw" })) == "bad answer",
          "startBridge: ktvr-bw asked, v.mp4 answered -> refused")
    answer = { 200, '{"sid":"AbCdEfGhIjKlMnOpQrSt","state":"done","video":"http://evil/v.mp4"}' }
    check(C.startBridge({ id = "dQw4w9WgXcQ" }, { bridge = B0, http = http, json = J }) == nil, "startBridge: an address elsewhere -> refused")
    answer = { 400, '{"error":"two videos are already being prepared; wait a moment"}' }
    local r, w = C.startBridge({ id = "dQw4w9WgXcQ" }, { bridge = B0, http = http, json = J })
    check(r == nil and w:match("two videos"), "startBridge: the bridge's error is passed on")
    answer = { nil, "timeout" }
    r, w = C.startBridge({ id = "dQw4w9WgXcQ" }, { bridge = B0, http = http, json = J })
    local n = #sent
    local r2, w2 = C.startBridge({ id = "dQw4w9WgXcQ" }, { bridge = B0, http = http, json = J })
    check(r == nil and r2 == nil and #sent == n and w2:match("moment ago"), "startBridge: PC off -> not asked again for a while")
    C.bridge_down_until = 0
    check(select(2, C.startBridge({ id = "x" }, { bridge = false, http = http, json = J })):match("not set up"), "startBridge: bridge = false")
    check(select(2, C.startBridge({ id = "x" }, { bridge = { host = "a b", token = "t" }, http = http, json = J })):match("not set up"),
          "startBridge: odd host refused")
    -- stop and captions
    answer = { 200, '{"ok":true,"stopped":true}' }
    sent = {}
    check(C.stopBridge(src, { http = http, json = J }) == true and sent[1].url == "http://192.168.1.5:9000/api/yt/stop"
          and sent[1].body.sid == "AbCdEfGhIjKlMnOpQrSt" and sent[1].headers.Authorization == "Bearer tok", "stopBridge: POST /api/yt/stop {sid}")
    check(C.stopBridge({ sid = "x" }, { http = http, json = J }) == false, "stopBridge: no session -> nothing sent")
    answer = { 200, AUTO }
    sent = {}
    local cc = C.bridgeCaptions(src, nil, { http = http })
    check(cc and #cc == 2 and sent[1].url == "http://192.168.1.5:9000/api/yt/s/AbCdEfGhIjKlMnOpQrSt/cc.vtt" and sent[1].timeout == 4,
          "bridgeCaptions: the session's track as cues")
    C.bridgeCaptions(src, "pt-BR", { http = http })
    check(sent[2].url:match("cc%.vtt%?lang=pt%-BR$"), "bridgeCaptions: another language")
    check(C.bridgeCaptions(src, "x&y", { http = http }) == nil and #sent == 2, "bridgeCaptions: bad language not sent")
    answer = { 404, '{"error":"no captions"}' }
    check(select(2, C.bridgeCaptions(src, nil, { http = http })) == "HTTP 404", "bridgeCaptions: none -> nil, why")
end

-- end to end: the real cc-bridge.py (fake yt-dlp, local clip, local caption track) through curl
local BRIDGE = HERE .. "/../../tools/cc-bridge.py"
if has("python3") and has("curl") and has("ffmpeg") and readAll(VIDEO) and readAll(BRIDGE) then
    local d = tmpd .. "/e2e"
    os.execute("mkdir -p " .. d)
    local py = d .. "/bridge.py"
    f = io.open(py, "w")
    f:write([[
import http.server, importlib.util, json, os, shlex, sys, threading
bridge, video, d = sys.argv[1:4]
VTT = "WEBVTT\n\n00:00:01.000 --> 00:00:03.500\nfrom the PC\n\n00:00:03.500 --> 00:00:03.510\nfrom the PC\n"
class S(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        self.send_response(200); self.send_header("Content-Length", str(len(VTT))); self.end_headers(); self.wfile.write(VTT.encode())
cs = http.server.ThreadingHTTPServer(("127.0.0.1", 0), S)
threading.Thread(target=cs.serve_forever, daemon=True).start()
cu = "http://127.0.0.1:%d/tt" % cs.server_address[1]
info = {"duration": 10, "requested_formats": [{"url": video, "vcodec": "avc1", "acodec": "none"}],
        "automatic_captions": {"en-orig": [{"ext": "vtt", "url": cu}]}}
json.dump(info, open(os.path.join(d, "info.json"), "w"))
fake = os.path.join(d, "yt-dlp")
open(fake, "w").write("#!/bin/sh\nsleep 0.2\ncat %s\n" % shlex.quote(os.path.join(d, "info.json")))
os.chmod(fake, 0o755)
os.environ["KT_YTDLP"] = fake
spec = importlib.util.spec_from_file_location("ccb", bridge)
B = importlib.util.module_from_spec(spec)
spec.loader.exec_module(B)
B.YT_DIR = os.path.join(d, "cache")
B.Handler.conf = {"token": "e2e-token", "port": 0, "yt_cache_mb": 4000}
srv = B.ThreadingHTTPServer(("127.0.0.1", 0), B.Handler)
srv.verbose = False
threading.Thread(target=srv.serve_forever, daemon=True).start()
print(srv.server_address[1], flush=True)
sys.stdin.read()
with B._yt_lock:
    for j in list(B._yt_jobs.values()):
        B.yt_job_stop(j)
]])
    f:close()
    local hold = io.popen(string.format("python3 -I %q %q %q %q > %q/port 2>%q/err", py, BRIDGE, VIDEO, d, d, d), "w")
    local port
    for _ = 1, 100 do
        port = tonumber((readAll(d .. "/port") or ""):match("%d+"))
        if port then break end
        sleep(0.1)
    end
    -- curl as the HTTP of startBridge
    local function chttp(url, method, headers, body, timeout)
        local args = { "curl -s -m " .. math.max(1, math.ceil(timeout or 2)) .. " -o " .. d .. "/body -w '%{http_code}'" }
        if method == "POST" then args[#args + 1] = "-X POST" end
        for k, v in pairs(headers or {}) do args[#args + 1] = string.format("-H %q", k .. ": " .. v) end
        if body then
            local bf = io.open(d .. "/req", "w"); bf:write(body); bf:close()
            args[#args + 1] = "--data-binary @" .. d .. "/req"
        end
        args[#args + 1] = string.format("%q", url)
        local code = tonumber(sh(table.concat(args, " ")))
        if not code or code == 0 then return nil, "no answer" end
        return code, readAll(d .. "/body")
    end
    if check(port, "e2e: bridge up " .. (readAll(d .. "/err") or "")) then
        local B1 = { host = "127.0.0.1", port = port, token = "e2e-token" }
        C.bridge_down_until = 0
        local src, why = C.startBridge({ id = "dQw4w9WgXcQ", a = "" }, { bridge = B1, http = chttp, json = J, w = 320, h = 180, cc = "en" })
        check(src and src.sid and src.growing and src.start == 0, "e2e: started (" .. tostring(why) .. ")")
        if src then
            local v = sh(string.format("curl -s %q | head -c 8 | tail -c 4", src.u))
            check(v == "ftyp", "e2e: the video address serves an MP4 (" .. v .. ")")
            sleep(0.5)
            local cc, cwhy = C.bridgeCaptions(src, nil, { http = chttp })
            check(cc and #cc == 1 and cc[1][3] == "from the PC" and cc[1][1] == 1 and cc[1][2] == 3.5,
                  "e2e: captions from the PC as cues (" .. tostring(cwhy) .. ")")
            -- a seek: a transcode from 4 s replaces the first session
            local s2 = C.startBridge({ id = "dQw4w9WgXcQ", a = "" }, { bridge = B1, http = chttp, json = J, w = 320, h = 180,
                at = 4, replaces = src.sid })
            check(s2 and s2.sid ~= src.sid and (s2.start == 4 or s2.start == 0), "e2e: seek with replaces -> a new session")
            check(chttp(src.u, "GET", {}, nil, 2) == 404, "e2e: the replaced session is gone")
            check(s2 and C.stopBridge(s2, { http = chttp, json = J }) ~= nil, "e2e: stop answered")
            check(s2 and chttp(s2.u, "GET", {}, nil, 2) == 404, "e2e: the stopped session is gone")
        end
    end
    hold:close()
else
    print("(no python3 / curl / ffmpeg / cc-bridge.py: bridge end-to-end test skipped)")
end

os.execute("rm -rf " .. tmpd)
print(string.format("%d checks, %d failed", checks, failed))
os.exit(failed == 0 and 0 or 1)
