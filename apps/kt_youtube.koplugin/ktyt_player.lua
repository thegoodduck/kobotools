-- kt_youtube playback session: one long-lived headless Chromium (the shared bundle in
-- /mnt/onboard/.adds/chromium, see chromium/README.md) running YouTube's official IFrame embed player.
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
-- The page Chromium shows: only the IFrame player, laid out by kt.layout().
---------------------------------------------------------------------------------------------------
local PAGE = [[<!doctype html><html><head><meta charset="utf-8"><title>kt-youtube</title><style>
html,body{margin:0;padding:0;background:#000;overflow:hidden}
#wrap{position:absolute;left:0;top:0;transform-origin:0 0;background:#000}
#p{width:100%;height:100%;display:block}
#tint{position:absolute;left:0;top:0;width:100%;height:100%;mix-blend-mode:multiply;pointer-events:none;display:none}
</style></head><body><div id="wrap"><div id="p"></div><div id="tint"></div></div>
<script>
var kt = {P:null, ready:0, apiReady:0, st:-2, err:0, cc:1, pending:null, title:'', author:''};
kt.sound=0;
kt.vol = 100;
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
kt.make = function(id, start){
  kt.P = new YT.Player('p', {width:'100%', height:'100%', videoId:id || '',
    playerVars:{autoplay:1, mute:kt.sound ? 0 : 1, controls:0, playsinline:1, rel:0, iv_load_policy:3, fs:0,
      disablekb:1, cc_load_policy:kt.cc, cc_lang_pref:'en', start:Math.floor(start||0), enablejsapi:1,
      origin:location.origin},
    events:{
      onReady:function(e){kt.ready=1; kt.applySound(e.target);
        if(kt.pending){var q=kt.pending; kt.pending=null; kt.load(q[0], q[1]);} },
      onStateChange:function(e){kt.st=e.data; if(e.data==1) kt.err=0;},
      onError:function(e){kt.err=e.data;}
    }});
};
kt.load = function(id, start){
  kt.err = 0; kt.st = -1;
  if (!kt.apiReady) { kt.pending = [id, start]; return 'queued'; }
  if (!kt.P) { kt.make(id, start); return 'created'; }
  if (!kt.ready) { kt.pending = [id, start]; return 'queued'; }
  kt.P.loadVideoById({videoId:id, startSeconds:start||0});
  kt.applySound(kt.P);
  return 'loaded';
};
// Recreate the player from scratch at a position: a fresh player instance (and, after the Lua side
// clears cookies, a fresh visitor) gets a fresh stream attestation. YouTube cuts streams whose
// attestation is pending/failed after ~1 minute with a generic error 5, whatever the codec.
kt.reload = function(id, start){
  try { if (kt.P && kt.P.destroy) kt.P.destroy(); } catch(x) {}
  kt.P = null; kt.ready = 0; kt.err = 0; kt.st = -1;
  var old = document.getElementById('p'); if (old && old.tagName == 'IFRAME') old.parentNode.removeChild(old), old = null;
  if (!old) { var d = document.createElement('div'); d.id = 'p'; var w = document.getElementById('wrap');
    w.insertBefore(d, document.getElementById('tint')); }
  if (!kt.apiReady) { kt.pending = [id, start]; return 'queued'; }
  kt.make(id, start);
  return 'reloaded';
};
kt.cmd = function(c, a){
  var P = kt.P;
  if (c=='vol') { kt.vol = Math.max(0, Math.min(100, a)); if (P && kt.ready) kt.applySound(P); return 1; }
  if (!P || !kt.ready) return 0;
  if (c=='play') P.playVideo();
  else if (c=='pause') P.pauseVideo();
  else if (c=='toggle') { if (P.getPlayerState()==1) P.pauseVideo(); else P.playVideo(); }
  else if (c=='seek') P.seekTo(Math.max(0, (P.getCurrentTime()||0) + a), true);
  else if (c=='seekto') P.seekTo(a, true);
  else if (c=='stop') P.stopVideo();
  else if (c=='cc') { kt.cc = a ? 1 : 0; try { if (a) { P.loadModule('captions'); P.setOption('captions','track',{languageCode:'en'}); } else P.unloadModule('captions'); } catch(x) {} }
  else if (c=='rate') P.setPlaybackRate(a);
  return 1;
};
kt.status = function(){
  var P = kt.P, r = {api:kt.apiReady, ready:kt.ready, s:kt.st, e:kt.err};
  if (P && kt.ready && P.getCurrentTime) {
    try { r.t = P.getCurrentTime(); r.d = P.getDuration(); r.q = P.getPlaybackQuality();
      r.b = P.getVideoLoadedFraction(); var vd = P.getVideoData && P.getVideoData();
      if (vd) { r.id = vd.video_id; r.title = vd.title; r.author = vd.author; } } catch(x) {}
  }
  return JSON.stringify(r);
};
function onYouTubeIframeAPIReady(){ kt.apiReady = 1; if (kt.pending) { var q = kt.pending; kt.pending = null; kt.make(q[0], q[1]); } else kt.make('', 0); }
</script><script src="https://www.youtube.com/iframe_api"></script></body></html>]]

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
        self.frame = { data = p.data, sid = p.sessionId, t = os.time(), meta = p.metadata, rt = ffiutil.getTimestamp() }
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
    self:emit("died", why)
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

function S:serve(p)
    local url = p.request and p.request.url or ""
    local body, ctype = PAGE:gsub("kt%.sound=0;", "kt.sound=" .. (self.opts.audio and 1 or 0) .. ";"), "text/html; charset=utf-8"
    if not url:find("player%.html") then body, ctype = "", "text/plain" end
    local mime = require("mime")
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
    if not self.session then return end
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
    -- Chromium still starting (or restarting): start it as soon as the page session exists
    if not self.session then self.sc_pending = quality or 70; return end
    self.sc_pending = nil
    if self.screencasting and not restart and quality == self.sc_quality then return end
    if self.screencasting then self.cdp:send("Page.stopScreencast", nil, nil, self.session) end
    -- give back the capture slot of the frame the player still holds (see PlayerView:frameTick)
    if self.held then self:ackFrame(self.held); self.held = nil end
    self.sc_quality = quality or 70
    self.frame = nil
    self.cdp:send("Page.startScreencast", { format = "jpeg", quality = self.sc_quality,
        maxWidth = (capSize(self.geo)), maxHeight = select(2, capSize(self.geo)), everyNthFrame = 1 }, nil, self.session)
    self.screencasting = true
end
function S:stopScreencast()
    self.sc_pending = nil
    if self.screencasting and self.session then self.cdp:send("Page.stopScreencast", nil, nil, self.session) end
    self.screencasting = false
    self.frame = nil
    self.held = nil
end
function S:ackFrame(f)
    if f and self.session then self.cdp:send("Page.screencastFrameAck", { sessionId = f.sid }, nil, self.session) end
end

-- Only ever evaluates our own constant JS; ids are validated so they cannot inject anything.
function S:load(id, start)
    if type(id) ~= "string" or not id:match("^[%w_%-]+$") or #id > 20 then return end
    self.want = { id = id, start = start or 0 }
    self.status = { s = -1 }
    self.quality_set_for = nil
    if self.state == "ready" then
        self:eval(string.format("kt.load(%q, %d)", id, math.floor(start or 0)))
    end
end
-- Recover a broken stream: new player instance at `start`; fresh=true also drops YouTube's cookies
-- (new visitor id -> new attestation).
function S:reload(id, start, fresh)
    if type(id) ~= "string" or not id:match("^[%w_%-]+$") or #id > 20 then return end
    if self.state ~= "ready" then return self:load(id, start) end
    self.want = { id = id, start = start or 0 }
    self.status = { s = -1 }
    self.quality_set_for = nil
    self.embed_frame = nil
    if fresh then self.cdp:send("Network.clearBrowserCookies", nil, nil, self.session) end
    self:eval(string.format("kt.reload(%q, %d)", id, math.floor(start or 0)))
end
function S:cmd(c, a)
    if self.state ~= "ready" then return end
    local arg = a == nil and "null" or (type(a) == "boolean" and (a and "true" or "false") or tostring(a))
    self:eval(string.format("kt.cmd(%q, %s)", c, arg))
end
function S:setQuality(q) self.quality = q; self.quality_set_for = nil end

-- Called by the app's poll loop. Drains the pipe; once a second asks the page for its status.
function S:poll()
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
        self:eval("window.kt ? kt.status() : '{}'", function(v)
            self.status_busy = false
            local ok, st = pcall(rapidjson.decode, v or "{}")
            if not ok or type(st) ~= "table" then return end
            for k, x in pairs(st) do if x == rapidjson.null then st[k] = nil end end
            if self.state == "loading" and st.api == 1 then
                self.state = "ready"
                self.stage = "ready"
                if self.layout_json then self:eval("kt.layout(" .. self.layout_json .. ")") end
                if self.want then self:eval(string.format("kt.load(%q, %d)", self.want.id, math.floor(self.want.start or 0))) end
                self:emit("status")
            end
            self.status = st
            self:emit("tick", st)
            self:fixFrame(st)
        end)
    end
    if self.state == "loading" and self.start_t and os.time() - self.start_t > 240 then
        self:fail("YouTube's player did not load (no network?)")
    end
end

-- Inside the embed frame: enforce quality + overlay CSS once per video (and re-check now and then).
function S:fixFrame(st)
    if not st.ready or st.s == -2 then return end
    local key = tostring(st.id) .. "|" .. tostring(self.quality)
    if self.quality_set_for == key and st.q == self.quality then return end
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
    self.screencasting = false
    self.state = "off"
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
