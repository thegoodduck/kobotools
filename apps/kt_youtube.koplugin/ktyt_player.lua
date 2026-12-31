-- kt_youtube playback session: one long-lived headless Chromium (the shared bundle in
-- /mnt/onboard/.adds/chromium, see chromium/README.md) playing direct stream addresses from YouTube's
-- /player API in a plain <video> (see "Direct streams"), with YouTube's IFrame embed player as the fallback.
-- Frames come from Page.startScreencast (JPEG, already scaled/rotated/colour-boosted by Chromium's
-- compositor) and are blitted straight into the framebuffer; ktyt_eink drives the panel.
-- Chromium is started as soon as the app opens (pre-warm: first start can take ~1 min on the Kobo) and
-- kept running between videos (loadVideoById, no page reloads).
local UIManager = require("ui/uimanager")
local ffi = require("ffi")
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local rapidjson = require("rapidjson")
local C = ffi.C
require("ffi/posix_h")

pcall(ffi.cdef, [[ typedef void (*kt_sighandler_t)(int); kt_sighandler_t signal(int, kt_sighandler_t); ]])
pcall(ffi.cdef, [[ int setenv(const char *, const char *, int); ]])
pcall(ffi.cdef, [[ int prctl(int, unsigned long, unsigned long, unsigned long, unsigned long); ]])

local P = {}
local HOST = "http://kt-youtube.localhost/"

---------------------------------------------------------------------------------------------------
-- helpers
---------------------------------------------------------------------------------------------------
function P.memAvailableMB()
    local f = io.open(os.getenv("KT_MEMINFO") or "/proc/meminfo", "r")
    if not f then return nil end
    local avail, free, cached
    for line in f:lines() do
        local k, v = line:match("^(%w+):%s+(%d+)")
        if k == "MemAvailable" then avail = tonumber(v)
        elseif k == "MemFree" then free = tonumber(v)
        elseif k == "Cached" then cached = tonumber(v) end
    end
    f:close()
    local kb = avail or ((free or 0) + (cached or 0))
    return kb and math.floor(kb / 1024) or nil
end

local function realpath_dir(path)
    local attr = lfs.symlinkattributes(path)
    local guard = 0
    while attr and attr.mode == "link" and guard < 8 do
        local target = attr.target
        if target:sub(1, 1) ~= "/" then target = path:match("^(.*)/[^/]*$") .. "/" .. target end
        path = target
        attr = lfs.symlinkattributes(path)
        guard = guard + 1
    end
    return path
end

function P.findLauncher()
    local env = os.getenv("KT_CHROMIUM_SH")
    if env and env ~= "" then return env end
    local dev = "/mnt/onboard/.adds/chromium/chromium.sh"
    if lfs.attributes(dev, "mode") == "file" then return dev end
    local src = debug.getinfo(1, "S").source:gsub("^@", "")
    local dir = realpath_dir(src:match("^(.*)/[^/]*$") or ".")
    local cand = dir .. "/../../chromium/desktop.sh"
    if lfs.attributes(cand, "mode") == "file" then return cand end
    return dev
end

local function killStale(tmp)
    pcall(function()
        for name in lfs.dir("/proc") do
            local pid = tonumber(name)
            if pid then
                local f = io.open("/proc/" .. name .. "/cmdline", "rb")
                if f then
                    local cl = f:read(4096) or ""
                    f:close()
                    if cl:find("--user-data-dir=" .. tmp .. "/profile", 1, true) then C.kill(pid, 9) end
                end
            end
        end
    end)
end

---------------------------------------------------------------------------------------------------
-- CDP transport over --remote-debugging-pipe (chromium reads fd 3, writes fd 4). Non-blocking both ways.
-- (Same design as apps/kt_chromium.koplugin, trimmed.)
---------------------------------------------------------------------------------------------------
local CDP = {}
CDP.__index = CDP
local MAX_OUTQ = 4 * 1024 * 1024

function CDP.new()
    return setmetatable({ next_id = 0, callbacks = {}, handlers = {}, chunks = {},
        buf = ffi.new("uint8_t[?]", 524288), alive = false, out = "", last_rx = os.time() }, CDP)
end

function CDP:start(launcher, env)
    pcall(function() C.signal(13, ffi.cast("kt_sighandler_t", 1)) end)
    local argv_strs = { "sh", launcher }
    local pid, rfd, wfd = ffiutil.runInSubProcess(function(_cpid, child_write_fd, child_read_fd)
        C.dup2(child_read_fd, 100)
        C.dup2(child_write_fd, 101)
        C.dup2(100, 3)
        C.dup2(101, 4)
        for fd = 5, 1023 do C.close(fd) end
        pcall(function() C.prctl(1, 9, 0, 0, 0) end) -- PR_SET_PDEATHSIG=SIGKILL
        pcall(function() C.setpriority(0, 0, 0) end)
        pcall(function() C.sched_setscheduler(0, 0, ffi.new("struct sched_param")) end)
        for k, v in pairs(env or {}) do C.setenv(k, tostring(v), 1) end
        local argv = ffi.new("char *[?]", #argv_strs + 1)
        for i, s in ipairs(argv_strs) do argv[i - 1] = ffi.cast("char *", s) end
        argv[#argv_strs] = nil
        C.execvp("/bin/sh", argv)
    end, "bidi")
    if not pid then return false, tostring(rfd) end
    self.pid, self.rfd, self.wfd = pid, rfd, wfd
    for _, fd in ipairs({ rfd, wfd }) do
        local fl = C.fcntl(fd, C.F_GETFL)
        C.fcntl(fd, C.F_SETFL, ffi.new("int", bit.bor(fl, C.O_NONBLOCK)))
    end
    self.alive = true
    self.last_rx = os.time()
    return true
end

function CDP:flush()
    while self.wfd and #self.out > 0 do
        local n = tonumber(C.write(self.wfd, self.out, #self.out))
        if n > 0 then
            self.out = (n < #self.out) and self.out:sub(n + 1) or ""
        else
            local e = ffi.errno()
            if n < 0 and e == 4 then -- EINTR
            elseif n < 0 and e == 11 then break -- EAGAIN
            else self.alive = false; return false end
        end
    end
    if #self.out > MAX_OUTQ then self.wedged = true end
    return true
end

function CDP:send(method, params, cb, session)
    if not self.alive or not self.wfd then return nil end
    self.next_id = self.next_id + 1
    local msg = { id = self.next_id, method = method, params = params or rapidjson.object({}) }
    if session then msg.sessionId = session end
    if cb then self.callbacks[self.next_id] = cb end
    self.out = self.out .. rapidjson.encode(msg) .. "\0"
    self:flush()
    return self.next_id
end

function CDP:reap()
    if not self.pid then return true end
    if self.reaped then return true end
    local st = ffi.new("int[1]")
    local r = C.waitpid(self.pid, st, C.WNOHANG)
    if r == self.pid or r == -1 then self.reaped = true; self.status = st[0]; return true end
    return false
end

function CDP:poll()
    if not self.rfd then return false end
    self:flush()
    local got_eof = false
    local msgs = {}
    for _ = 1, 64 do
        local n = tonumber(C.read(self.rfd, self.buf, 524288))
        if n > 0 then
            self.last_rx = os.time()
            local s = ffi.string(self.buf, n)
            local from = 1
            while true do
                local z = s:find("\0", from, true)
                if not z then
                    if from <= #s then self.chunks[#self.chunks + 1] = s:sub(from) end
                    break
                end
                self.chunks[#self.chunks + 1] = s:sub(from, z - 1)
                msgs[#msgs + 1] = table.concat(self.chunks)
                self.chunks = {}
                from = z + 1
            end
        elseif n == 0 then got_eof = true; break
        else
            local e = ffi.errno()
            if e ~= 11 and e ~= 4 then got_eof = true end
            break
        end
    end
    if not got_eof and self:reap() then got_eof = true end
    for _, raw in ipairs(msgs) do
        local ok, m = pcall(rapidjson.decode, raw)
        if ok and type(m) == "table" then self:dispatch(m) end
    end
    if got_eof then self.alive = false end
    return self.alive
end

function CDP:dispatch(m)
    if m.id then
        local cb = self.callbacks[m.id]
        self.callbacks[m.id] = nil
        if cb then
            local ok, err = pcall(cb, m.result, m.error and m.error.message or nil)
            if not ok then logger.err("kt_youtube cdp cb:", err) end
        end
    elseif m.method then
        local h = self.handlers[m.method]
        if h then
            local ok, err = pcall(h, m.params or {}, m)
            if not ok then logger.err("kt_youtube cdp " .. m.method .. ":", err) end
        end
    end
end

function CDP:killNow()
    self.alive = false
    if self.wfd then C.close(self.wfd); self.wfd = nil end
    if self.pid then C.kill(-self.pid, 9); self:reap() end
    if self.rfd then C.close(self.rfd); self.rfd = nil end
end

-- Non-blocking: close the pipe + SIGTERM the group, SIGKILL after 1.5 s.
function CDP:shutdown(on_done)
    self.alive = false
    self.callbacks = {}
    if self.wfd then C.close(self.wfd); self.wfd = nil end
    local pid = self.pid
    local function finish()
        if self.rfd then C.close(self.rfd); self.rfd = nil end
        self.pid = nil
        if on_done then on_done() end
    end
    if not pid then return finish() end
    if not self:reap() then C.kill(-pid, 15) end
    local ticks = 0
    local function tick()
        ticks = ticks + 1
        if self:reap() and C.kill(-pid, 0) ~= 0 then return finish() end
        if ticks == 6 then C.kill(-pid, 9) end
        if ticks >= 10 then return finish() end
        UIManager:scheduleIn(0.25, tick)
    end
    tick()
end

---------------------------------------------------------------------------------------------------
-- Direct streams. YouTube cuts every stream of its IFrame embed in our headless Chromium at ~0:42
-- (attestation / PO-token enforcement on the embed). Instead the page asks InnerTube's /player API as a
-- token-free app client, like yt-dlp does, and plays the returned stream addresses in a plain <video>
-- (+ <audio> for sound). The page fetches same-origin /yti/player?c=..&v=..; serve() below turns that
-- into the real POST to www.youtube.com with Fetch.continueRequest (url/method/body/headers replaced,
-- invisible to the page, so no CORS), so Chromium does the HTTPS and the JSON parse (~30-300 KB, parsed
-- once in JS and dropped) and KOReader never blocks. Measured 2026-12-12 (yt-dlp's client table):
--   ios_producer: always OK, H.264 + AAC only, no captions, full-length streams (whole 10-min file fetched)
--   visionos: VP9/AV1/H.264 + captions, needs visitorData, ~1 in 3 answers "confirm you're not a bot"
--     and its streams are sometimes refused (403) -> the page falls through to the next client
--   android_vr: OK answers but every stream 403 (since 2026-08) -> not used
-- Client versions: yt-dlp yt_dlp/extractor/youtube/_base.py INNERTUBE_CLIENTS.
---------------------------------------------------------------------------------------------------
P.CLIENTS = {
    visionos = { name = "VISIONOS", version = "1.02", id = 101, vd = true, caps = true,
        ua = "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
        client = { deviceMake = "Apple", deviceModel = "RealityDevice17,1", osName = "visionOS", osVersion = "26.5.23O471" } },
    ios_producer = { name = "IOS_PRODUCER", version = "0.147.945", id = 92,
        ua = "com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
        client = { deviceMake = "Apple", deviceModel = "iPhone16,2", osName = "iPhone", osVersion = "18.3.2.22D82" } },
}
-- order tried per video; VP9 (codec "auto", lighter on the Kobo) needs visionos, H.264 is always there
function P.clientOrder(codec, native)
    -- native engine: the iOS client's streams download outside Chromium (visionos' answer 403 there),
    -- and H.264 decodes as fast as VP9 in ktvdec (it was Chromium that was slow at H.264)
    if codec == "h264" or native then return { "ios_producer", "visionos" } end
    return { "visionos", "ios_producer" }
end
local WEB_UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0 Safari/537.36"

local function urldecode(s)
    return (s:gsub("%+", " "):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end
local function query(url)
    local q = {}
    for k, v in (url:match("%?(.*)$") or ""):gmatch("([^&=]+)=([^&]*)") do q[urldecode(k)] = urldecode(v) end
    return q
end

---------------------------------------------------------------------------------------------------
-- The page Chromium shows, laid out by kt.layout(): our own <video> on direct stream addresses
-- (see "Direct streams" below), or YouTube's IFrame player as the fallback.
---------------------------------------------------------------------------------------------------
local PAGE = [==[<!doctype html><html><head><meta charset="utf-8"><title>kt-youtube</title><style>
html,body{margin:0;padding:0;background:#000;overflow:hidden}
#wrap{position:absolute;left:0;top:0;transform-origin:0 0;background:#000}
#p{width:100%;height:100%;display:block}
#v{position:absolute;left:0;top:0;width:100%;height:100%;object-fit:contain;background:#000;display:none}
video::cue{background:rgba(0,0,0,.85);color:#fff;font-weight:600;font-family:sans-serif}
#tint{position:absolute;left:0;top:0;width:100%;height:100%;mix-blend-mode:multiply;pointer-events:none;display:none}
</style></head><body><div id="wrap"><div id="p"></div><video id="v" muted playsinline preload="auto"></video><div id="tint"></div></div>
<script>
var kt = {P:null, ready:0, apiReady:0, st:-2, err:0, cc:1, pending:null, title:'', author:'', mode:'', D:null, noD:{}, seq:0};
kt.sound=0;
kt.direct=0;
kt.native=0;
kt.clients=[];
kt.codec='auto';
kt.vol = 100;
kt.q = 'small';
kt.log = []; kt.nlog = 0;
kt.note = function(s){ kt.nlog++; kt.log.push(Math.round(performance.now()/1000) + ' ' + s); if (kt.log.length > 30) kt.log.shift(); };
kt.applySound = function(p){ try { if (kt.sound) { p.unMute(); p.setVolume(kt.vol); } else p.mute(); } catch(x) {} };
kt.setcal = function(cal){
  // Per-channel gains. Chromium ignores SVG reference filters (url(#..)) on the cross-origin player
  // iframe, so: a multiply-blended colour layer over the video (gain/max per channel) and a CSS
  // brightness(max) in front of the mode's filter to restore the level. (Gamma: not possible in CSS.)
  var w = document.getElementById('wrap'), t = document.getElementById('tint'), f = kt.filter || 'none';
  var g = cal ? [cal[0][0], cal[1][0], cal[2][0] ] : [1, 1, 1];
  var mx = Math.max(g[0], g[1], g[2]);
  var on = Math.abs(g[0] - g[1]) > 0.004 || Math.abs(g[1] - g[2]) > 0.004;
  t.style.display = on ? 'block' : 'none';
  t.style.background = 'rgb(' + g.map(function(v){ return Math.round(255 * v / mx); }).join(',') + ')';
  var b = on ? 'brightness(' + mx.toFixed(3) + ')' : (Math.abs(mx - 1) > 0.004 ? 'brightness(' + mx.toFixed(3) + ')' : '');
  f = f.replace('url(#ktcal)', b).replace(/^\s+/, '');
  w.style.filter = f || 'none';
};
kt.layout = function(c){
  var w = document.getElementById('wrap');
  w.style.width = c.cw + 'px'; w.style.height = c.ch + 'px';
  var t = c.rot ? ('translate(' + c.vw + 'px,0) rotate(90deg) scale(' + c.sx + ',' + c.sy + ')')
                : ('scale(' + c.sx + ',' + c.sy + ')');
  if (c.rot == 270) t = 'translate(0,' + c.vh + 'px) rotate(-90deg) scale(' + c.sx + ',' + c.sy + ')';
  w.style.transform = t;
  kt.filter = c.filter || 'none';
  kt.setcal(c.cal);
  document.body.style.width = c.vw + 'px'; document.body.style.height = c.vh + 'px';
  if (kt.P && kt.P.setSize) kt.P.setSize(c.cw, c.ch);
};

// ---------------------------------------------------------------------------------------------
// Direct streams: our own <video> (+ <audio> when there is sound) on the stream addresses that
// YouTube's /player API gives a token-free app client (the Lua side forwards /yti/player to it).
// No embed, so no attestation cutoff. Falls back to the IFrame embed when no client gets streams.
// ---------------------------------------------------------------------------------------------
kt.V = document.getElementById('v');
kt.A = null;
kt.HEIGHT = {tiny:144, small:240, medium:360, large:480, hd720:720};
kt.timeout = function(url, ms){
  var ac = new AbortController(), t = setTimeout(function(){ ac.abort(); }, ms);
  return fetch(url, {signal: ac.signal, cache: 'no-store'}).finally(function(){ clearTimeout(t); });
};
kt.visitor = function(){
  if (kt.vd) return Promise.resolve(kt.vd);
  return kt.timeout('/yt/vd', 15000).then(function(r){ return r.text(); }).then(function(s){
    var m = s.match(/"(Cg[st][A-Za-z0-9_%\-]{16,})"/);
    kt.vd = m ? decodeURIComponent(m[1]) : '';
    return kt.vd;
  });
};
kt.pick = function(list, kind){
  var ok = list.filter(function(f){
    if (kind == 'v' && kt.native && kt.D && !kt.noN[kt.D.id] && f.m.indexOf('av01') >= 0) return false;
    try { return kt.V.canPlayType(f.m) == 'probably' || kt.V.canPlayType(f.m) == 'maybe'; } catch (x) { return false; } });
  if (!ok.length) return null;
  if (kind == 'a') {
    var rank = function(f){ var aac = /mp4a\.40\.2/.test(f.m) ? 0 : (/opus/.test(f.m) ? 1 : 2);
      return aac * 1e6 + Math.abs((f.br || 128000) - 128000) / 1000; };
    ok.sort(function(a, b){ return rank(a) - rank(b); });
    return ok[0];
  }
  var want = kt.HEIGHT[kt.q] || 240;
  var pref = kt.codec == 'h264' ? ['avc1', 'vp9', 'vp09', 'av01'] : ['vp9', 'vp09', 'avc1', 'av01'];
  var cr = function(f){ for (var i = 0; i < pref.length; i++) if (f.m.indexOf(pref[i]) >= 0) return i; return 9; };
  var hr = function(f){ var h = Math.min(f.w || f.h, f.h) || f.h; return h <= want ? (want - h) : 1000 + h - want; };
  ok.sort(function(a, b){ return (hr(a) - hr(b)) * 100 + ((a.fps > 30) - (b.fps > 30)) * 10 + (cr(a) - cr(b)); });
  return ok[0];
};
kt.curT = function(){
  var D = kt.D, v = kt.V;
  if (!D) return 0;
  if (!D.started || v.readyState < 1) return D.at || 0;
  return v.currentTime || 0;
};
kt.loadD = function(id, start){
  kt.dropI();
  kt.mode = 'd'; kt.err = 0; kt.st = -1; kt.N = null; kt.cues = null;
  kt.stopD();
  kt.D = {id:id, at:start || 0, ci:0, tries:0, seq:++kt.seq};
  kt.note('direct ' + id + ' @' + Math.floor(start || 0));
  kt.fetchD(kt.D);
  return 'direct';
};
kt.cbad = {};
kt.fetchD = function(D){
  if (D !== kt.D) return;
  // a client whose streams were refused twice in a row (last 20 min) is skipped, unless it is the last one
  while (D.ci < kt.clients.length - 1) {
    var b = kt.cbad[kt.clients[D.ci].n];
    if (!b || b.n < 2 || Date.now() - b.t > 1200000) break;
    D.ci++;
  }
  if (D.ci >= kt.clients.length) return kt.toI(D.id, kt.curT(), 'no client');
  var c = kt.clients[D.ci];
  var go = function(vd){
    return kt.timeout('/yti/player?c=' + c.n + '&v=' + encodeURIComponent(D.id) + (vd ? '&vd=' + encodeURIComponent(vd) : ''), 20000)
      .then(function(r){ if (!r.ok) throw new Error('HTTP ' + r.status); return r.json(); })
      .then(function(j){ if (D === kt.D) kt.useD(D, c, j); });
  };
  (c.vd ? kt.visitor().then(go) : go(''))['catch'](function(e){
    if (D !== kt.D) return;
    kt.note(c.n + ': ' + e);
    D.ci++; D.tries = 0; kt.fetchD(D);
  });
};
kt.useD = function(D, c, j){
  var ps = j.playabilityStatus || {}, sd = j.streamingData, vd = j.videoDetails || {};
  var tr = (((j.captions || {}).playerCaptionsTracklistRenderer || {}).captionTracks) || [];
  if (tr.length) D.caps = tr.map(function(t){ return {u:t.baseUrl, l:t.languageCode || '', asr:t.kind == 'asr', tr:!!t.isTranslatable}; });
  if (ps.status != 'OK' || !sd) {
    kt.note(c.n + ': ' + ps.status + ' ' + (ps.reason || ''));
    D.ci++; D.tries = 0; return kt.fetchD(D);
  }
  if (vd.isLive || vd.isPostLiveDvr) return kt.toI(D.id, D.at, 'live');
  var conv = function(f){ return {u:f.url, m:f.mimeType || '', h:f.height || 0, w:f.width || 0, fps:f.fps || 30, br:f.bitrate || 0,
    itag:f.itag, q:f.qualityLabel || '', dflt:!f.audioTrack || f.audioTrack.audioIsDefault}; };
  var fs = (sd.adaptiveFormats || []).filter(function(f){ return f.url; }).map(conv);
  D.vl = fs.filter(function(f){ return f.m.indexOf('video/') == 0; });
  D.al = fs.filter(function(f){ return f.m.indexOf('audio/') == 0 && f.dflt; });
  if (!D.al.length) D.al = fs.filter(function(f){ return f.m.indexOf('audio/') == 0; });
  if (!D.vl.length) { kt.note(c.n + ': no streams'); D.ci++; D.tries = 0; return kt.fetchD(D); }
  D.client = c.n;
  D.dur = +vd.lengthSeconds || 0;
  D.title = vd.title || ''; D.author = vd.author || '';
  D.exp = Date.now() + ((+sd.expiresInSeconds || 21000) - 120) * 1000;
  j = null;
  kt.playD(D, D.at);
  if (!D.caps && kt.cc) kt.capsOnly(D);
};
// the iOS client has no captions: ask a client that has them (once per video), only for the track list
kt.capsOnly = function(D){
  if (D.capTried) return;
  D.capTried = 1;
  var c = kt.clients.filter(function(x){ return x.caps; })[0];
  if (!c) return;
  var go = function(vd){
    return kt.timeout('/yti/player?c=' + c.n + '&v=' + encodeURIComponent(D.id) + (vd ? '&vd=' + encodeURIComponent(vd) : ''), 20000)
      .then(function(r){ return r.json(); }).then(function(j){
        var tr = (((j.captions || {}).playerCaptionsTracklistRenderer || {}).captionTracks) || [];
        j = null;
        if (D !== kt.D || !tr.length) return;
        D.caps = tr.map(function(t){ return {u:t.baseUrl, l:t.languageCode || '', asr:t.kind == 'asr', tr:!!t.isTranslatable}; });
        kt.setCaps();
      });
  };
  (c.vd ? kt.visitor().then(go) : go(''))['catch'](function(e){ kt.note('captions: ' + e); });
};
// a fast start plays this video without the page (Lua's "Fast start"): only its captions, as kt.cues
kt.capD = function(id){
  if (kt.D && kt.D.id == id && kt.D.capOnly) return 'busy';
  kt.dropI(); kt.stopD();
  kt.mode = 'd'; kt.err = 0; kt.st = -1; kt.N = null; kt.cues = null;
  kt.D = {id:id, at:0, ci:0, tries:0, seq:++kt.seq, nat:1, capOnly:1};
  kt.note('captions only ' + id);
  kt.capsOnly(kt.D);
  return 'caps';
};
kt.capUrl = function(D){
  var c = D.caps || [], en = function(x){ return /^en/.test(x.l); }, pick = null, tl = '';
  pick = c.filter(function(x){ return en(x) && !x.asr; })[0] || c.filter(en)[0];
  if (!pick) { pick = c.filter(function(x){ return !x.asr && x.tr; })[0] || c.filter(function(x){ return x.tr; })[0]; if (pick) tl = '&tlang=en'; }
  if (!pick) pick = c[0];
  if (!pick || !pick.u) return '';
  return '/yt/tt?u=' + encodeURIComponent(pick.u + tl);
};
kt.setCaps = function(){
  var v = kt.V, D = kt.D;
  if (D && D.nat) return kt.natCaps();
  var old = v.querySelector('track');
  if (old) old.parentNode.removeChild(old);
  if (!kt.cc || !D || !D.caps || !D.caps.length) return;
  var u = kt.capUrl(D);
  if (!u) return;
  var t = document.createElement('track');
  t.kind = 'subtitles'; t.srclang = 'en'; t.src = u; t['default'] = true;
  v.appendChild(t);
  setTimeout(function(){ try { if (v.textTracks[0]) v.textTracks[0].mode = kt.cc ? 'showing' : 'hidden'; } catch (x) {} }, 0);
};
kt.audio = function(){
  if (!kt.A) {
    var a = kt.A = new Audio();
    a.preload = 'auto';
    a.addEventListener('error', function(){ kt.mediaErr('audio', a.error ? a.error.code : 0); });
  }
  return kt.A;
};
kt.playD = function(D, at){
  var v = kt.V;
  D.vf = kt.pick(D.vl, 'v');
  D.af = kt.sound ? kt.pick(D.al, 'a') : null;
  if (!D.vf) { kt.note(D.client + ': no playable video format'); D.ci++; return kt.fetchD(D); }
  kt.note(D.client + ' ' + D.vf.itag + ' ' + D.vf.m + ' ' + (D.af ? D.af.itag : '-'));
  if (kt.native && !kt.noN[D.id]) return kt.natPlay(D, at || 0);
  D.at = at || 0; D.started = 0; D.t0 = performance.now();
  document.getElementById('p').style.display = 'none';
  v.style.display = 'block';
  v.muted = true;
  v.src = D.vf.u + '#t=' + (at || 0).toFixed(2);
  kt.setCaps();
  if (D.af) { var a = kt.audio(); a.src = D.af.u + '#t=' + (at || 0).toFixed(2); a.volume = kt.vol / 100; }
  else if (kt.A) { kt.A.pause(); kt.A.removeAttribute('src'); }
  var p = v.play(); if (p && p['catch']) p['catch'](function(){});
};
// Native engine (Lua's Settings -> Engine): this page only finds the stream addresses (YouTube gives
// them to Chromium); the Kobo's own player (ktvdec) downloads, decodes and paces them. Lua reads kt.N
// from the status and starts it; kt.natFail hands the video back to the <video> element.
kt.noN = {}; kt.nseq = 0; kt.N = null;
kt.natPlay = function(D, at){
  kt.stopD();
  D.nat = 1; D.at = at; D.started = 0; D.t0 = 0;
  kt.N = {n:++kt.nseq, id:D.id, u:D.vf.u, a:D.af ? D.af.u : '', at:at, itag:D.vf.itag, m:D.vf.m, h:D.vf.h, w:D.vf.w};
  kt.st = 3;
  if (kt.cc) { if (D.caps) kt.natCaps(); else kt.capsOnly(D); }
  return 'native';
};
kt.natFail = function(why, at){
  var D = kt.D;
  kt.note('native player: ' + why + ' -> <video>');
  kt.N = null;
  if (!D) return 0;
  kt.noN[D.id] = 1; D.nat = 0;
  kt.playD(D, at || D.at || 0);
  return 1;
};
// captions for the native engine: cues for Lua to draw ([start, end, text])
kt.cues = null; kt.cseq = 0;
kt.natCaps = function(){
  var D = kt.D;
  if (!D || !D.caps || !D.caps.length || D.capsLoading) return;
  var u = kt.capUrl(D);
  if (!u) return;
  D.capsLoading = 1;
  kt.timeout(u, 20000).then(function(r){ return r.text(); }).then(function(t){
    if (D !== kt.D) return;
    kt.cues = {n:++kt.cseq, id:D.id, c:kt.parseVTT(t)};
    kt.note('captions: ' + kt.cues.c.length + ' cues');
  })['catch'](function(e){ D.capsLoading = 0; kt.note('captions: ' + e); });
};
kt.parseVTT = function(s){
  var out = [], ts = function(x){ var p = x.split(':'), t = 0; for (var i = 0; i < p.length; i++) t = t * 60 + parseFloat(p[i]); return t; };
  s.replace(/\r/g, '').split(/\n\n+/).forEach(function(b){
    var L = b.split('\n'), i = 0;
    while (i < L.length && L[i].indexOf('-->') < 0) i++;
    if (i >= L.length) return;
    var m = L[i].match(/([\d:.]+)\s*-->\s*([\d:.]+)/);
    if (!m) return;
    var a = ts(m[1]), e = ts(m[2]);
    var txt = L.slice(i + 1).join('\n').replace(/<[^>]*>/g, '').replace(/&amp;/g, '&').replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>').replace(/&#39;/g, "'").replace(/&quot;/g, '"').replace(/&nbsp;/g, ' ').replace(/^\s+|\s+$/g, '');
    if (txt && e - a > 0.05) out.push([a, e, txt]);
  });
  return out;
};
kt.stopD = function(){
  var v = kt.V;
  try { v.pause(); var t = v.querySelector('track'); if (t) v.removeChild(t); v.removeAttribute('src'); v.load(); } catch (x) {}
  if (kt.A) { try { kt.A.pause(); kt.A.removeAttribute('src'); kt.A.load(); } catch (x) {} }
  v.style.display = 'none';
};
kt.mediaErr = function(which, code){
  var D = kt.D;
  if (kt.mode != 'd' || !D || !D.vf || D.nat) return;
  var at = kt.curT();
  kt.note(which + ' error ' + code + ' at ' + Math.floor(at) + ' (' + D.client + ')');
  // never played: this client's addresses are refused -> next client. Played: the addresses expired
  // or a server dropped us -> new addresses from the same client, twice, then the next client.
  if (!D.started) { var b = kt.cbad[D.client] = kt.cbad[D.client] || {n:0}; b.n++; b.t = Date.now(); }
  if (!D.started || D.tries >= 2) { D.ci++; D.tries = 0; }
  else D.tries++;
  D.at = at; D.vf = null; D.started = 0; D.good = 0;
  kt.st = 3;
  var seq = D.seq;
  setTimeout(function(){ if (kt.D && kt.D.seq == seq) kt.fetchD(kt.D); }, 1000);
};
kt.toI = function(id, at, why){
  kt.note('embed fallback (' + why + ') ' + id);
  kt.N = null;
  kt.noD[id] = 1;
  kt.stopD();
  kt.D = null;
  kt.mode = 'i';
  document.getElementById('p').style.display = 'block';
  return kt.loadI(id, at);
};
(function(){
  var v = kt.V;
  v.addEventListener('playing', function(){
    var D = kt.D; if (kt.mode != 'd' || !D) return;
    kt.st = 1; D.started = 1; D.good = D.good || performance.now(); kt.cbad[D.client] = null;
    kt.syncA(true);
  });
  v.addEventListener('pause', function(){ if (kt.mode == 'd' && !v.ended && kt.D && kt.D.started) kt.st = 2; if (kt.A) kt.A.pause(); });
  v.addEventListener('waiting', function(){ if (kt.mode == 'd' && kt.D && kt.D.started) kt.st = 3; if (kt.A) kt.A.pause(); });
  v.addEventListener('seeking', function(){ if (kt.A && kt.A.src) { kt.A.pause(); try { kt.A.currentTime = v.currentTime; } catch (x) {} } });
  v.addEventListener('ended', function(){ if (kt.mode == 'd') kt.st = 0; if (kt.A) kt.A.pause(); });
  v.addEventListener('ratechange', function(){ if (kt.A) kt.A.playbackRate = v.playbackRate; });
  v.addEventListener('error', function(){ kt.mediaErr('video', v.error ? v.error.code : 0); });
  v.addEventListener('timeupdate', function(){
    var D = kt.D;
    if (D && D.tries && D.good && performance.now() - D.good > 60000) D.tries = 0;
  });
})();
// keep the sound on the picture: the video element is the clock
kt.syncA = function(hard){
  var v = kt.V, a = kt.A, D = kt.D;
  if (kt.mode != 'd' || !a || !D || !D.af || !a.src) return;
  if (v.paused || v.ended || v.seeking || v.readyState < 3) { if (!a.paused) a.pause(); return; }
  var dt = a.currentTime - v.currentTime;
  if (hard || a.paused || Math.abs(dt) > 0.3) {
    if (Math.abs(dt) > 0.08) try { a.currentTime = v.currentTime; } catch (x) {}
    a.volume = kt.vol / 100;
    if (a.paused) { var p = a.play(); if (p && p['catch']) p['catch'](function(){}); }
  }
};
setInterval(function(){
  kt.syncA(false);
  // a stream that never starts (no error, no data) counts as refused
  var D = kt.D;
  if (kt.mode == 'd' && D && D.vf && !D.started && D.t0 && performance.now() - D.t0 > 30000) { D.t0 = 0; kt.mediaErr('video', 'timeout'); }
}, 1000);
kt.setq = function(q){
  kt.q = q || kt.q;
  var D = kt.D;
  if (kt.mode != 'd' || !D || !D.vf) return 'pending';
  if (D.nat) {
    var g = kt.pick(D.vl, 'v');
    if (g && g.itag != D.vf.itag) { D.vf = g; kt.N = {n:++kt.nseq, id:D.id, u:g.u, a:D.af ? D.af.u : '', at:-1, itag:g.itag, m:g.m, h:g.h, w:g.w}; }
    return q + '|' + D.vf.m.replace(/^.*codecs="?([^".]*).*$/, '$1') + ' ' + (D.vf.q || (D.vf.h + 'p')) + ' native (' + D.client + ')';
  }
  var f = kt.pick(D.vl, 'v');
  if (f && f.itag != D.vf.itag) {
    var at = kt.curT(), paused = kt.V.paused && D.started;
    D.vf = f; D.at = at; D.started = 0;
    kt.V.src = f.u + '#t=' + at.toFixed(2);
    if (!paused) { var p = kt.V.play(); if (p && p['catch']) p['catch'](function(){}); }
  }
  return q + '|' + D.vf.m.replace(/^.*codecs="?([^".]*).*$/, '$1') + ' ' + (D.vf.q || (D.vf.h + 'p')) + ' direct (' + D.client + ')';
};
kt.dstatus = function(){
  var v = kt.V, D = kt.D, r = {api:1, ready:1, s:kt.st, e:kt.err, m:'d', nl:kt.nlog};
  if (D) {
    r.id = D.id; r.title = D.title; r.author = D.author;
    r.t = kt.curT(); r.d = D.dur || (isFinite(v.duration) ? v.duration : 0);
    if (D.vf) r.q = kt.q;
    if (D.nat && kt.N) r.nat = kt.N;
    if (kt.cues && kt.cues.id == D.id) r.cn = kt.cues.n;
    try { var b = v.buffered; if (b.length && r.d) r.b = b.end(b.length - 1) / r.d; } catch (x) {}
  }
  return r;
};

// ---------------------------------------------------------------------------------------------
// YouTube's IFrame embed (fallback; the only player when direct streams are off)
// ---------------------------------------------------------------------------------------------
kt.ensureApi = function(){
  if (kt.apiLoading) return;
  kt.apiLoading = 1;
  var s = document.createElement('script'); s.src = 'https://www.youtube.com/iframe_api';
  document.body.appendChild(s);
};
kt.make = function(id, start){
  kt.P = new YT.Player('p', {width:'100%', height:'100%', videoId:id || '',
    playerVars:{autoplay:1, mute:kt.sound ? 0 : 1, controls:0, playsinline:1, rel:0, iv_load_policy:3, fs:0,
      disablekb:1, cc_load_policy:kt.cc, cc_lang_pref:'en', start:Math.floor(start||0), enablejsapi:1,
      origin:location.origin},
    events:{
      onReady:function(e){kt.ready=1; kt.applySound(e.target);
        if(kt.pending){var q=kt.pending; kt.pending=null; kt.loadI(q[0], q[1]);} },
      onStateChange:function(e){kt.st=e.data; if(e.data==1) kt.err=0;},
      onError:function(e){kt.err=e.data;}
    }});
};
kt.loadI = function(id, start){
  kt.mode = 'i';
  kt.err = 0; kt.st = -1;
  document.getElementById('p').style.display = 'block';
  if (!kt.apiReady) { kt.pending = [id, start]; kt.ensureApi(); return 'queued'; }
  if (!kt.P) { kt.make(id, start); return 'created'; }
  if (!kt.ready) { kt.pending = [id, start]; return 'queued'; }
  kt.P.loadVideoById({videoId:id, startSeconds:start||0});
  kt.applySound(kt.P);
  return 'loaded';
};
// the embed takes a lot of memory: gone while direct streams play
kt.dropI = function(){
  kt.pending = null;
  if (!kt.P) return;
  try { if (kt.P.destroy) kt.P.destroy(); } catch(x) {}
  kt.P = null; kt.ready = 0;
  var old = document.getElementById('p'); if (old && old.tagName == 'IFRAME') old.parentNode.removeChild(old), old = null;
  if (!old) { var d = document.createElement('div'); d.id = 'p'; var w = document.getElementById('wrap');
    w.insertBefore(d, w.firstChild); }
};
kt.load = function(id, start){
  if (kt.direct && !kt.noD[id]) return kt.loadD(id, start);
  if (kt.mode == 'd') { kt.stopD(); kt.D = null; }
  return kt.loadI(id, start);
};
// Recreate the player from scratch at a position: a fresh player instance (and, after the Lua side
// clears cookies, a fresh visitor) gets a fresh stream attestation. YouTube cuts streams whose
// attestation is pending/failed after ~1 minute with a generic error 5, whatever the codec.
// Direct streams: new stream addresses.
kt.reload = function(id, start){
  if (kt.direct && !kt.noD[id]) return kt.loadD(id, start);
  if (kt.mode == 'd') { kt.stopD(); kt.D = null; }
  kt.dropI();
  kt.err = 0; kt.st = -1; kt.mode = 'i';
  document.getElementById('p').style.display = 'block';
  if (!kt.apiReady) { kt.pending = [id, start]; kt.ensureApi(); return 'queued'; }
  kt.make(id, start);
  return 'reloaded';
};
kt.cmd = function(c, a){
  if (c=='vol') { kt.vol = Math.max(0, Math.min(100, a)); if (kt.A) kt.A.volume = kt.vol / 100; if (kt.P && kt.ready) kt.applySound(kt.P); return 1; }
  if (c=='cc') kt.cc = a ? 1 : 0;
  if (kt.mode == 'd') {
    var v = kt.V, D = kt.D;
    if (!D) return 0;
    var pl = function(){ var p = v.play(); if (p && p['catch']) p['catch'](function(){}); };
    // addresses expire after ~6 h: a long-paused video gets new ones before it plays on
    if ((c=='play' || (c=='toggle' && v.paused)) && D.exp && Date.now() > D.exp && D.vf) {
      kt.note('addresses expired, refreshing'); D.at = kt.curT(); D.tries = 0; D.vf = null; D.started = 0; kt.stopD(); kt.fetchD(D); return 1; }
    if (c=='play') pl();
    else if (c=='pause') v.pause();
    else if (c=='toggle') { if (v.paused) pl(); else v.pause(); }
    else if (c=='seek') { if (D.started) v.currentTime = Math.max(0, Math.min((D.dur || 1e9) - 1, v.currentTime + a)); }
    else if (c=='seekto') { if (D.started) v.currentTime = Math.max(0, a); else D.at = a; }
    else if (c=='stop') v.pause();
    else if (c=='cc') { var tt = v.textTracks[0]; if (tt) tt.mode = a ? 'showing' : 'hidden'; else if (a) { if (D.caps) kt.setCaps(); else kt.capsOnly(D); } }
    else if (c=='rate') v.playbackRate = a;
    return 1;
  }
  var P = kt.P;
  if (!P || !kt.ready) return 0;
  if (c=='play') P.playVideo();
  else if (c=='pause') P.pauseVideo();
  else if (c=='toggle') { if (P.getPlayerState()==1) P.pauseVideo(); else P.playVideo(); }
  else if (c=='seek') P.seekTo(Math.max(0, (P.getCurrentTime()||0) + a), true);
  else if (c=='seekto') P.seekTo(a, true);
  else if (c=='stop') P.stopVideo();
  else if (c=='cc') { try { if (a) { P.loadModule('captions'); P.setOption('captions','track',{languageCode:'en'}); } else P.unloadModule('captions'); } catch(x) {} }
  else if (c=='rate') P.setPlaybackRate(a);
  return 1;
};
kt.status = function(){
  if (kt.mode == 'd') return JSON.stringify(kt.dstatus());
  var P = kt.P, r = {api:kt.direct ? 1 : kt.apiReady, ready:kt.ready, s:kt.st, e:kt.err, m:kt.mode || 'i', nl:kt.nlog};
  if (P && kt.ready && P.getCurrentTime) {
    try { r.t = P.getCurrentTime(); r.d = P.getDuration(); r.q = P.getPlaybackQuality();
      r.b = P.getVideoLoadedFraction(); var vd = P.getVideoData && P.getVideoData();
      if (vd) { r.id = vd.video_id; r.title = vd.title; r.author = vd.author; } } catch(x) {}
  }
  return JSON.stringify(r);
};
function onYouTubeIframeAPIReady(){ kt.apiReady = 1; if (kt.pending) { var q = kt.pending; kt.pending = null; kt.make(q[0], q[1]); } else if (!kt.direct) kt.make('', 0); }
if (!kt.direct) kt.ensureApi();
</script></body></html>]==]

-- Runs inside the embed frame (YouTube's own page): pick the quality (YouTube's player API
-- setPlaybackQualityRange) and hide YouTube's title/pause overlays, which our UI already shows.
local FRAME_JS = [[(function(q){
  var mp = document.getElementById('movie_player');
  if (!document.getElementById('kt-style')) {
    var s = document.createElement('style'); s.id = 'kt-style';
    s.textContent = '.ytp-chrome-top,.ytp-gradient-top,.ytp-pause-overlay,.ytp-watermark,.ytp-large-play-button,' +
      '.ytp-show-cards-title,.ytp-youtube-button,.ytp-chrome-bottom,.ytp-gradient-bottom,.ytp-ce-element,' +
      '.ytp-paid-content-overlay,.ytp-impression-link,.ytp-shorts-title-channel{display:none!important}' +
      '.ytp-caption-segment{background:rgba(0,0,0,.85)!important;color:#fff!important;font-weight:600!important}';
    (document.head || document.documentElement).appendChild(s);
  }
  if (!mp || !mp.setPlaybackQualityRange) return 'noplayer';
  var cur = mp.getPlaybackQuality && mp.getPlaybackQuality();
  if (cur != q) mp.setPlaybackQualityRange(q, q);
  var codec = '';
  try { var sn = mp.getStatsForNerds && mp.getStatsForNerds(); codec = sn && (sn.codecs || sn.video_codec) || ''; } catch (e) {}
  return (cur || '') + '|' + codec;
})(%q)]]

-- Injected into every new document; inside YouTube's embed frame it hides VP9/AV1 support so the
-- player picks H.264 (cheapest to decode in software on the Kobo's ARM CPU).
local H264_JS = [[(function(){
  if (!/(^|\.)youtube(-nocookie)?\.com$/.test(location.hostname)) return;
  var ok = function(t){ return !/vp0?9|vp8|av01/i.test(String(t || '')); };
  ['MediaSource', 'ManagedMediaSource'].forEach(function(n){
    var M = window[n]; if (!M || !M.isTypeSupported) return;
    var o = M.isTypeSupported.bind(M);
    M.isTypeSupported = function(t){ return ok(t) && o(t); };
  });
  var cp = HTMLMediaElement.prototype.canPlayType;
  HTMLMediaElement.prototype.canPlayType = function(t){ return ok(t) ? cp.call(this, t) : ''; };
  if (navigator.mediaCapabilities && navigator.mediaCapabilities.decodingInfo) {
    var mc = navigator.mediaCapabilities, dc = mc.decodingInfo.bind(mc);
    mc.decodingInfo = function(c){
      var t = c && c.video && c.video.contentType;
      if (t && !ok(t)) return Promise.resolve({supported:false, smooth:false, powerEfficient:false});
      return dc(c);
    };
  }
})();]]

---------------------------------------------------------------------------------------------------
-- Session
---------------------------------------------------------------------------------------------------
local S = {}
S.__index = S
P.Session = S

-- Video geometry presets (device pixels). cw/ch = CSS size of the embed (drives caption/overlay scale).
-- The video's inner edge is rounded UP to a multiple of 16 px: the MTK driver widens every update to
-- 16-px boundaries, so a 602-px-tall video refreshed rows 0-607 (into the progress bar) and the info line's
-- refresh started at row 592 (into the video). The two collided every couple of seconds: the driver
-- re-queues the overlap as a slow non-dithered update -> a slow frame and a faint line at the seam.
local function up16(v) return math.ceil(v / 16) * 16 end
function P.geometry(kind, W, H)
    if kind == "short" then
        local vh = H
        local vw = up16(math.floor(vh * 9 / 16))      -- 816
        return { kind = kind, x = 0, y = 0, vw = vw, vh = vh, cw = math.floor(vw / 2), ch = math.floor(vh / 2), rot = 0 }
    elseif kind == "full" then -- landscape, rotated by Chromium's compositor
        local lw = H                                  -- landscape width = screen height
        local lh = up16(math.floor(lw * 9 / 16))      -- 816 (x = 256, aligned)
        local cw = math.floor(lw / 2)
        -- embed at exact 16:9 (stretched <1% to the aligned size) so YouTube doesn't letterbox a 1-2 px bar
        return { kind = kind, x = W - lh, y = 0, vw = lh, vh = lw, cw = cw, ch = math.floor(cw * 9 / 16 + 0.5), rot = 90 }
    end
    local vh = up16(math.floor(W * 9 / 16))           -- 608
    local cw = math.floor(W / 2)
    return { kind = "normal", x = 0, y = 0, vw = W, vh = vh, cw = cw, ch = math.floor(cw * 9 / 16 + 0.5), rot = 0 }
end

function P.new(opts)
    local s = setmetatable({
        cdp = nil, state = "off", stage = "", opts = opts or {}, contexts = {}, embed_frame = nil,
        status = {}, frame = nil, screencasting = false, listeners = {},
        nofast = {}, nobridge = {}, -- videos that go the normal way this session (see "Fast start")
    }, S)
    return s
end

function S:emit(ev, ...)
    local f = self.listeners[ev]
    if f then
        local ok, err = pcall(f, ...)
        if not ok then logger.err("kt_youtube listener " .. ev .. ":", err) end
    end
end
function S:on(ev, f) self.listeners[ev] = f end

function S:isUp() return self.cdp ~= nil and self.cdp.alive end

function S:start()
    if self:isUp() or self.state == "starting" then return true end
    local launcher = P.findLauncher()
    if lfs.attributes(launcher, "mode") ~= "file" then
        self.state = "missing"
        self.stage = "Chromium bundle not installed (" .. launcher .. ")"
        self:emit("status")
        return false, self.stage
    end
    self.tmp = os.getenv("KT_YOUTUBE_TMP") or (launcher:match("desktop%.sh$") and "/tmp/kt-youtube-cr-pc" or "/tmp/kt-youtube-cr")
    killStale(self.tmp)
    self.cdp = CDP.new()
    local env = {
        CHROMIUM_TMP = self.tmp,
        CHROMIUM_JS_HEAP = self.opts.js_heap or 128,
        -- below ktyt_net's workers (1000): when memory runs out the kernel kills a worker, not the video
        CHROMIUM_OOM_ADJ = 500,
        CHROMIUM_EXTRA_FLAGS = "--autoplay-policy=no-user-gesture-required --disable-background-media-suspend "
            .. "--disable-renderer-backgrounding --disable-background-timer-throttling --disable-backgrounding-occluded-windows",
    }
    if self.opts.audio then
        -- sound via Bluetooth (ktyt_audio): an unmuted copy of the launcher, ALSA -> FIFO -> GStreamer
        local AU = require("ktyt_audio")
        local dir = launcher:match("^(.*)/[^/]*$") or "."
        local src = launcher
        if launcher:match("desktop%.sh$") then -- PC test launcher: run chromium.sh the way desktop.sh does
            src = dir .. "/chromium.sh"
            env.CHROMIUM_DIR, env.CHROMIUM_DNS = dir .. "/fetch/amd64", "never"
        else
            env.CHROMIUM_DIR = dir
        end
        local l = AU.launcher(src)
        if l then
            launcher = l
            env.ALSA_CONFIG_PATH = AU.CONF
            logger.info("kt_youtube: Chromium with sound ->", AU.FIFO)
        end
    end
    local ok, err = self.cdp:start(launcher, env)
    if not ok then
        self.state = "failed"; self.stage = "cannot start Chromium: " .. tostring(err)
        self:emit("status")
        return false, err
    end
    self.state = "starting"
    self.stage = "starting Chromium (first start can take a minute)"
    self.start_t = os.time()
    self.contexts, self.embed_frame, self.session = {}, nil, nil
    self:emit("status")
    local h = self.cdp.handlers
    h["Fetch.requestPaused"] = function(p) self:serve(p) end
    h["Runtime.executionContextCreated"] = function(p, m)
        local c = p.context or {}
        local a = c.auxData or {}
        if a.isDefault and a.frameId then self.contexts[a.frameId] = { id = c.id, session = m.sessionId } end
    end
    h["Runtime.executionContextDestroyed"] = function(p)
        for k, v in pairs(self.contexts) do if v.id == p.executionContextId then self.contexts[k] = nil end end
    end
    h["Runtime.executionContextsCleared"] = function(_, m)
        if m.sessionId == self.session then self.contexts = {} end
    end
    h["Page.frameNavigated"] = function(p)
        local f = p.frame or {}
        if f.parentId and (f.url or ""):find("youtube%.com/embed") then self.embed_frame = f.id end
    end
    h["Target.attachedToTarget"] = function(p)
        -- out-of-process embed frame (site isolation): talk to it in its own session
        local ti = p.targetInfo or {}
        if ti.type == "iframe" then
            self.cdp:send("Runtime.enable", nil, nil, p.sessionId)
            self.cdp:send("Runtime.runIfWaitingForDebugger", nil, nil, p.sessionId)
            self.embed_frame = ti.targetId
        end
    end
    h["Page.screencastFrame"] = function(p)
        -- sc_rx counts every frame of this screencast, also those replaced before the player saw them
        self.sc_rx = (self.sc_rx or 0) + 1
        self.frame = { data = p.data, sid = p.sessionId, t = os.time(), meta = p.metadata, rt = ffiutil.getTimestamp(), gen = self.sc_gen }
        self:emit("frame")
    end
    h["Inspector.targetCrashed"] = function() self:died("the page crashed") end
    self.cdp:send("Target.getTargets", nil, function(res)
        self.stage = "DevTools connected"
        self:emit("status")
        local tid
        for _, t in ipairs(res and res.targetInfos or {}) do
            if t.type == "page" then tid = t.targetId; break end
        end
        if tid then self:attach(tid) else
            self.cdp:send("Target.createTarget", { url = "about:blank" }, function(r2, e2)
                if r2 then self:attach(r2.targetId) else self:fail("createTarget: " .. tostring(e2)) end
            end)
        end
    end)
    return true
end

function S:fail(msg)
    logger.err("kt_youtube:", msg)
    self.state = "failed"; self.stage = tostring(msg)
    self:emit("status")
end

-- why Chromium went away, from its exit status (sh exits 128+N when Chromium got signal N)
local function exitReason(status)
    if not status then return nil end
    local sig = bit.band(status, 0x7f)
    if sig == 9 then return "killed (probably out of memory)" end
    if sig ~= 0 then return "crashed (signal " .. sig .. ")" end
    local rc = bit.band(bit.rshift(status, 8), 0xff)
    if rc == 137 then return "killed (probably out of memory)" end
    if rc > 128 then return "crashed (signal " .. (rc - 128) .. ")" end
    return "exit code " .. rc
end
P.exitReason = exitReason

-- Kept across restarts so a crash can be read later over USB (KT.dataDir("youtube")/crash-log.txt).
function S:writeCrashReport(why)
    local path = self.opts.crash_log
    if not path then return end
    pcall(function()
        local parts = { "==== " .. os.date("%Y-%m-%d %H:%M:%S") .. "  Chromium stopped: " .. tostring(why),
            "state before: " .. tostring(self.prev_state) .. ", up " .. (os.time() - (self.start_t or os.time())) .. " s"
                .. ", MemAvailable now " .. tostring(P.memAvailableMB()) .. " MB" }
        local lf = io.open((self.tmp or "/tmp/kt-youtube-cr") .. "/chromium.log", "r")
        if lf then
            local lines = {}
            for l in lf:lines() do
                if not l:find("dbus", 1, true) then
                    lines[#lines + 1] = l
                    if #lines > 25 then table.remove(lines, 1) end
                end
            end
            lf:close()
            parts[#parts + 1] = "-- chromium.log (tail):"
            for _, l in ipairs(lines) do parts[#parts + 1] = l:sub(1, 300) end
        end
        -- the kernel's OOM-killer lines, if any (dmesg reads the kernel ring buffer; no loop)
        local dp = io.popen("dmesg 2>/dev/null | grep -i -E 'out of memory|oom|killed process' | tail -n 8")
        if dp then
            local d = dp:read("*a") or ""
            dp:close()
            if d ~= "" then parts[#parts + 1] = "-- dmesg:"; parts[#parts + 1] = d end
        end
        local old = ""
        local rf = io.open(path, "r")
        if rf then old = rf:read("*a") or ""; rf:close() end
        if #old > 48000 then old = old:sub(-24000) end
        local wf = io.open(path, "w")
        if wf then wf:write(old, table.concat(parts, "\n"), "\n\n"); wf:close() end
    end)
end

function S:died(why)
    if self.state == "dead" then return end
    -- a fast start doesn't need Chromium: it plays on (Chromium was only fetching captions)
    local fast = self.fast and not self.fast.starting
    if not fast then self:natStop(); self.nat_n = nil end
    self.prev_state = self.state
    self.state = "dead"
    -- the pipe usually closes a moment before the process is gone: wait up to 0.4 s for its status
    if self.cdp and not self.cdp.status then
        for _ = 1, 20 do
            self.cdp:reap()
            if self.cdp.reaped then break end
            ffiutil.usleep(20000)
        end
        local r = exitReason(self.cdp.status)
        if r and (why == "exited" or why == nil) then why = r end
    end
    self.stage = "Chromium stopped: " .. tostring(why)
    self.screencasting = false
    self.frame = nil
    pcall(function() self.cdp:killNow() end)
    logger.warn("kt_youtube: chromium died:", why, "MemAvailable", P.memAvailableMB())
    self:writeCrashReport(why)
    self:emit("status")
    if not fast then self:emit("died", why) end
end

function S:attach(tid)
    self.stage = "opening the player page"
    self:emit("status")
    self.cdp:send("Target.attachToTarget", { targetId = tid, flatten = true }, function(res, err)
        if not res then return self:fail("attach: " .. tostring(err)) end
        local s = res.sessionId
        self.session = s
        local c = self.cdp
        c:send("Page.enable", nil, nil, s)
        c:send("Runtime.enable", nil, nil, s)
        c:send("Target.setAutoAttach", { autoAttach = true, waitForDebuggerOnStart = false, flatten = true }, nil, s)
        c:send("Fetch.enable", { patterns = { { urlPattern = HOST .. "*" } } }, nil, s)
        if (self.opts.codec or "h264") == "h264" then
            c:send("Page.addScriptToEvaluateOnNewDocument", { source = H264_JS }, nil, s)
        end
        self:applyGeometry(self.geo or P.geometry("normal", self.opts.W or 1072, self.opts.H or 1448), true)
        if self.sc_pending then self:startScreencast(self.sc_pending, true) end
        c:send("Page.navigate", { url = HOST .. "player.html" }, function(_, e)
            if e then self:fail("navigate: " .. tostring(e)) end
        end, s)
        self.state = "loading"
        self.stage = "loading YouTube's player"
        self:emit("status")
    end)
end

function S:pageHTML()
    local direct = self.opts.direct ~= false
    local clients = {}
    local native = direct and self.opts.native and P.nativeAvailable()
    for i, n in ipairs(P.clientOrder(self.opts.codec, native)) do
        local c = P.CLIENTS[n]
        clients[i] = string.format('{"n":"%s","vd":%d,"caps":%d}', n, c.vd and 1 or 0, c.caps and 1 or 0)
    end
    local codec = self.opts.codec == "h264" and "h264" or "auto"
    local subs = {
        ["kt.sound=0;"] = "kt.sound=" .. (self.opts.audio and 1 or 0) .. ";",
        ["kt.direct=0;"] = "kt.direct=" .. (direct and 1 or 0) .. ";",
        ["kt.native=0;"] = "kt.native=" .. (native and 1 or 0) .. ";",
        ["kt.clients=[];"] = "kt.clients=[" .. table.concat(clients, ",") .. "];",
        ["kt.codec='auto';"] = "kt.codec='" .. codec .. "';",
    }
    local body = PAGE
    for k, v in pairs(subs) do
        local i, j = body:find(k, 1, true)
        if i then body = body:sub(1, i - 1) .. v .. body:sub(j + 1) end
    end
    return body
end

-- Requests of the page to HOST: the page itself, or one of the fixed YouTube endpoints it may reach
-- through us (rewritten in Chromium's network stack; the body never passes through Lua).
function S:serve(p)
    local url = p.request and p.request.url or ""
    local path = url:sub(#HOST + 1)
    local mime = require("mime")
    local function forward(params)
        params.requestId = p.requestId
        self.cdp:send("Fetch.continueRequest", params, function(_, err)
            if err then logger.warn("kt_youtube: forward failed", path:sub(1, 40), err) end
        end, self.session)
    end
    if path:match("^yti/player%?") then
        local q = query(path)
        local c = P.CLIENTS[q.c or ""]
        local id, vd = q.v or "", q.vd or ""
        if c and id:match("^[%w_%-]+$") and #id <= 20 and #vd <= 1000 and not vd:find("[^%w_%-=+/%%]") then
            local client = { clientName = c.name, clientVersion = c.version, userAgent = c.ua, hl = "en", gl = "US",
                timeZone = "UTC", utcOffsetMinutes = 0 }
            for k, v in pairs(c.client) do client[k] = v end
            if vd ~= "" then client.visitorData = vd end
            local req = rapidjson.encode({ context = { client = client }, videoId = id, contentCheckOk = true, racyCheckOk = true,
                playbackContext = { contentPlaybackContext = { html5Preference = "HTML5_PREF_WANTS" } } })
            local headers = {
                { name = "Content-Type", value = "application/json" },
                { name = "User-Agent", value = c.ua },
                { name = "X-YouTube-Client-Name", value = tostring(c.id) },
                { name = "X-YouTube-Client-Version", value = c.version },
                { name = "Origin", value = "https://www.youtube.com" },
            }
            if vd ~= "" then headers[#headers + 1] = { name = "X-Goog-Visitor-Id", value = vd } end
            return forward({ url = "https://www.youtube.com/youtubei/v1/player?prettyPrint=false", method = "POST",
                postData = mime.b64(req), headers = headers })
        end
    elseif path:match("^yt/vd") then
        -- a visitor id for the clients that need one (YouTube's service-worker data carries it)
        return forward({ url = "https://www.youtube.com/sw.js_data", headers = { { name = "User-Agent", value = WEB_UA } } })
    elseif path:match("^yt/tt%?") then
        -- caption track (WebVTT) of a track list the page got from /player
        local u = query(path).u or ""
        if u:sub(1, 38) == "https://www.youtube.com/api/timedtext?" and #u < 4000 and not u:find("[%s\"'<>]") then
            return forward({ url = u .. "&fmt=vtt", headers = { { name = "User-Agent", value = WEB_UA } } })
        end
    end
    local body, ctype = self:pageHTML(), "text/html; charset=utf-8"
    if not path:match("^player%.html") then body, ctype = "", "text/plain" end
    self.cdp:send("Fetch.fulfillRequest", {
        requestId = p.requestId, responseCode = body == "" and 404 or 200,
        responseHeaders = { { name = "Content-Type", value = ctype }, { name = "Cache-Control", value = "no-store" } },
        body = mime.b64(body),
    }, nil, self.session)
end

function S:eval(expr, cb, ctx)
    if not self.session then if cb then cb(nil, "no session") end return end
    local params = { expression = expr, returnByValue = true, awaitPromise = false }
    local session = self.session
    if ctx then params.contextId = ctx.id; session = ctx.session or self.session end
    self.cdp:send("Runtime.evaluate", params, function(res, err)
        if not cb then return end
        if err then return cb(nil, err) end
        local r = res and res.result
        if res and res.exceptionDetails then return cb(nil, (res.exceptionDetails.exception or {}).description or "JS exception") end
        cb(r and r.value)
    end, session)
end

-- Geometry: viewport = video rectangle in device pixels; Chromium scales/rotates the embed into it.
-- geo.cap (0 < cap <= 1): Chromium renders + JPEG-encodes the video at cap x the panel size and the
-- app scales the decoded frame back up (E.upscale). A 240p/360p source has fewer pixels than even a
-- half-size capture, so cap = 0.5 costs no detail and cuts Chromium's compositing, its JPEG encode and
-- our decode to a quarter.
local function capSize(geo)
    local c = geo.cap or 1
    return math.floor(geo.vw * c + 0.5), math.floor(geo.vh * c + 0.5)
end
P.capSize = capSize
function S:applyGeometry(geo, force)
    local same = self.geo and not force and self.geo.vw == geo.vw and self.geo.vh == geo.vh and self.geo.rot == geo.rot
        and self.geo.filter == geo.filter and self.geo.calsig == geo.calsig and self.geo.cap == geo.cap
    self.geo = geo
    if not self.session then
        -- (no Chromium page: a fast start playing from the PC or saved addresses still follows the new size)
        if self.nat and self.nat_size ~= self:natSizeKey() then self:natRestart() end
        return
    end
    local vw, vh = capSize(geo)
    if not same then
        self.cdp:send("Emulation.setDeviceMetricsOverride", { width = vw, height = vh, deviceScaleFactor = 1,
            mobile = false, screenWidth = vw, screenHeight = vh }, nil, self.session)
    end
    local lay
    if geo.rot == 90 or geo.rot == 270 then
        lay = { vw = vw, vh = vh, cw = geo.cw, ch = geo.ch, sx = vh / geo.cw, sy = vw / geo.ch, rot = geo.rot, filter = geo.filter, cal = geo.cal }
    else
        lay = { vw = vw, vh = vh, cw = geo.cw, ch = geo.ch, sx = vw / geo.cw, sy = vh / geo.ch, rot = 0, filter = geo.filter, cal = geo.cal }
    end
    if self.state == "ready" or self.state == "loading" then
        self:eval("window.kt && kt.layout(" .. rapidjson.encode(lay) .. ")")
    end
    self.lay = lay
    self.layout_json = rapidjson.encode(lay)
    if self.screencasting then self:startScreencast(self.sc_quality, true) end
    if self.nat and self.nat_size ~= self:natSizeKey() then self:natRestart() end
end

-- colour gains only (auto colour balance): no re-layout, no screencast restart
function S:setCal(cal)
    if self.geo then self.geo.cal = cal end
    if self.lay then self.lay.cal = cal; self.layout_json = rapidjson.encode(self.lay) end
    if self.state == "ready" or self.state == "loading" then
        self:eval("window.kt && kt.setcal && kt.setcal(" .. rapidjson.encode(cal) .. ")")
    end
end

function S:startScreencast(quality, restart)
    if self.nat then self.sc_want = quality or 70; return end -- the native engine draws the video
    -- Chromium still starting (or restarting): start it as soon as the page session exists
    if not self.session or not self.cdp then self.sc_pending = quality or 70; return end
    self.sc_pending = nil
    if self.screencasting and not restart and quality == self.sc_quality then return end
    if self.screencasting then self.cdp:send("Page.stopScreencast", nil, nil, self.session) end
    -- give back the capture slot of the frame the player still holds (see PlayerView:frameTick)
    if self.held then self:ackFrame(self.held); self.held = nil end
    self.sc_quality = quality or 70
    self.frame = nil
    -- a new screencast: Chromium starts counting its frames in flight from 0 again
    self.sc_gen, self.sc_rx, self.sc_acks, self.sc_t = (self.sc_gen or 0) + 1, 0, 0, ffiutil.getTimestamp()
    self.cdp:send("Page.startScreencast", { format = "jpeg", quality = self.sc_quality,
        maxWidth = (capSize(self.geo)), maxHeight = select(2, capSize(self.geo)), everyNthFrame = 1 }, nil, self.session)
    self.screencasting = true
end
function S:stopScreencast()
    self.sc_pending = nil
    if self.screencasting and self.session and self.cdp then self.cdp:send("Page.stopScreencast", nil, nil, self.session) end
    self.screencasting = false
    self.frame = nil
    self.held = nil
end
function S:ackFrame(f)
    if f and self.session and self.cdp then
        self.cdp:send("Page.screencastFrameAck", { sessionId = f.sid }, nil, self.session)
        if f.gen == self.sc_gen then self.sc_acks = (self.sc_acks or 0) + 1 end
    end
end

---------------------------------------------------------------------------------------------------
-- Screencast flow control (used by PlayerView:frameTick; pure, so sctest/ can drive it without
-- Chromium). Chromium 150 keeps up to 3 frames of a screencast un-acked ("in flight") and captures a
-- new one only while fewer are; an ack (of any frame of the screencast) frees one slot. The player
-- holds an un-acked frame (S.held) and acks it about one capture latency before the panel can show
-- the frame that ack asks for, so Chromium captures and encodes while the panel is still busy.
-- Frames that are never acked keep their slot for good; the slots left over are how many frames
-- Chromium may work on ahead of us (the depth).
--   "classic": the behaviour measured on the Kobo up to round 35. One ack per shown frame, sent only
--     once the held frame has been shown, checked once per poll tick. The depth is left to chance:
--     frames that happen to be replaced before they were acked are parked for good. In a PC model of
--     Chromium that gave depth 1, 2 or 3 depending on the mode and on start-up timing.
--   "early" (1 ahead) / "early2" (2 ahead): the depth is fixed (the first 2 / 1 frames of each
--     screencast are parked on purpose). The ack goes out when the frame it asks for is due on the
--     panel one capture latency from now: when Chromium is the bottleneck that is as soon as a frame
--     arrives, so the next capture + encode runs during our decode / colour / upscale / submit. The
--     ack is also checked right after a frame is shown, and the poll loop wakes when an ack falls
--     due or a frame should arrive, instead of on its 20 ms grid.
--   "auto" (default): 2 ahead while Chromium is the bottleneck (its frames arrive after the panel is
--     free: a deeper pipeline keeps Chromium busy), 1 ahead otherwise (fresher frames).
---------------------------------------------------------------------------------------------------
local Flow = {}
Flow.__index = Flow
P.ACK_MODES = { "auto", "early", "early2", "classic" }
local SLOTS = 3 -- Chromium 150: frames in flight per screencast (hard-coded before maxFramesInFlight)
function P.newFlow(mode)
    local f = setmetatable({ n_rx = 0, n_ack = 0, req = {}, late = 0.5 }, Flow)
    f:setMode(mode)
    return f
end
function Flow:setMode(mode)
    if mode ~= "classic" and mode ~= "early" and mode ~= "early2" then mode = "auto" end
    if mode == self.mode then return end
    self.mode = mode
    self.depth = (mode == "early2" or mode == "auto") and 2 or (mode == "early" and 1 or nil)
    if mode == "auto" then self.depth = (self.late or 0.5) > 0.5 and 2 or 1 end
    self.gen = nil -- recount at the next frame
end
-- how long before the panel needs a frame to ask for it: about one capture latency, from a smoothed
-- average and a slowly falling peak (Chromium's capture time spikes now and then: a keyframe, its GC)
function Flow:lead()
    return math.min(0.35, math.max((self.cap_lat or 0.1) * 1.25, (self.cap_hi or 0) * 1.1) + 0.03)
end
-- frames of this screencast received and not acked, minus the parked ones
function Flow:owed(S)
    local rx = S.sc_rx or 0
    return rx - math.min(rx, self.park or 0) - (S.sc_acks or 0)
end
-- a screencast frame f (S.frame) was seen; returns true when it is new. ready_in (optional): seconds
-- until the panel can take a frame, to tell whether Chromium or the panel is the bottleneck
function Flow:observe(S, f, ready_in, unshown)
    if not f or f == self.seen then return false end
    self.seen = f
    self.n_rx = self.n_rx + 1
    self.last_f = f
    -- capture latency: from the ack that asked for this frame (oldest outstanding one) to its arrival
    local t_ack
    if self.depth then
        t_ack = table.remove(self.req, 1)
    else
        t_ack = self.ack_t
    end
    if t_ack and f.rt then
        local lat = f.rt - t_ack
        if lat > 0 and lat < 2 then
            self.cap_lat = self.cap_lat and (self.cap_lat * 0.8 + lat * 0.2) or lat
            self.cap_hi = math.max(lat, (self.cap_hi or lat) * 0.97)
        end
    end
    self.ack_t = nil
    if self.depth and S.sc_rx then
        if f.gen ~= self.gen then self.gen = f.gen; self.park = SLOTS - self.depth; self.req = {} end
        if self.mode == "auto" and ready_in and t_ack then
            -- did the panel have to wait for this frame? (only frames we asked for count)
            local late = (ready_in <= 0 and not unshown) and 1 or 0
            self.late = self.late * 0.85 + late * 0.15
            local want = self.late > 0.6 and 2 or (self.late < 0.25 and 1 or self.depth)
            if want ~= self.depth then
                -- one more slot live: give a parked one back (acked below as owed); one fewer: park the next
                self.park = math.max(0, math.min(SLOTS - 1, self.park + (self.depth - want)))
                self.depth = want
            end
        end
        S.held = self:owed(S) >= 1 and f or nil
    else
        S.held = f
    end
    return true
end
-- Seconds until the held frame should be acked (<= 0: now), nil when there is nothing to ack yet.
-- ready_in: seconds until the panel can take a frame; iv: the mode's frame interval; unshown: a frame
-- (received or decoded) is waiting to be shown; shown: the engine's count of shown frames.
function Flow:ackIn(S, now, ready_in, iv, unshown, shown)
    local h = S.held
    if not h then return nil end
    -- never sit on a frame for long (a failed decode shows nothing, so no new shown frame would unlock it)
    local stuck = h.rt and now - h.rt > 1
    if stuck then self.acked_at = nil end
    local lead = self:lead()
    if not self.depth then
        if self.acked_at == shown then return nil end -- one ack per shown frame
        return ready_in - lead
    end
    if stuck then return 0 end
    -- the frame this ack asks for comes after the waiting one and the ones already asked for: it can be
    -- on the panel one interval after each of them at the earliest
    local k = (unshown and 1 or 0) + #self.req
    local d = ready_in + iv * k - lead
    if unshown and #self.req == 0 then
        -- and it must not arrive before the waiting one is on the panel (it would replace it unseen)
        d = math.max(d, ready_in - 0.8 * (self.cap_lat or 0.1))
    end
    return d
end
function Flow:maybeAck(S, now, ready_in, iv, unshown, shown, playing)
    local d = self:ackIn(S, now, ready_in, iv, unshown, shown)
    if not d then
        -- starved: the last frame was parked, nothing is owed, and no frame came for a long time although
        -- the video plays. Chromium may still count frames of ours from before (if it ever kept its count
        -- across startScreencast): give one slot back instead of waiting forever. (A still picture after
        -- an ack is different: Chromium has a free slot and sends when the picture changes.)
        local lf = self.last_f
        local fresh = lf and lf.gen == S.sc_gen
        if self.depth and playing and lf and not S.held and #self.req == 0 and (fresh and (self.park or 0) > 0
            and now - (lf.rt or now) > 1.5 or not fresh and (S.sc_rx or 0) == 0 and now - (S.sc_t or now) > 1.5) then
            -- (no frame at all since a new screencast started: the ack carries an older frame's number;
            -- a Chromium that started counting from 0 ignores it)
            if fresh then self.park = self.park - 1 else S.sc_t = now end
            S:ackFrame(lf)
            self.req[#self.req + 1] = now
            self.n_ack = self.n_ack + 1
        end
        return false
    end
    if d > 0 then return false end
    S:ackFrame(S.held)
    self.acked_at = shown
    self.ack_t = now
    self.n_ack = self.n_ack + 1
    if self.depth and S.sc_rx then
        self.req[#self.req + 1] = now
        if self:owed(S) < 1 then S.held = nil end
    else
        S.held = nil
    end
    return true
end
-- early modes: seconds until the oldest frame asked for should arrive (poll more often from then on)
function Flow:arrivalIn(now)
    local t = self.depth and self.req[1]
    if not t then return nil end
    local lat = self.cap_lat or 0.1
    -- nothing coming (paused video: Chromium has no new picture to capture): back to the normal tick
    if now - t > 2 * lat + 0.1 then return nil end
    return t + 0.7 * lat - now
end
-- the number of frames Chromium may work on ahead of us (nil: left to chance, classic)
function Flow:ahead() return self.depth end

---------------------------------------------------------------------------------------------------
-- Native engine (Settings -> Engine -> Native). The page still asks YouTube for the stream addresses
-- (YouTube answers them only to a real browser), then publishes them as status.nat instead of playing
-- them; the Kobo's own player (kt_video's ktvdec) downloads, decodes and paces the stream and hands
-- the picture over shared memory: no <video>, no screencast, no JPEG. Any failure (stream refused,
-- engine missing or stopped) gives the video back to Chromium's <video> (kt.natFail).
---------------------------------------------------------------------------------------------------
function P.nativeEngine()
    local ok, V = pcall(require, "ktvideo")
    if ok and V and V.available() then return V end
    return nil
end
function P.nativeAvailable() return P.nativeEngine() ~= nil end

-- picture format of the native engine: "y8" for the grey modes, else 32-bit in the framebuffer's order.
-- pre (Settings > "Dither on the Kobo's CPU", see ktyt_eink E.preDitherFmt): { fmt = "y8d" | "y8d16",
-- curve = { A, D } } makes ktvdec dither the grey picture itself, at the video rectangle's full size
-- (no upscale here), with the mode's brightness / contrast v' = A v + D applied before the dither.
P.PRE_FMT = { y8d = true, y8d16 = true, y1 = true }
local function curveKey(c) return c and string.format("%.4f,%.4f", c[1], c[2]) or "" end
function S:setNativeLook(grey, pre)
    local Screen = require("device").screen
    local fmt = grey and "y8" or ((Screen.isBGRFrameBuffer and Screen:isBGRFrameBuffer()) and "bgrx" or "rgbx")
    local curve = nil
    if type(pre) == "table" and P.PRE_FMT[pre.fmt or ""] then
        fmt = pre.fmt
        if type(pre.curve) == "table" and tonumber(pre.curve[1]) and tonumber(pre.curve[2]) then
            curve = { tonumber(pre.curve[1]), tonumber(pre.curve[2]) }
        end
    end
    if fmt ~= self.nat_fmt or curveKey(curve) ~= curveKey(self.nat_curve) then
        self.nat_fmt, self.nat_curve = fmt, curve
        if self.nat then self:natRestart() end
    end
end
-- true when the native engine's frames are dithered by ktvdec (sent to the panel with its dither off)
function S:natPredithered() return P.PRE_FMT[self.nat_fmt or ""] == true end
-- ktvdec's picture size: the capture size (scaled up here), or the full video rectangle for pre-dithered
-- frames (a dither pattern can't be scaled)
function S:natSize()
    if self:natPredithered() then return self.geo.vw, self.geo.vh end
    return capSize(self.geo)
end
function S:natSizeKey()
    local vw, vh = self:natSize()
    return vw .. "x" .. vh .. ":" .. (self.geo.rot or 0)
end

function S:natStart(N, at)
    local V = P.nativeEngine()
    self:natStop()
    self.nat_seek, self.nat_keep = nil, nil
    if not V then return self:natFailed("engine missing", at) end
    -- (the PC transcodes at the capture size either way: ktvdec's own scaler makes the full size of
    -- pre-dithered frames, cheaper than decoding 4x the pixels)
    local vw, vh = capSize(self.geo)
    local ow, oh = self:natSize()
    local AU = self.opts.audio and N.a ~= "" and require("ktyt_audio")
    local settings = self.opts.store
    local delay = settings and (settings:get("av_delay_ms", 200) or 200) / 1000 or 0.2
    local src, off = N, 0
    -- the PC bridge (Settings > PC transcode): the PC's yt-dlp + ffmpeg make the video at exactly this size.
    -- A transcode from the middle starts its picture at `start` (ktvdec counts from 0 there: offset below).
    -- A restart of the same video (seek, new size) names the PC session it takes over (`replaces`): the PC
    -- stops that transcode at once. Captions on: the PC fetches the caption track next to the transcode.
    local prev = self.nat_src
    local rep = prev and prev.via == "bridge" and prev.sid and self.nat_N and self.nat_N.id == N.id and prev.sid or nil
    local want_bridge = N.bridge_only or (self:setting("yt_pc_transcode", false) and not self.nobridge[N.id or ""])
    if want_bridge and N.id then
        local b, why = self:bridgeOpen(N.id, vw, vh, at or 0, AU and true or false,
            { replaces = rep, cc = self.cc and P.CC_LANG or nil })
        if b then src, off = b, b.start or 0
        elseif N.bridge_only then
            self:bridgeStop() -- (the old session was not taken over: the PC stops it)
            return self:natFailed("PC bridge: " .. tostring(why), at)
        end
    end
    -- an old session that the new start did not take over: the PC stops it
    if prev and prev.via == "bridge" and self.nat_src == prev and not (rep and src.via == "bridge") then self:bridgeStop() end
    if src == N then
        -- [ktyt_cache hook] the download-ahead cache, when switched on (else nil). The bridge is asked above
        -- (here only the store without yt_pc_transcode, so it is not asked twice).
        local okc, Cache = pcall(require, "ktyt_cache")
        local okf, alt = false, nil
        local store = settings and { get = function(_, k, d)
            if k == "yt_pc_transcode" then return false end
            return settings:get(k, d)
        end } or nil
        if okc then okf, alt = pcall(Cache.forNative, N, { store = store, w = vw, h = vh, at = at, ua = WEB_UA,
            ca = V.caFile and V.caFile() or nil }) end
        if okf and type(alt) == "table" then src = alt end
        -- [/ktyt_cache hook]
    end
    if src ~= N then logger.info("kt_youtube native: via", src.via, (src.u or ""):sub(1, 60)) end
    self.nat_src, self.nat_off = src, off -- (before ktvdec starts: a failure below stops this bridge session)
    local h, err = V.start{
        url = src.u, audio = AU and src.a ~= "" and src.a or nil, pcm = AU and AU.FIFO or nil,
        start = math.max(0, (at or 0) - off), w = ow, h = oh, fmt = self.nat_fmt or "bgrx", rot = self.geo.rot or 0,
        curve = self:natPredithered() and self.nat_curve or nil,
        conv = self:natPredithered() and "ktv" or nil, -- (swscale otherwise, as before round 36)
        ua = WEB_UA, alat = 0.45 + delay, vol = self.vol or 100, timeout = 20,
        fps = 15, -- the panel shows ~8 a second: converting all 30 only takes CPU from the player
    }
    if not h then return self:natFailed(err, at) end
    logger.info(string.format("kt_youtube native: itag %s %s %dx%d -> %dx%d rot %d at %.1f%s %s", tostring(N.itag),
        tostring(N.m), N.w or 0, N.h or 0, ow, oh, self.geo.rot or 0, at or 0, AU and " +sound" or "", self.nat_fmt or "bgrx"))
    self.nat, self.nat_N, self.nat_pos, self.nat_t0 = h, N, at or 0, os.time()
    self.nat_src, self.nat_off = src, off
    self.nat_size = self:natSizeKey()
    -- the screencast only costs CPU now; remembered for a fallback
    if self.screencasting then
        self.sc_want = self.sc_quality
        self:stopScreencast()
    end
    return true
end

-- the native engine could not play N: a fast start goes the normal way (Chromium), else the page plays it
function S:natFailed(why, at)
    logger.warn("kt_youtube native:", tostring(why))
    local f = self.fast
    if f then
        if f.starting then f.failed = tostring(why) else self:fastFail(why, at) end
        return false
    end
    self:bridgeStop()
    self:eval(string.format("kt.natFail(%q, %.2f)", tostring(why), at or 0))
    return false
end

---------------------------------------------------------------------------------------------------
-- Fast start for the Native engine: ktvdec starts without waiting for Chromium.
--  * PC transcode (Settings > "PC transcode", key yt_pc_transcode): the PC bridge (tools/cc-bridge.py,
--    /api/yt/*) runs yt-dlp + ffmpeg itself and needs only the video id: no Chromium at all.
--  * Saved stream addresses: the addresses Chromium found for a video are kept (ktyt_streams' cache, saved
--    in addr-cache.json) until 2 min before YouTube's expire= (~6 h). Playing that video again with the
--    same quality / codec / sound choice starts ktvdec from them at once.
-- Chromium stays the fallback: any failure (bridge off or refusing, ktvdec error, addresses refused, a
-- quality the cache doesn't have, a stalled stream) hands the video to the normal path at the same place
-- and starts Chromium if it isn't running. While a fast start plays, Chromium (when it runs) does not load
-- the video; it is started late, only for captions (captions on and none saved for the video), once the
-- video plays.
---------------------------------------------------------------------------------------------------
-- Settings > "Download-ahead storage" (yt_cache_mb, read by ktyt_cache; default 2048)
P.CACHE_SIZES = { 500, 1000, 2048, 4096 }
function P.cacheSizeName(mb)
    mb = tonumber(mb) or 2048
    if mb >= 1000 then
        local g = mb / 1024
        if mb % 1000 == 0 then g = mb / 1000 end
        return (g == math.floor(g) and string.format("%d GB", g) or string.format("%.1f GB", g))
    end
    return string.format("%d MB", mb)
end
P.ADDR_MAX = 16   -- videos (x quality choices) whose addresses are kept
P.CUES_MAX = 8    -- videos whose captions are kept with them
P.CUES_LEN = 4000 -- cues per video at most
local ST_ -- ktyt_streams (false: not there)
local function streams()
    if ST_ == nil then local ok, m = pcall(require, "ktyt_streams"); ST_ = ok and m or false end
    return ST_ or nil
end
-- what of N is kept (the page's kt.N shape)
local NKEYS = { "id", "u", "a", "itag", "m", "h", "w", "fps", "client" }
local function safeUrl(u) return type(u) == "string" and u:match("^https://[%w%.%-]+/") and not u:find("[%s'\"`\\]") and #u < 4000 end
P.safeUrl = safeUrl

-- the saved form: { v = 1, list = { { N = {...}, k = "small|auto|s", e = expire }... }, cues = { { id, c }... } }
function P.addrDump(c, cues, now)
    local out = { v = 1, list = {}, cues = {} }
    for _, e in ipairs(c and c.list or {}) do
        if e.e - 120 > now then
            local n = {}
            for _, k in ipairs(NKEYS) do n[k] = e.N[k] end
            out.list[#out.list + 1] = { N = n, k = e.k, e = e.e }
        end
    end
    for i, x in ipairs(cues or {}) do if i <= P.CUES_MAX then out.cues[#out.cues + 1] = { id = x.id, c = x.c } end end
    return out
end
function P.addrLoad(c, cues, t, now)
    if type(t) ~= "table" or t.v ~= 1 then return end
    for _, e in ipairs(type(t.list) == "table" and t.list or {}) do
        local n = type(e) == "table" and e.N
        if type(n) == "table" and type(e.k) == "string" and type(e.e) == "number" and e.e - 120 > now
            and type(n.id) == "string" and n.id:match("^[%w_%-]+$") and safeUrl(n.u) then
            if type(n.a) ~= "string" or (n.a ~= "" and not safeUrl(n.a)) then n.a = "" end
            if #c.list < c.max then c.list[#c.list + 1] = { N = n, k = e.k, e = e.e } end
        end
    end
    for _, x in ipairs(type(t.cues) == "table" and t.cues or {}) do
        if type(x) == "table" and type(x.id) == "string" and type(x.c) == "table" and #cues < P.CUES_MAX then
            cues[#cues + 1] = { id = x.id, c = x.c }
        end
    end
end
-- captions of a video, newest first, at most P.CUES_MAX videos
function P.cuesPut(cues, id, c)
    if type(c) ~= "table" or #c == 0 then return end
    for i = #cues, 1, -1 do if cues[i].id == id then table.remove(cues, i) end end
    if #c > P.CUES_LEN then local t = {}; for i = 1, P.CUES_LEN do t[i] = c[i] end; c = t end
    table.insert(cues, 1, { id = id, c = c })
    while #cues > P.CUES_MAX do table.remove(cues) end
end

function S:setting(k, d)
    local s = self.opts.store
    if s then local v = s:get(k, d); if v ~= nil then return v end end
    return d
end
-- (without the Chromium bundle the Native engine's fast start is the only way to play, whatever the
-- Engine setting says)
function S:fastEnabled()
    return (self.opts.native or self.state == "missing") and self.opts.direct ~= false and P.nativeAvailable()
end
-- can video `id` start without Chromium (PC bridge, or saved addresses)? -> true, how | false, why not
function S:canPlayWithoutChromium(id)
    if not P.nativeAvailable() then return false, "the Native video engine (kt_video) is not installed" end
    if self.opts.direct == false then return false, "Settings > Streams is set to the YouTube embed" end
    local c = self:addrCache()
    if c and type(id) == "string" and not self.nofast[id] and c:get(id, self:addrOpts(), os.time()) then return true, "cache" end
    if not self:setting("yt_pc_transcode", false) then return false, "PC transcode (Native) is off" end
    if not self:bridgeConf() then return false, "the PC bridge is not set up (run tools/cc-bridge.py --kobo on the PC)" end
    if type(id) == "string" and (self.nofast[id] or self.nobridge[id]) then return false, "the PC could not play this video" end
    local okc, Cache = pcall(require, "ktyt_cache")
    local down = math.max(P.bridge_down_until or 0, okc and type(Cache) == "table" and tonumber(Cache.bridge_down_until) or 0)
    if os.time() < down then return false, "the PC did not answer a moment ago" end
    return true, "bridge"
end
-- the choices that decide which stream the page picks (kt.q, kt.codec, kt.sound)
function S:addrOpts(q)
    return { q = q or self.quality or "small", codec = self.opts.codec == "h264" and "h264" or "auto",
             sound = self.opts.audio and true or false }
end
function S:addrCache()
    if self.acache ~= nil then return self.acache or nil end
    local M = streams()
    if not M then self.acache = false; return nil end
    local c = M.cache(P.ADDR_MAX)
    self.acache, self.acues = c, {}
    local path = self.opts.addr_cache
    local f = path and io.open(path, "r")
    if f then
        local s = f:read("*a")
        f:close()
        local ok, t = pcall(rapidjson.decode, s or "")
        if ok then pcall(P.addrLoad, c, self.acues, t, os.time()) end
    end
    return c
end
function S:addrSave()
    local path = self.opts.addr_cache
    if not self.acache or not path then return end
    local ok, s = pcall(rapidjson.encode, P.addrDump(self.acache, self.acues, os.time()))
    if not ok or type(s) ~= "string" then return end
    local f = io.open(path .. ".tmp", "w")
    if not f then return end
    f:write(s)
    f:close()
    os.rename(path .. ".tmp", path)
end
-- the page found N for this video (st.q: the quality the page picked it for)
function S:addrRemember(N, q)
    local c = self:addrCache()
    local M = streams()
    if not c or not M or type(N.id) ~= "string" or not safeUrl(N.u) then return end
    local n = {}
    for _, k in ipairs(NKEYS) do if type(N[k]) ~= "userdata" then n[k] = N[k] end end
    if type(n.a) ~= "string" or (n.a ~= "" and not safeUrl(n.a)) then n.a = "" end
    local ev, ea = M.urlInfo(n.u).expire, n.a ~= "" and M.urlInfo(n.a).expire or nil
    if not ev then return end
    n.expire_at = ea and math.min(ev, ea) or ev
    c:put(n, self:addrOpts(q))
    self:addrSave()
end
function S:addrDrop(id)
    local c = self:addrCache()
    if c then c:drop(id); self:addrSave() end
end
function S:cuesFor(id)
    self:addrCache()
    for _, x in ipairs(self.acues or {}) do if x.id == id then return x.c end end
    return nil
end

-- HTTP for the bridge (socket.http; tests pass opts.http): -> code, body
function P.http(url, method, headers, body, timeout)
    local okh, http = pcall(require, "socket.http")
    local okl, ltn12 = pcall(require, "ltn12")
    if not (okh and okl) then return nil, "no socket.http" end
    local h = {}
    for k, v in pairs(headers or {}) do h[k] = v end
    if body then h["Content-Length"] = tostring(#body) end
    local out = {}
    local old = http.TIMEOUT
    http.TIMEOUT = timeout or 2
    local ok, r, code = pcall(http.request, { url = url, method = method or "GET", headers = h,
        sink = ltn12.sink.table(out), source = body and ltn12.source.string(body) or nil })
    http.TIMEOUT = old
    if not ok or not r then return nil, tostring(code or r) end
    return code, table.concat(out)
end
P.bridge_down_until = 0
-- A plain-http request that never blocks the frame loop (the PC bridge's caption track and status, asked
-- while a video plays): P.httpAsync(url, method, headers, body, timeout) -> req; req:poll() -> false (not
-- yet) | true, code (nil when it failed), body (or why); req:close() drops it. Non-blocking socket through
-- the FFI, under names of its own (KOReader's posix_h declares poll / connect with other struct types);
-- each poll does what the socket allows without waiting. A host name (not an IPv4 address) is looked up
-- with getaddrinfo, which waits for the resolver (the bridge's host is normally an address).
local NB = nil -- the FFI functions, false when they can't be declared
local function nbLib()
    if NB ~= nil then return NB end
    NB = false
    local ok = pcall(ffi.cdef, [[
struct ktyt_nb_pollfd { int fd; short events; short revents; };
struct ktyt_nb_sin { uint16_t family; uint16_t port; uint32_t addr; uint8_t zero[8]; };
struct ktyt_nb_ai { int flags; int family; int socktype; int protocol; unsigned int addrlen;
                    struct ktyt_nb_sin *addr; char *canonname; struct ktyt_nb_ai *next; };
int ktyt_nb_socket(int, int, int) __asm__("socket");
int ktyt_nb_connect(int, const void *, unsigned int) __asm__("connect");
int ktyt_nb_fcntl(int, int, ...) __asm__("fcntl");
int ktyt_nb_poll(struct ktyt_nb_pollfd *, unsigned long, int) __asm__("poll");
long ktyt_nb_recv(int, void *, size_t, int) __asm__("recv");
long ktyt_nb_send(int, const void *, size_t, int) __asm__("send");
int ktyt_nb_close(int) __asm__("close");
int ktyt_nb_getsockopt(int, int, int, void *, unsigned int *) __asm__("getsockopt");
int ktyt_nb_inet_pton(int, const char *, void *) __asm__("inet_pton");
int ktyt_nb_getaddrinfo(const char *, const char *, const struct ktyt_nb_ai *, struct ktyt_nb_ai **) __asm__("getaddrinfo");
void ktyt_nb_freeaddrinfo(struct ktyt_nb_ai *) __asm__("freeaddrinfo");
uint16_t ktyt_nb_htons(uint16_t) __asm__("htons");
]])
    if ok then NB = { pfd = ffi.new("struct ktyt_nb_pollfd[1]"), buf = ffi.new("uint8_t[?]", 65536) } end
    return NB
end
local NB_EAGAIN, NB_EINTR, NB_EINPROGRESS = 11, 4, 115
local NB_POLLOUT = 4
local bit = require("bit")
P.HTTP_ASYNC_MAX = 4 * 1024 * 1024 -- (a caption track is a few hundred KB at most)

-- the answer of an HTTP/1.0 request (read to the end) -> code, body | nil, why
function P.httpParse(raw)
    local head, rest = raw:match("^(.-)\r\n\r\n(.*)$")
    local code = head and tonumber(head:match("^HTTP/%d%.%d (%d%d%d)"))
    if not code then return nil, "bad answer" end
    local hl = "\n" .. head:lower()
    if hl:find("\ntransfer%-encoding:%s*chunked") then
        local out, i = {}, 1
        while true do
            local sz, j = rest:match("^(%x+)[^\r\n]*\r\n()", i)
            sz = sz and tonumber(sz, 16)
            if not sz or sz == 0 then break end
            out[#out + 1] = rest:sub(j, j + sz - 1)
            i = j + sz + 2
        end
        rest = table.concat(out)
    else
        local cl = tonumber(hl:match("\ncontent%-length:%s*(%d+)"))
        if cl then
            if #rest < cl then return nil, "cut answer" end
            rest = rest:sub(1, cl)
        end
    end
    return code, rest
end

local function nbAddr(host, port)
    local sa = ffi.new("struct ktyt_nb_sin")
    sa.family, sa.port = 2, C.ktyt_nb_htons(port)
    if C.ktyt_nb_inet_pton(2, host, ffi.cast("void *", ffi.cast("uint8_t *", sa) + 4)) == 1 then return sa end
    local hints = ffi.new("struct ktyt_nb_ai")
    hints.family, hints.socktype = 2, 1
    local res = ffi.new("struct ktyt_nb_ai *[1]")
    if C.ktyt_nb_getaddrinfo(host, nil, hints, res) ~= 0 or res[0] == nil or res[0].addr == nil then return nil end
    sa.addr = res[0].addr.addr
    C.ktyt_nb_freeaddrinfo(res[0])
    return sa
end

-- requests with a socket open: one that nobody polls any more is closed once its time is up (P.httpReap)
P.http_open = {}
function P.httpReap()
    local t = ffiutil.getTimestamp()
    for req in pairs(P.http_open) do if t > req.t_end then req:close() end end
end
function P.httpAsync(url, method, headers, body, timeout)
    local clock = ffiutil.getTimestamp
    P.httpReap()
    local req = { t_end = clock() + (timeout or 2), buf = {}, n = 0, i = 1 }
    local function finish(code, b)
        if req.fd then C.ktyt_nb_close(req.fd); req.fd = nil end
        P.http_open[req] = nil
        req.res = { code, b }
        return true, code, b
    end
    function req:close()
        if self.fd then C.ktyt_nb_close(self.fd); self.fd = nil end
        P.http_open[self] = nil
        self.res = self.res or { nil, "closed" }
    end
    local L = nbLib()
    local host, port, path = tostring(url):match("^http://([%w%.%-]+):(%d+)(/[^%s]*)$")
    if not host then host, path = tostring(url):match("^http://([%w%.%-]+)(/[^%s]*)$"); port = "80" end
    port = tonumber(port)
    if not L then finish(nil, "no sockets")
    elseif not host or not port or port < 1 or port > 65535 then finish(nil, "bad address")
    else
        local sa = nbAddr(host, port)
        local fd = sa and C.ktyt_nb_socket(2, 1, 0) or -1
        if not sa then finish(nil, "dns: " .. host)
        elseif fd < 0 then finish(nil, "socket")
        else
            req.fd = fd
            P.http_open[req] = true
            local fl = C.ktyt_nb_fcntl(fd, 3, 0) -- F_GETFL
            C.ktyt_nb_fcntl(fd, 4, ffi.new("int", bit.bor(fl, 2048))) -- F_SETFL O_NONBLOCK
            if C.ktyt_nb_connect(fd, sa, ffi.sizeof(sa)) ~= 0 and ffi.errno() ~= NB_EINPROGRESS then
                finish(nil, "connect")
            else
                local h = { (method or "GET") .. " " .. path .. " HTTP/1.0", "Host: " .. host .. ":" .. port,
                    "Connection: close" }
                for k, v in pairs(headers or {}) do h[#h + 1] = tostring(k) .. ": " .. tostring(v):gsub("[\r\n]", "") end
                if body then h[#h + 1] = "Content-Length: " .. #body end
                req.out = table.concat(h, "\r\n") .. "\r\n\r\n" .. (body or "")
                req.st = "connect"
            end
        end
    end
    -- one step without waiting; past its time (and nothing complete read) it ends as "timeout"
    local step
    function req:poll()
        if self.res then return true, self.res[1], self.res[2] end
        local done, code, b = step(self)
        if done then return done, code, b end
        if clock() > self.t_end then return finish(nil, "timeout") end
        return false
    end
    step = function(self)
        local fd = self.fd
        if self.st == "connect" then
            local p = L.pfd
            p[0].fd, p[0].events, p[0].revents = fd, NB_POLLOUT, 0
            if C.ktyt_nb_poll(p, 1, 0) <= 0 then return false end
            local e, len = ffi.new("int[1]"), ffi.new("unsigned int[1]", 4)
            C.ktyt_nb_getsockopt(fd, 1, 4, e, len) -- SOL_SOCKET SO_ERROR
            if e[0] ~= 0 then return finish(nil, "connect") end
            self.st = "send"
        end
        if self.st == "send" then
            local s = self.out
            local r = C.ktyt_nb_send(fd, ffi.cast("const char *", s) + (self.i - 1), #s - self.i + 1, 0x4000) -- MSG_NOSIGNAL
            if r < 0 then
                local e = ffi.errno()
                if e == NB_EAGAIN or e == NB_EINTR then return false end
                return finish(nil, "send")
            end
            self.i = self.i + tonumber(r)
            if self.i <= #s then return false end
            self.st = "recv"
        end
        for _ = 1, 64 do -- (at most 4 MB in one poll)
            local r = C.ktyt_nb_recv(fd, L.buf, 65536, 0)
            if r > 0 then
                self.buf[#self.buf + 1] = ffi.string(L.buf, r)
                self.n = self.n + tonumber(r)
                if self.n > P.HTTP_ASYNC_MAX then return finish(nil, "answer too big") end
            elseif r == 0 then
                return finish(P.httpParse(table.concat(self.buf)))
            else
                local e = ffi.errno()
                if e == NB_EAGAIN or e == NB_EINTR then break end
                return finish(nil, "recv")
            end
        end
        -- the whole body is there (Content-Length) even if the PC keeps the connection open
        if #self.buf > 0 then
            local raw = table.concat(self.buf)
            self.buf = { raw }
            local head = raw:match("^(.-)\r\n\r\n")
            local cl = head and tonumber(("\n" .. head:lower()):match("\ncontent%-length:%s*(%d+)"))
            if cl and #raw - #head - 4 >= cl then return finish(P.httpParse(raw)) end
        end
        return false
    end
    return req
end

-- bridge settings: opts.bridge, else ktyt_cache's (ccremote's settings / bridge.txt)
function S:bridgeConf()
    local b = self.opts.bridge
    if b == nil then
        local okc, Cache = pcall(require, "ktyt_cache")
        b = okc and Cache.bridgeConfig and Cache.bridgeConfig() or nil
    end
    if type(b) ~= "table" or type(b.host) ~= "string" or not b.host:match("^[%w%.%-:%[%]]+$") or type(b.token) ~= "string"
        or b.token == "" then return nil end
    return b
end
-- ask the bridge for video `id` at w x h from `at`: { u, a, via = "bridge", start, growing, dur, sid, cc } or nil, why
--  o.replaces: the sid of the session this one takes over (same video: a seek / restart); o.cc: caption language
P.CC_LANG = "en" -- (the page asks YouTube for English captions too)
local function sidOk(x) return type(x) == "string" and #x >= 16 and #x <= 64 and x:match("^[%w_%-]+$") ~= nil end
local function langOk(l) return type(l) == "string" and #l <= 12 and (l:match("^%a%a%a?$") or l:match("^%a%a%a?%-%w+$")) ~= nil end
function S:bridgeOpen(id, w, h, at, sound, o)
    o = o or {}
    local b = self:bridgeConf()
    if not b then return nil, "not set up (run cc-bridge.py --kobo)" end
    local now = os.time()
    local okc, Cache = pcall(require, "ktyt_cache")
    if now < P.bridge_down_until or (okc and type(Cache) == "table" and now < (Cache.bridge_down_until or 0)) then
        return nil, "the PC did not answer a moment ago"
    end
    local req = { id = id, w = w, h = h, fps = 10, t = math.floor((at or 0) * 10) / 10, sound = sound and 1 or 0, wait = 0 }
    if sidOk(o.replaces) then req.replaces = o.replaces end
    if langOk(o.cc) then req.cc = o.cc end
    local body = rapidjson.encode(req)
    local base = string.format("http://%s:%d", b.host, tonumber(b.port) or 8765)
    local code, text = (self.opts.http or P.http)(base .. "/api/yt/start", "POST",
        { ["Content-Type"] = "application/json", ["Authorization"] = "Bearer " .. b.token }, body, 2)
    if type(code) ~= "number" then P.bridge_down_until = now + 60; return nil, "the PC does not answer" end
    local ok, r = pcall(rapidjson.decode, text or "")
    if not ok or type(r) ~= "table" then return nil, "HTTP " .. code end
    if code ~= 200 or r.state == "error" then return nil, (type(r.error) == "string" and r.error or ("HTTP " .. code)) end
    local pat = "^/api/yt/s/[%w_%-]+/"
    if type(r.video) ~= "string" or not r.video:match(pat .. "v%.mp4$") then return nil, "bad answer" end
    local a = sound and type(r.audio) == "string" and r.audio:match(pat .. "a%.m4a$") and (base .. r.audio) or ""
    local cc = type(r.cc) == "string" and r.cc:match(pat .. "cc%.vtt$") and r.cc or nil
    return { u = base .. r.video, a = a, via = "bridge", start = tonumber(r.start) or 0, growing = r.state ~= "done",
             dur = tonumber(r.duration), sid = sidOk(r.sid) and r.sid or nil, base = base, token = b.token, cc = cc }
end
-- the video playing from the bridge is closed / replaced by another: the PC stops working on it (ffmpeg,
-- yt-dlp). Not in natStop: natStart stops ktvdec before every restart, and a restart names the old session
-- in `replaces` instead.
function S:bridgeStop()
    local src = self.nat_src
    if not src or src.via ~= "bridge" then return false end
    self.nat_src = nil
    if src.dur_req then src.dur_req:close(); src.dur_req = nil end
    if not sidOk(src.sid) or src.stopped then return false end
    src.stopped = true
    local okc, Cache = pcall(require, "ktyt_cache")
    if not okc or type(Cache) ~= "table" or type(Cache.stopBridge) ~= "function" then return false end
    local now = os.time()
    if now < P.bridge_down_until or now < (tonumber(Cache.bridge_down_until) or 0) then return false end
    local ok, r = pcall(Cache.stopBridge, src, { http = self.opts.http or P.http, json = rapidjson })
    logger.info("kt_youtube: bridge session stopped:", ok and tostring(r) or "error")
    return ok and r == true
end
-- the player closes the video (Chromium may stay up): ktvdec and the PC's work on it stop
function S:natClose()
    self:fastDrop(self.fast)
    self:natStop(); self.nat_n, self.fast, self.nat_seek = nil, nil, nil
    self:bridgeStop()
end
-- the video's length from the bridge (known once yt-dlp has answered; asked once, while it plays)
-- (without waiting: the answer is picked up by a later status, a second on)
function S:bridgeDuration(src)
    if src.dur or not src.sid then return src.dur end
    if not src.dur_asked then
        src.dur_asked = true
        src.dur_req = self:httpAsync(src.base .. "/api/yt/status?sid=" .. src.sid, "GET",
            { ["Authorization"] = "Bearer " .. src.token }, nil, 2)
    end
    local req = src.dur_req
    if not req then return nil end
    local done, code, text = req:poll()
    if not done then return nil end
    src.dur_req = nil
    if code == 200 then
        local ok, r = pcall(rapidjson.decode, text or "")
        if ok and type(r) == "table" then src.dur = tonumber(r.duration) end
    end
    return src.dur
end
-- a request to the bridge that the frame loop doesn't wait for (P.httpAsync); tests: opts.http_async (the
-- same kind of req), or opts.http (answered at once, as before)
function S:httpAsync(url, method, headers, body, timeout)
    if self.opts.http_async then return self.opts.http_async(url, method, headers, body, timeout) end
    if self.opts.http then
        local code, b = self.opts.http(url, method, headers, body, timeout)
        return { poll = function() return true, code, b end, close = function() end }
    end
    return P.httpAsync(url, method, headers, body, timeout)
end

-- S:load's first try: true when ktvdec started without Chromium
function S:fastStart(id, at)
    if not self:fastEnabled() or not self.geo or self.nofast[id] then return false end
    local tries = {}
    if self:setting("yt_pc_transcode", false) and not self.nobridge[id] then tries[#tries + 1] = "bridge" end
    tries[#tries + 1] = "cache"
    for _, via in ipairs(tries) do
        local N
        if via == "bridge" then N = { id = id, a = self.opts.audio and "sound" or "", bridge_only = true, m = "PC transcode" }
        else local c = self:addrCache(); N = c and c:get(id, self:addrOpts(), os.time()) end
        if N then
            self.fast = { via = via, id = id, at = at, starting = true, t0 = os.time() }
            local ok = self:natStart(N, at)
            if ok and self.nat then
                self.fast.starting = nil
                self.nat_n = "fast"
                self.cues = self:cuesFor(id)
                logger.info("kt_youtube: fast start (" .. via .. ") for", id, "at", at)
                return true
            end
            logger.info("kt_youtube: fast start (" .. via .. ") not possible:", tostring(self.fast.failed))
            self.fast_why = self.fast.failed
            self.fast = nil
        end
    end
    self:bridgeStop() -- (a session started for a try that failed)
    return false
end

-- a fast start broke: the normal way (Chromium) from where it was
-- a fast start ends: its request in flight (captions) is dropped
function S:fastDrop(f)
    if f and f.bridge_cc_req then f.bridge_cc_req:close(); f.bridge_cc_req = nil end
end
function S:fastFail(why, at, keep)
    local f = self.fast
    self:fastDrop(f)
    self.fast = nil
    self:natStop(); self.nat_n, self.nat_seek = nil, nil
    self:bridgeStop()
    if not f then return end
    at = at or self.nat_pos or f.at or 0
    logger.warn("kt_youtube: fast start (" .. f.via .. ") failed:", tostring(why), "-> Chromium from", at)
    self.fast_why = tostring(why)
    if keep then self.nofast[f.id] = true else self:fastForget(f) end
    self.fast_fallbacks = (self.fast_fallbacks or 0) + 1
    self.want = { id = f.id, start = at }
    self.status = { s = -1 }
    self.gen = (self.gen or 0) + 1
    if self.state == "ready" then self:eval(string.format("kt.load(%q, %d)", f.id, math.floor(at)))
    else self:needChromium() end
    self:emit("status")
end
-- this video goes the normal way from now on (this session); its saved addresses are dropped
function S:fastForget(f)
    self.nofast[f.id] = true
    if f.via == "cache" then self:addrDrop(f.id) end
    if f.via == "bridge" then self.nobridge[f.id] = true end
end
function S:needChromium()
    if self.state == "off" or self.state == "dead" or self.state == "failed" then self:start() end
end

-- the status the player gets while a fast start plays (the page has nothing to say about it)
function S:fastTick()
    local f = self.fast
    if not f or f.starting or not self.nat then return end
    -- the bridge's caption track in flight: looked at on every poll (it costs nothing while nothing came)
    if f.bridge_cc_req and self.cc and not self.cues then self:bridgeCaps(f) end
    local t = os.time()
    if self.fast_t == t then return end
    self.fast_t = t
    local st = self:natStatus({ api = 1, ready = 1, m = "n", id = f.id, e = 0 })
    if self.fast ~= f then return end -- it failed over to Chromium
    self.status = st
    self:emit("tick", st)
    if st.s == 1 then
        -- captions: saved ones, else Chromium (started now if needed) fetches the track only
        if self.cc and not self.cues then self:fastCaps() end
    end
end
function S:fastCaps()
    local f = self.fast
    if not f or f.caps_asked then return end
    local c = self:cuesFor(f.id)
    if c then self.cues = c; return end
    -- from the PC bridge: its caption track (fetched next to the transcode), no Chromium needed
    if f.via == "bridge" and not f.bridge_cc_done and self:bridgeCaps(f) then return end
    if self.state == "ready" then
        f.caps_asked = true
        self:eval(string.format("kt.capD && kt.capD(%q)", f.id))
    elseif self.state == "off" or self.state == "dead" or self.state == "failed" then
        f.caps_asked = "start"
        self:start()
    end
end
-- the bridge session's captions -> self.cues (kept like the page's): true when found or still worth asking
-- (the PC doesn't answer: asked again on the next ticks, 3 tries); false: none there, Chromium's turn.
-- The request runs without blocking (S:httpAsync): each tick looks once whether its answer is there, so the
-- picture never waits for the PC (a blocking fetch could stop it for up to 3 x 2 s).
P.CC_TIMEOUT = 2
function S:bridgeCaps(f)
    local src = self.nat_src
    local okc, Cache = pcall(require, "ktyt_cache")
    if not src or src.via ~= "bridge" or not src.sid or not okc or type(Cache) ~= "table"
        or type(Cache.bridgeCaptions) ~= "function" then f.bridge_cc_done = true; return false end
    local req = f.bridge_cc_req
    if req and f.bridge_cc_src ~= src then req:close(); req = nil; f.bridge_cc_req = nil end -- (a new session)
    if not req then
        local t = os.time()
        if f.bridge_cc_t == t then return true end
        f.bridge_cc_t = t
        f.bridge_cc_tries = (f.bridge_cc_tries or 0) + 1
        -- the request ktyt_cache would send (its checks of the session and language), sent without waiting
        local ask
        local ok0, _, why0 = pcall(Cache.bridgeCaptions, src, nil, { timeout = P.CC_TIMEOUT,
            http = function(...) ask = { ... }; return nil, "asked" end })
        if not ask then
            f.bridge_cc_done = true
            logger.info("kt_youtube: no captions from the PC bridge:", ok0 and tostring(why0) or "error")
            return false
        end
        req = self:httpAsync(ask[1], ask[2], ask[3], ask[4], ask[5] or P.CC_TIMEOUT)
        f.bridge_cc_req, f.bridge_cc_src = req, src
    end
    local done, code, body = req:poll()
    if not done then return true end
    f.bridge_cc_req = nil
    -- the answer, read by ktyt_cache as if it had fetched it itself
    local ok, c, why = pcall(Cache.bridgeCaptions, src, nil, { timeout = P.CC_TIMEOUT,
        http = function() return code, body end })
    if ok and type(c) == "table" and #c > 0 then
        f.bridge_cc_done = true
        self.cues = c
        self:addrCache()
        if self.acues then P.cuesPut(self.acues, f.id, c); self:addrSave() end
        logger.info("kt_youtube: captions from the PC bridge,", #c, "cues")
        return true
    end
    -- the PC said it has none (404 / error): Chromium tries; no answer: again a little later
    if ok and why == "the PC does not answer" and f.bridge_cc_tries < 3 then return true end
    f.bridge_cc_done = true
    logger.info("kt_youtube: no captions from the PC bridge:", ok and tostring(why) or tostring(c))
    return false
end
-- the page's captions for `id` (kt.cues) -> self.cues, kept with the saved addresses
function S:fetchCues(id)
    self:eval("kt.cues ? JSON.stringify(kt.cues.c) : '[]'", function(v)
        local ok, c = pcall(rapidjson.decode, v or "[]")
        c = ok and type(c) == "table" and c or nil
        if self.fast and self.fast.id ~= id then return end
        self.cues = c
        if c and #c > 0 and type(id) == "string" then
            self:addrCache()
            if self.acues then P.cuesPut(self.acues, id, c); self:addrSave() end
        end
    end)
end
-- a seek on a stream the bridge is still writing (it can't seek): a new transcode from there, once the
-- taps stop for 0.8 s (each tap would otherwise start one on the PC)
function S:natPending()
    local p = self.nat_seek
    if p and self.nat and ffiutil.getTimestamp() - p.t >= 0.8 then
        self.nat_seek = nil
        self:natStart(self.nat_N, p.to)
    end
end

function S:natStop()
    if self.nat then
        self.nat:stop()
        self.nat = nil
    end
end

-- same stream, new size / format / quality: start again where it is
function S:natRestart(N)
    local n = N or self.nat_N
    if not n then return end
    self:natStart(n, self.nat_pos or 0)
end

-- status from the page + the native engine's own state (position, playing / paused, ended)
local NAT_S = { playing = 1, paused = 2, seeking = 3, opening = 3, ended = 0 }
function S:natUpdate(st)
    local N = type(st.nat) == "table" and st.nat or nil
    st.nat = nil
    if N and N.n ~= self.nat_n then
        self.nat_n = N.n
        local at = (N.at or 0) >= 0 and N.at or (self.nat_pos or 0)
        -- saved for a fast start next time once ktvdec plays them (refused ones, e.g. visionos' 403s, are not)
        if self:natStart(N, at) then self.nat_keep = { N = N, q = st.q } end
    elseif not N and self.nat then
        self:natStop() -- the page plays it itself now
    end
    if st.cn and st.cn ~= self.cues_n then
        self.cues_n = st.cn
        self:fetchCues(st.id)
    end
    if not self.nat then
        if self.sc_want and not self.screencasting and self.state == "ready" then
            local q = self.sc_want
            self.sc_want = nil
            self:startScreencast(q, true)
        end
        return st
    end
    return self:natStatus(st)
end

-- st + the native engine's own state (position, playing / paused, ended); an engine error hands the video
-- back (to the page's <video>, or for a fast start to the normal way)
function S:natStatus(st)
    local h = self.nat
    local ns = h:status()
    if ns.state == "error" then
        local at = self.nat_pos or 0
        logger.warn("kt_youtube native:", ns.err, "-> Chromium plays this video from", at)
        self:natStop()
        self.nat_n = nil
        self:natFailed(ns.err, at)
        st.s = 3
        return st
    end
    local off = self.nat_off or 0
    st.native = true
    st.s = NAT_S[ns.state] or 3
    if ns.state == "playing" and self.nat_keep then
        local k = self.nat_keep
        self.nat_keep = nil
        pcall(self.addrRemember, self, k.N, k.q)
    end
    if ns.state ~= "opening" then
        st.t = (ns.pos or 0) + off
        self.nat_pos = st.t
    else
        st.t = self.nat_pos
    end
    if self.nat_seek then st.t, st.s = self.nat_seek.to, 3 end
    local src = self.nat_src
    local dur = src and src.via == "bridge" and self:bridgeDuration(src) or nil
    if dur and dur > 0 then st.d = dur
    elseif ns.dur and ns.dur > 0 then st.d = ns.dur + off end
    st.b = nil
    return st
end

-- player commands that the native engine handles itself
function S:natCmd(c, a)
    local h = self.nat
    if c == "vol" then self.vol = a; h:volume(a); return false end -- the page keeps it too
    if c == "cc" or c == "rate" then return false end
    local ns = h:status()
    if c == "play" then h:resume()
    elseif c == "pause" or c == "stop" then h:pause()
    elseif c == "toggle" then if ns.state == "paused" then h:resume() else h:pause() end
    elseif c == "seek" or c == "seekto" then
        local off = self.nat_off or 0
        local to = c == "seekto" and (a or 0) or ((self.nat_pos or ns.pos or 0) + (a or 0))
        local dur = (self.status and self.status.d) or (ns.dur and ns.dur > 0 and ns.dur + off) or nil
        if c == "seek" and dur and dur > 1 then to = math.min(dur - 1, to) end
        to = math.max(0, to)
        self.nat_pos = to
        local src = self.nat_src
        if src and src.growing then
            -- the bridge is still writing this stream (no seeking in it): a new transcode from `to`
            self.nat_seek = { to = to, t = ffiutil.getTimestamp() }
        else
            h:seek(math.max(0, to - off))
            if c == "seekto" and ns.state == "ended" then h:resume() end
        end
    else return false end
    return true
end

-- the caption cue at time t (native engine; Chromium draws its own)
function S:cueAt(t)
    local c = self.cues
    if not c or not t then return nil end
    local lo, hi = 1, #c
    while lo <= hi do -- last cue that starts at or before t
        local mid = math.floor((lo + hi) / 2)
        if c[mid][1] <= t then lo = mid + 1 else hi = mid - 1 end
    end
    for i = hi, math.max(1, hi - 3), -1 do
        local q = c[i]
        if q[1] <= t and t < q[2] then return q[3] end
    end
    return nil
end

-- Only ever evaluates our own constant JS; ids are validated so they cannot inject anything.
function S:load(id, start)
    if type(id) ~= "string" or not id:match("^[%w_%-]+$") or #id > 20 then return end
    -- another video: the PC stops the old one (the same video again: its restart replaces the session)
    if not (self.nat_N and self.nat_N.id == id) then self:bridgeStop() end
    self:natStop(); self.nat_n, self.cues, self.cues_n, self.nat_pos = nil, nil, nil, start or 0
    self.fast, self.nat_seek, self.fast_why = nil, nil, nil
    self.want = { id = id, start = start or 0 }
    self.status = { s = -1 }
    self.quality_set_for = nil
    self.gen = (self.gen or 0) + 1
    -- Native engine: start at once from the PC bridge or saved addresses when possible (Chromium not needed)
    if self:fastStart(id, start or 0) then return end
    if self.state == "ready" then
        self:eval(string.format("kt.load(%q, %d)", id, math.floor(start or 0)))
    else
        self:needChromium()
    end
end
-- Recover a broken stream: new player instance at `start`; fresh=true also drops YouTube's cookies
-- (new visitor id -> new attestation).
function S:reload(id, start, fresh)
    if type(id) ~= "string" or not id:match("^[%w_%-]+$") or #id > 20 then return end
    -- a fast start that broke (stalled / cut): this video goes the normal way now
    if self.fast then local f = self.fast; self.fast = nil; self:fastDrop(f); self:fastForget(f) end
    if self.state ~= "ready" then return self:load(id, start) end
    self:natStop(); self.nat_n, self.nat_pos = nil, start or 0
    self.want = { id = id, start = start or 0 }
    self.status = { s = -1 }
    self.quality_set_for = nil
    self.embed_frame = nil
    self.gen = (self.gen or 0) + 1
    self.reload_t = os.time()
    if fresh then self.cdp:send("Network.clearBrowserCookies", nil, nil, self.session) end
    self:eval(string.format("kt.reload(%q, %d)", id, math.floor(start or 0)))
end
function S:cmd(c, a)
    if c == "vol" then self.vol = a end
    if c == "cc" then self.cc = a and true or false end
    if self.nat and self:natCmd(c, a) then return end
    if self.state ~= "ready" then return end
    local arg = a == nil and "null" or (type(a) == "boolean" and (a and "true" or "false") or tostring(a))
    self:eval(string.format("kt.cmd(%q, %s)", c, arg))
end
function S:setQuality(q)
    local old = self.quality
    self.quality = q; self.quality_set_for = nil
    -- playing from saved addresses: the saved ones of the new quality, else the normal way from here
    local f = self.fast
    if f and f.via == "cache" and not f.starting and self.nat and q ~= old and self.want and self.want.id == f.id then
        local c = self:addrCache()
        local N = c and c:get(f.id, self:addrOpts(q), os.time())
        if N then self:natStart(N, self.nat_pos or 0) else self:fastFail("no saved addresses for " .. tostring(q), self.nat_pos, true) end
    end
end

-- Called by the app's poll loop. Drains the pipe; once a second asks the page for its status.
function S:poll()
    if next(P.http_open) then P.httpReap() end
    self:natPending()
    if self.fast then self:fastTick() end
    if not self.cdp then return end
    if self.cdp.alive then
        self.cdp:poll()
        if self.cdp.wedged then self:died("not responding") return end
    end
    if not self.cdp.alive and self.state ~= "dead" and self.state ~= "off" then
        return self:died(exitReason(self.cdp.status) or "exited")
    end
    local t = os.time()
    if (self.state == "loading" or self.state == "ready") and (self.last_status_t or 0) ~= t and not self.status_busy then
        self.last_status_t = t
        self.status_busy = true
        local gen = self.gen
        self:eval("window.kt ? kt.status() : '{}'", function(v)
            self.status_busy = false
            local ok, st = pcall(rapidjson.decode, v or "{}")
            if not ok or type(st) ~= "table" then return end
            for k, x in pairs(st) do if x == rapidjson.null then st[k] = nil end end
            if self.state == "loading" and st.api == 1 then
                self.state = "ready"
                self.stage = "ready"
                if self.layout_json then self:eval("kt.layout(" .. self.layout_json .. ")") end
                if self.fast then
                    -- a fast start plays: the page only fetches captions, if they're wanted
                    self.fast.caps_asked = nil
                    if self.cc and not self.cues and not self.fast.starting then self:fastCaps() end
                elseif self.want then self:eval(string.format("kt.load(%q, %d)", self.want.id, math.floor(self.want.start or 0))) end
                self:emit("status")
            end
            -- asked before a load/reload: describes the old player (its stale error 5 fired recovery
            -- tries 2 and 3 a second apart); the error of the old player can also linger a moment
            if gen ~= self.gen then return end
            if st.e and st.e ~= 0 and self.reload_t and os.time() - self.reload_t < 5 then st.e = 0 end
            if st.nl and st.nl ~= self.page_nl then self:pageLog(st.nl) end
            if self.fast then
                -- the page has nothing to do with this video but its captions (kt.capD)
                if st.cn and st.cn ~= self.cues_n and st.id == self.fast.id then self.cues_n = st.cn; self:fetchCues(st.id) end
                return
            end
            self.mode = st.m
            st = self:natUpdate(st)
            self.status = st
            self:emit("tick", st)
            self:fixFrame(st)
        end)
    end
    if self.state == "loading" and self.start_t and os.time() - self.start_t > 240 then
        self:fail("YouTube's player did not load (no network?)")
    end
end

-- the page's notes (which client / format / fallback / stream error) into KOReader's log
function S:pageLog(nl)
    local from = self.page_nl or 0
    self.page_nl = nl
    if nl <= from then return end
    self:eval(string.format("JSON.stringify(kt.log.slice(-%d))", math.min(nl - from, 30)), function(v)
        local ok, lines = pcall(rapidjson.decode, v or "[]")
        if ok and type(lines) == "table" then
            for _, l in ipairs(lines) do logger.info("kt_youtube page:", tostring(l)) end
        end
    end)
end

-- Inside the embed frame: enforce quality + overlay CSS once per video (and re-check now and then).
-- Direct streams: the page picks the stream of that height itself (kt.setq).
function S:fixFrame(st)
    if not st.ready or st.s == -2 then return end
    local key = tostring(st.id) .. "|" .. tostring(self.quality)
    if self.quality_set_for == key and st.q == self.quality then return end
    if st.m == "d" then
        self:eval(string.format("kt.setq(%q)", self.quality or "small"), function(v)
            if type(v) == "string" and v ~= "pending" then
                self.quality_set_for = key
                self.codec_info = v:match("|(.*)$")
                logger.info("kt_youtube: quality/codec", v)
            end
        end)
        return
    end
    local ctx = self.embed_frame and self.contexts[self.embed_frame]
    if not ctx then
        -- out-of-process frame: its session's default context
        for _, c in pairs(self.contexts) do if c.session and c.session ~= self.session then ctx = c end end
    end
    if not ctx then return end
    self:eval(string.format(FRAME_JS, self.quality or "small"), function(v)
        if v and v ~= "noplayer" then
            self.quality_set_for = key
            self.codec_info = v:match("|(.*)$")
            logger.info("kt_youtube: quality/codec", v)
        end
    end, ctx)
end

function S:stop(on_done)
    self:natClose()
    self.screencasting = false
    self.state = "off"
    -- forget the page session and any frame of the old Chromium: the player must not ack / draw them
    -- once self.cdp is gone (it did on a 3rd stream recovery: Lua error, then a segfault)
    self.session, self.contexts, self.embed_frame = nil, {}, nil
    self.frame, self.held, self.sc_pending, self.status_busy = nil, nil, nil, false
    if self.cdp then
        local c = self.cdp
        self.cdp = nil
        c:shutdown(on_done)
    elseif on_done then on_done() end
end

P.ERRORS = {
    [2] = "Invalid video id.",
    [5] = "The player could not play this video (HTML5 error).",
    [100] = "Video not found, removed or private.",
    [101] = "The owner does not allow this video to be played outside youtube.com.",
    [150] = "The owner does not allow this video to be played outside youtube.com.",
    [152] = "YouTube refused the embedded player for this video.",
    [153] = "YouTube refused the embedded player (configuration).",
}

return P
