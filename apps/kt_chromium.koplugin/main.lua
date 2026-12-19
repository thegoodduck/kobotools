-- kobotools: Chromium browser.
-- Spawns the bundled headless Chromium (chromium.sh) with a DevTools pipe on fd 3/4, drives it with CDP
-- (NUL-delimited JSON), shows screenshots of the page full screen and maps taps/swipes back to
-- mouse events.  See chromium/README.md.
local Blitbuffer = require("ffi/blitbuffer")
local ButtonTable = require("ui/widget/buttontable")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local GestureRange = require("ui/gesturerange")
local Geom = require("ui/geometry")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local Widget = require("ui/widget/widget")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local ffi = require("ffi")
local ffiutil = require("ffi/util")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local rapidjson = require("rapidjson")
local Screen = Device.screen
local C = ffi.C
require("ffi/posix_h")

local DEFAULT_HOME = "https://en.wikipedia.org/"
local DEFAULT_SEARCH = "https://duckduckgo.com/html/?q=%s"
local LOW_MEM_MB = 40      -- below this MemAvailable: park the page on about:blank and warn (the OOM killer picks KOReader otherwise)
local RECOVER_MEM_MB = 80  -- ... and stay "low" until MemAvailable is back above this
local LOG_TAIL_BYTES = 12000
-- "Lite mode": no JS (Emulation.setScriptExecutionDisabled) and these URLs are blocked (Network.setBlockedURLs)
local LITE_BLOCKED = {}
for _, ext in ipairs({ "png", "jpg", "jpeg", "gif", "webp", "avif", "svg", "ico", "bmp", "mp4", "webm", "mp3", "ogg", "m4a" }) do
    LITE_BLOCKED[#LITE_BLOCKED + 1] = "*." .. ext
    LITE_BLOCKED[#LITE_BLOCKED + 1] = "*." .. ext .. "?*"
    LITE_BLOCKED[#LITE_BLOCKED + 1] = "*." .. ext:upper()
end
local DSF_STEPS = { 1, 1.25, 1.5, 1.75, 2, 2.5, 3 }
local MOBILE_UA = "Mozilla/5.0 (Linux; Android 12; Kobo) AppleWebKit/537.36 (KHTML, like Gecko) "
    .. "Chrome/150.0.0.0 Mobile Safari/537.36"

-- "Claude" app: claude.ai in this browser, signed in with the person's own Claude account (see the
-- "Claude app" section near the end and chromium/README.md).
local CLAUDE_HOME = "https://claude.ai/new"
local CLAUDE_RECENTS = "https://claude.ai/recents"
local CLAUDE_COOKIE_DOMAINS = { "claude.ai", "claude.com", "anthropic.com" }
local WATCH_EVERY, WATCH_MAX = 3, 240 -- Wait: screenshot every 3 s while Claude writes, give up after 4 min
-- Text view (the light client): no screenshots at all. The page runs in a small 1x viewport (a third of the pixels
-- of the page view to lay out and raster), and the chat is read from the page as text and drawn by KOReader.
local TEXT_VIEW_W, TEXT_VIEW_H = 420, 1200
local TEXT_WATCH_EVERY = 2
-- "Light engine": no images and no web fonts in this Chromium (Claude app only; needs a restart to change).
local CLAUDE_LIGHT_FLAGS = "--blink-settings=imagesEnabled=false --disable-remote-fonts"
-- Calmer page: no CSS animations/transitions (each one is frames to lay out and raster for nothing on e-ink).
local CLAUDE_CALM_JS = [[
(function(){
  var css = '*,*::before,*::after{animation-duration:0s!important;animation-delay:0s!important;'
          + 'transition:none!important;scroll-behavior:auto!important}';
  function add(){ var s = document.createElement('style'); s.textContent = css;
    (document.head || document.documentElement).appendChild(s); }
  if (document.documentElement) add(); else document.addEventListener('DOMContentLoaded', add);
})();]]
-- Reads claude.ai's own page (window.__kt, defined once per document). The transcript is virtualised: only rows
-- near the viewport exist, and older messages are loaded in pages when you scroll up, so rows are collected by
-- their message id (article[data-of]) as they appear; data-message-position counts from the oldest *loaded*
-- message, so position + (newest count - count when read) puts them in order.
--   __kt.state(sig, tail) -> {path,url,title,streaming,box,login,sig,total,cut,items=[{r,t,p}]} ({same=true} when
--                        sig matches); with tail only the last `tail` messages (while Claude writes: less to send,
--                        decode and lay out every 2 s)
--   __kt.older(n)     -> scrolls up n screens collecting rows, back to the bottom, then state('') (a Promise)
--   __kt.chats()      -> {path,login,chats=[{href,title,sub}]} from the Recents page
local CLAUDE_KT_JS = [[
(function(){
if (window.__kt && window.__kt.v === 3) return 1;
var K = window.__kt = { v: 3, path: '', map: {}, maxCnt: 0, ver: 0, top: false };
function scroller(){
  var e = document.querySelector('[data-testid="transcript-list"]');
  while (e && e !== document.body) { var o = getComputedStyle(e).overflowY;
    if (o === 'auto' || o === 'scroll') return e; e = e.parentElement; }
  return null;
}
function txt(e){ return ((e && e.innerText) || '').replace(/\u00a0/g, ' ').replace(/[ \t]+\n/g, '\n').replace(/\n{3,}/g, '\n\n').trim(); }
function loginPage(){
  return /^\/(login|logout|magic-link|verify|onboarding|signup|sign-up)/.test(location.pathname)
      || !!document.querySelector('input[type="email"]');
}
K.grab = function(){
  if (K.path !== location.pathname) { K.path = location.pathname; K.map = {}; K.maxCnt = 0; K.top = false; K.ver++; }
  var arts = document.querySelectorAll('[data-testid="transcript-row"] article[data-of]'), ch = false;
  for (var i = 0; i < arts.length; i++) {
    var a = arts[i], k = a.getAttribute('data-of');
    var cnt = +a.getAttribute('data-message-count') || 0, pos = +a.getAttribute('data-message-position') || 0;
    if (cnt > K.maxCnt) K.maxCnt = cnt;
    var u = a.querySelector('[data-testid="user-message"]'), m = a.querySelector('[data-testid="assistant-message"]'), r, t;
    if (u) { r = 'u'; t = txt(u); }
    else if (m) {
      r = 'a';
      var parts = [], els = m.querySelectorAll('[data-testid="TurnStatus"], [data-reply-words]');
      for (var j = 0; j < els.length; j++) {
        var e = els[j];
        if (e.parentElement && e.parentElement.closest('[data-reply-words]')) continue;
        if (e.hasAttribute('data-reply-words')) { var w = txt(e); if (w) parts.push(w); }
        else { var s = txt(e).split('\n')[0]; if (s && s.length < 100) parts.push('[' + s + ']'); }
      }
      t = parts.length ? parts.join('\n\n') : txt(m);
    } else { r = 'o'; t = txt(a).slice(0, 300); }
    var old = K.map[k];
    if (!old || old.t !== t || old.pos !== pos || old.cnt !== cnt) { K.map[k] = { r: r, t: t, pos: pos, cnt: cnt }; ch = true; }
  }
  if (ch) K.ver++;
};
K.state = function(sig, tail){
  K.grab();
  var s = { path: location.pathname, url: location.href,
    title: document.title.replace(/\s*[-\u2013\u2014]\s*Claude\s*$/, ''),
    streaming: !!document.querySelector('[data-is-streaming="true"]'),
    box: !!document.querySelector('[data-testid="chat-input"], div.ProseMirror[contenteditable="true"]'),
    login: loginPage(), top: K.top, sig: K.ver + '|' + K.path,
    challenge: /^just a moment/i.test(document.title) || !!document.querySelector('#challenge-form, [name="cf-turnstile-response"]') };
  if (s.challenge) return s;
  if (sig === s.sig) { s.same = true; return s; }
  var out = [];
  for (var k in K.map) { var m = K.map[k]; out.push({ r: m.r, t: m.t, p: m.pos + (K.maxCnt - m.cnt) }); }
  out.sort(function(a, b){ return a.p - b.p; });
  s.total = out.length;
  if (tail && out.length > tail) { s.cut = out.length - tail; out = out.slice(-tail); }
  s.items = out;
  return s;
};
K.older = function(screens){
  return new Promise(function(resolve){
    var sc = scroller();
    if (!sc) return resolve(K.state(''));
    var n = 0, idle = 0;
    function step(){
      K.grab();
      if (n >= screens || idle > 3) {
        if (idle > 3) K.top = true;
        sc.scrollTop = sc.scrollHeight;
        return setTimeout(function(){ K.grab(); resolve(K.state('')); }, 300);
      }
      if (sc.scrollTop <= 0) { idle++; return setTimeout(step, 500); }
      idle = 0;
      sc.scrollTop = Math.max(0, sc.scrollTop - sc.clientHeight * 0.9); n++;
      setTimeout(step, 250);
    }
    step();
  });
};
K.chats = function(){
  var seen = {}, out = [], as = document.querySelectorAll('main a[href*="/chat/"]');
  if (!as.length) as = document.querySelectorAll('a[href*="/chat/"]');
  for (var i = 0; i < as.length; i++) {
    var a = as[i], h = a.getAttribute('href');
    if (seen[h]) continue; seen[h] = 1;
    var lines = txt(a).split('\n').map(function(x){ return x.trim(); }).filter(function(x){ return x; });
    out.push({ href: a.href, title: lines[0] || 'Untitled', sub: lines.slice(1).join(' \u00b7 ').slice(0, 60) });
  }
  return { path: location.pathname, login: loginPage(), chats: out };
};
return 1;
})()]]

pcall(ffi.cdef, [[ typedef void (*kt_sighandler_t)(int); kt_sighandler_t signal(int, kt_sighandler_t); ]])
pcall(ffi.cdef, [[ int setenv(const char *, const char *, int); ]])
pcall(ffi.cdef, [[ int prctl(int, unsigned long, unsigned long, unsigned long, unsigned long); ]])

local function null_to_nil(v)
    if v == rapidjson.null then return nil end
    return v
end

-- MemAvailable in MB (falls back to MemFree+Cached); $KT_MEMINFO overrides the file for tests.
local function memAvailableMB()
    local f = io.open(os.getenv("KT_MEMINFO") or "/proc/meminfo", "r")
    if not f then return nil end
    local avail, free, cached
    for line in f:lines() do
        local k, v = line:match("^(%w+):%s+(%d+)")
        if k == "MemAvailable" then avail = tonumber(v); break
        elseif k == "MemFree" then free = tonumber(v)
        elseif k == "Cached" then cached = tonumber(v) end
    end
    f:close()
    if avail then return avail / 1024 end
    if free then return (free + (cached or 0)) / 1024 end
    return nil
end

-- Last `maxbytes` of a file, starting at a line boundary.
local function readTail(path, maxbytes)
    local f = io.open(path, "rb")
    if not f then return nil end
    local size = f:seek("end")
    local from = math.max(0, size - maxbytes)
    f:seek("set", from)
    local s = f:read("*a") or ""
    f:close()
    if from > 0 then s = s:gsub("^[^\n]*\n", "", 1) end
    return s
end

-- Drop the endless "no D-Bus on a Kobo" chatter so the useful lines stay visible.
local function denoise(text)
    local out, hidden = {}, 0
    for l in (text or ""):gmatch("[^\n]+") do
        if l:find("dbus/object_proxy", 1, true) or l:find("dbus/bus.cc", 1, true) then hidden = hidden + 1
        else out[#out + 1] = l end
    end
    if hidden > 0 then table.insert(out, 1, string.format("(%d D-Bus lines hidden)", hidden)) end
    return table.concat(out, "\n")
end

local function lastLines(text, n)
    local lines = {}
    for l in (text or ""):gmatch("[^\n]+") do lines[#lines + 1] = l end
    local from = math.max(1, #lines - n + 1)
    return table.concat(lines, "\n", from, #lines)
end

-- SIGKILL stale chromium processes of an earlier (crashed) KOReader that still own our scratch dir.
local function killStaleChromium(tmp)
    local ok, n = pcall(function()
        local killed = 0
        for name in lfs.dir("/proc") do
            local pid = tonumber(name)
            if pid then
                local f = io.open("/proc/" .. name .. "/cmdline", "rb")
                if f then
                    local cl = f:read(4096) or ""
                    f:close()
                    if cl:find("--user-data-dir=" .. tmp .. "/profile", 1, true) then
                        C.kill(pid, 9); killed = killed + 1
                    end
                end
            end
        end
        return killed
    end)
    if ok and n and n > 0 then logger.warn("kt_chromium: killed " .. n .. " stale chromium process(es)") end
end

---------------------------------------------------------------------------------------------------
-- Locating chromium.sh
---------------------------------------------------------------------------------------------------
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

local function findLauncher()
    local env = os.getenv("KT_CHROMIUM_SH")
    if env and env ~= "" then return env end
    local dev = "/mnt/onboard/.adds/chromium/chromium.sh"
    if lfs.attributes(dev, "mode") == "file" then return dev end
    -- desktop/emulator: <repo>/chromium/desktop.sh, found relative to this plugin (may be a symlink)
    local src = debug.getinfo(1, "S").source:gsub("^@", "")
    local dir = realpath_dir(src:match("^(.*)/[^/]*$") or ".")
    local cand = dir .. "/../../chromium/desktop.sh"
    if lfs.attributes(cand, "mode") == "file" then return cand end
    return dev -- will fail with a clear message
end

---------------------------------------------------------------------------------------------------
-- CDP transport: a child process with a bidirectional pipe (chromium reads fd 3, writes fd 4)
-- Nothing in here may block the UI: the write end is O_NONBLOCK (unsent bytes are queued and flushed by poll),
-- the read end is O_NONBLOCK, and process shutdown is a timer-driven state machine (CDP:shutdown).
---------------------------------------------------------------------------------------------------
local CDP = {}
CDP.__index = CDP

local SIGTERM, SIGKILL = 15, 9
local MAX_OUTQ = 4 * 1024 * 1024 -- more than this unsent = the pipe is wedged

function CDP.new()
    return setmetatable({
        next_id = 0, callbacks = {}, handlers = {}, chunks = {}, buf = ffi.new("uint8_t[?]", 262144),
        alive = false, out = "", last_rx = os.time(), last_tx = 0,
    }, CDP)
end

function CDP:start(launcher, env)
    pcall(function() C.signal(13, ffi.cast("kt_sighandler_t", 1)) end) -- SIGPIPE -> ignore
    local argv_strs = { "sh", launcher }
    local pid, rfd, wfd = ffiutil.runInSubProcess(function(_cpid, child_write_fd, child_read_fd)
        -- (runInSubProcess already did setpgid(0,0): the whole chromium tree is one killable process group)
        -- child: arrange fd 3 (chromium reads) and fd 4 (chromium writes), drop everything else
        C.dup2(child_read_fd, 100)
        C.dup2(child_write_fd, 101)
        C.dup2(100, 3)
        C.dup2(101, 4)
        for fd = 5, 1023 do C.close(fd) end
        pcall(function() C.prctl(1, 9, 0, 0, 0) end) -- PR_SET_PDEATHSIG=SIGKILL: die with KOReader (the sh/chromium exec chain)
        pcall(function() C.setpriority(0, 0, 0) end) -- undo runInSubProcess' nice 5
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

-- Claude on the PC: the same pipe, but the child relays it to tools/cc-bridge.py (GET /api/claudepc/pipe), which
-- runs a hidden Brave on the PC (Cloudflare stops claude.ai in the Kobo's own Chromium). The UI side is unchanged.
function CDP:startRemote(cc, logpath)
    pcall(function() C.signal(13, ffi.cast("kt_sighandler_t", 1)) end)
    local host, port, token = cc.host, tonumber(cc.port) or 8765, cc.token
    local pid, rfd, wfd = ffiutil.runInSubProcess(function(_cpid, child_write_fd, child_read_fd)
        pcall(function() C.prctl(1, 9, 0, 0, 0) end) -- die with KOReader
        local function why(msg) -- shown by the app's "Chromium stopped" screen and View log
            local f = logpath and io.open(logpath, "a")
            if f then f:write("PC bridge: " .. msg .. "\n"); f:close() end
        end
        why(string.format("connecting to %s:%d", host, port))
        local socket = require("socket")
        local s = socket.tcp()
        s:settimeout(20)
        local okc, cerr = s:connect(host, port)
        if not okc then return why("can't reach the PC (" .. tostring(cerr) .. "): is cc-bridge.py running?") end
        s:send("GET /api/claudepc/pipe HTTP/1.1\r\nHost: " .. host .. "\r\nAuthorization: Bearer " .. token .. "\r\n\r\n")
        s:settimeout(120) -- the PC may be starting its browser
        local line = s:receive("*l")
        if not (line and line:match("^HTTP/%S+ 200")) then
            return why("the PC answered " .. tostring(line) .. (tostring(line):match(" 404") and
                ": cc-bridge.py is older than this app, restart it on the PC" or ""))
        end
        repeat line = s:receive("*l") until not line or line == ""
        if not line then return why("the PC closed the connection (no Brave/Xvfb? see the bridge's output)") end
        why("connected: the browser runs on the PC")
        local buf = ffi.new("uint8_t[?]", 65536)
        local pipe = { getfd = function() return child_read_fd end, dirty = function() return false end }
        local function put(data) -- to the parent (blocking is fine here)
            local off = 0
            while off < #data do
                local n = tonumber(C.write(child_write_fd, ffi.cast("const char *", data) + off, #data - off))
                if n <= 0 then if ffi.errno() ~= 4 then return false end else off = off + n end
            end
            return true
        end
        while true do
            local ready = socket.select({ s, pipe }, nil, 60)
            for _, o in ipairs(ready or {}) do
                if o == s then
                    s:settimeout(0)
                    local data, err, part = s:receive(65536)
                    data = data or part
                    if data and #data > 0 and not put(data) then return end
                    if err == "closed" then return why("the PC closed the connection") end
                else
                    local n = tonumber(C.read(child_read_fd, buf, 65536))
                    if n == 0 or (n < 0 and ffi.errno() ~= 4) then return end
                    if n > 0 then
                        s:settimeout(30)
                        if not s:send(ffi.string(buf, n)) then return end
                    end
                end
            end
        end
    end, "bidi")
    if not pid then return false, tostring(rfd) end
    self.pid, self.rfd, self.wfd = pid, rfd, wfd
    for _, fd in ipairs({ rfd, wfd }) do
        local fl = C.fcntl(fd, C.F_GETFL)
        C.fcntl(fd, C.F_SETFL, ffi.new("int", bit.bor(fl, C.O_NONBLOCK)))
    end
    self.alive, self.remote = true, true
    self.last_rx = os.time()
    return true
end

-- Write as much of the queue as the pipe takes right now; never blocks.
function CDP:flush()
    while self.wfd and #self.out > 0 do
        local n = tonumber(C.write(self.wfd, self.out, #self.out))
        if n > 0 then
            self.out = (n < #self.out) and self.out:sub(n + 1) or ""
        else
            local e = ffi.errno()
            if n < 0 and e == 4 then -- EINTR: retry
            elseif n < 0 and e == 11 then -- EAGAIN: pipe full, try again on the next poll
                break
            else
                self.alive = false -- EPIPE etc.
                return false
            end
        end
    end
    if #self.out > MAX_OUTQ then self.wedged = true end
    return true
end

function CDP:send(method, params, cb, session)
    if not self.alive or not self.wfd then return nil end
    self.next_id = self.next_id + 1
    local msg = { id = self.next_id, method = method, params = params or {} }
    if session then msg.sessionId = session end
    if cb then self.callbacks[self.next_id] = cb end
    self.out = self.out .. rapidjson.encode(msg) .. "\0"
    self.last_tx = os.time()
    self:flush()
    return self.next_id
end

-- waitpid(WNOHANG); remembers the exit status.  Returns true once the child is gone.
function CDP:reap()
    if not self.pid then return true end
    if self.reaped then return true end
    local st = ffi.new("int[1]")
    local r = C.waitpid(self.pid, st, C.WNOHANG)
    if r == self.pid then
        self.reaped = true; self.status = st[0]
        return true
    elseif r == -1 then
        self.reaped = true
        return true
    end
    return false
end

-- Human readable exit reason, e.g. "killed by signal 9 (SIGKILL: probably out of memory)" or "exit code 1".
function CDP:exitReason()
    if not self.reaped or not self.status then return nil end
    local s = self.status
    local sig = bit.band(s, 0x7f)
    if sig == 0 then
        local code = bit.band(bit.rshift(s, 8), 0xff)
        if code == 0 then return "exited normally" end
        if code > 128 then return string.format("exit code %d (= signal %d)", code, code - 128) end
        return "exit code " .. code
    end
    local names = { [4] = "SIGILL", [6] = "SIGABRT", [7] = "SIGBUS", [9] = "SIGKILL", [11] = "SIGSEGV", [15] = "SIGTERM" }
    return string.format("killed by signal %d%s", sig, names[sig] and (" (" .. names[sig] .. ")") or "")
end

-- Read everything currently available; dispatch complete messages. Returns false once the pipe is dead.
function CDP:poll()
    if not self.rfd then return false end
    self:flush()
    local got_eof = false
    local msgs = {}
    local function drain()
        for _ = 1, 32 do
            local n = tonumber(C.read(self.rfd, self.buf, 262144))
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
            elseif n == 0 then
                got_eof = true
                return
            else
                local e = ffi.errno()
                if e ~= 11 and e ~= 4 then got_eof = true end
                return
            end
        end
    end
    drain()
    if not got_eof and self:reap() then -- process gone but a grandchild may still hold the pipe: take what is there, then stop
        drain()
        got_eof = true
    end
    for _, raw in ipairs(msgs) do
        local ok, m = pcall(rapidjson.decode, raw)
        if ok and type(m) == "table" then self:dispatch(m) else logger.warn("kt_chromium: bad CDP json") end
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
            if not ok then logger.err("kt_chromium cb:", err) end
        end
    elseif m.method then
        local h = self.handlers[m.method]
        if h then
            local ok, err = pcall(h, m.params or {}, m)
            if not ok then logger.err("kt_chromium event " .. m.method .. ":", err) end
        end
    end
end

-- True if we sent something >= `secs` ago and chromium has said nothing at all since.
function CDP:silentFor(secs)
    local now = os.time()
    return self.last_tx > self.last_rx and now - self.last_tx >= secs
end

function CDP:isRunning()
    return self.pid ~= nil and not self:reap()
end

function CDP:groupAlive()
    return self.pid ~= nil and C.kill(-self.pid, 0) == 0
end

-- Immediate, non-blocking: SIGKILL the whole process group (sh, chromium and, with CHROMIUM_MULTI, its children).
function CDP:killNow()
    self.alive = false
    if self.wfd then C.close(self.wfd); self.wfd = nil end
    if self.pid then
        C.kill(-self.pid, SIGKILL)
        self:reap()
    end
    if self.rfd then C.close(self.rfd); self.rfd = nil end
end

-- Non-blocking shutdown, driven by UIManager timers:
--   t=0     close fd 3 (clean EOF for chromium) and SIGTERM the process group (chromium.sh traps it to restore
--           resolv.conf);
--   t=2 s   SIGKILL the group if anything is left (works even when the pipe is wedged);
--   then    reap the child; on_done() is called once the group is gone (or after 3.5 s at the latest).
function CDP:shutdown(on_done)
    self.alive = false
    self.callbacks = {}
    if self.wfd then C.close(self.wfd); self.wfd = nil end
    local pid = self.pid
    local finished = false
    local function finish()
        if finished then return end
        finished = true
        if self.rfd then C.close(self.rfd); self.rfd = nil end
        self.pid = nil
        if on_done then on_done() end
    end
    if not pid then return finish() end
    if not self:reap() then C.kill(-pid, SIGTERM) end
    local ticks, killed = 0, false
    local function tick()
        ticks = ticks + 1
        local gone = self:reap() and not self:groupAlive()
        if gone then return finish() end
        if ticks >= 8 and not killed then -- 8 x 0.25 s = 2 s
            killed = true
            C.kill(-pid, SIGKILL)
        end
        if ticks >= 14 then -- 3.5 s: give up waiting (the SIGKILL has been sent; KOReader quitting reaps the rest)
            return finish()
        end
        UIManager:scheduleIn(0.25, tick)
    end
    tick()
end

---------------------------------------------------------------------------------------------------
-- Page image widget
---------------------------------------------------------------------------------------------------
local PageView = Widget:extend{ w = 0, h = 0, bb = nil, message = nil }
function PageView:getSize() return Geom:new{ w = self.w, h = self.h } end
-- The rectangle (relative to the view) used for the start-up / info message; refreshed on its own.
function PageView:messageRect()
    local mw = math.floor(self.w * 0.84)
    return Geom:new{ x = math.floor((self.w - mw) / 2), y = math.floor(self.h * 0.12), w = mw, h = math.floor(self.h * 0.6) }
end
function PageView:paintTo(bb, x, y)
    self.dimen = Geom:new{ x = x, y = y, w = self.w, h = self.h }
    bb:paintRect(x, y, self.w, self.h, Blitbuffer.COLOR_WHITE)
    if self.bb then
        bb:blitFrom(self.bb, x, y, 0, 0, math.min(self.w, self.bb:getWidth()), math.min(self.h, self.bb:getHeight()))
    end
    if self.message then
        local r = self:messageRect()
        local tbw = TextBoxWidget:new{
            text = self.message, face = Font:getFace("cfont", 26), width = r.w, height = r.h,
            height_adjust = true, height_overflow_show_ellipsis = true,
        }
        tbw:paintTo(bb, x + r.x, y + r.y)
        tbw:free()
    end
end
function PageView:setMessage(text) self.message = text end
function PageView:setImage(img)
    local old = self.bb
    self.bb = img
    if old and old ~= img then old:free() end
end

---------------------------------------------------------------------------------------------------
-- Browser UI
---------------------------------------------------------------------------------------------------
local Browser = InputContainer:extend{
    name = "kt_chromium_browser",
    covers_fullscreen = true,
}

function Browser:init()
    self.settings = self.settings
    local W, H = Screen:getWidth(), Screen:getHeight()
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    self.dsf = self.settings:readSetting("dsf") or 2
    self.lite = self.settings:readSetting("lite") == true
    self.shots = 0

    local function btn(text, cb) return { text = text, callback = cb } end
    local buttons
    if self.claude then
        -- Text view (default): the light client, the chat drawn by KOReader. Page view: screenshots of the page.
        self.text_mode = self.settings:readSetting("view") ~= "page"
        self.text_size = self.settings:readSetting("text_size") or 22
        self.follow = true
        buttons = {
            {
                btn("New", function() self:navigate(CLAUDE_HOME) end),
                btn("Chats", function() self:openChats() end),
                btn("Ask", function() self:promptAsk() end),
                btn("Wait", function() self:toggleWatch() end),
                btn("Earlier", function() self:loadOlder(6) end),
                btn("More", function() self:showClaudeMenu() end),
                btn("Exit", function() self:exit() end),
            },
            {
                { text = self.text_mode and "Page" or "Text", id = "view", callback = function() self:setTextMode(not self.text_mode) end },
                btn("Back", function() self:goHistory(-1) end),
                btn("Up", function() self:claudeScroll(-1) end),
                btn("Down", function() self:claudeScroll(1) end),
                btn("A-", function() self:claudeZoom(-1) end),
                btn("A+", function() self:claudeZoom(1) end),
                btn("Reload", function() self:reload() end),
            },
        }
        self.lite = false -- claude.ai is a JavaScript app: Lite mode would only show a blank page
    end
    self.toolbar = ButtonTable:new{
        width = W, show_parent = self, zero_sep = false,
        buttons = buttons or {
            {
                btn("Back", function() self:goHistory(-1) end),
                btn("Fwd", function() self:goHistory(1) end),
                btn("Reload", function() self:reload() end),
                btn("URL", function() self:promptURL() end),
                btn("Marks", function() self:showMarks() end),
                btn("Read", function() self:openLite() end),
                btn("Exit", function() self:exit() end),
            },
            {
                btn("Type", function() self:promptType() end),
                btn("Zoom-", function() self:zoom(-1) end),
                btn("Zoom+", function() self:zoom(1) end),
                btn("Up", function() self:scrollPage(-0.85) end),
                btn("Down", function() self:scrollPage(0.85) end),
                btn("Home", function() self:navigate(self:homeURL()) end),
                { text = self.lite and "Lite*" or "Lite", id = "lite", callback = function() self:setLite(not self.lite) end },
            },
        },
    }
    local tb_h = self.toolbar:getSize().h
    self.status_h = Screen:scaleBySize(34)
    self.status_text = TextWidget:new{
        text = "", face = Font:getFace("cfont", 18), width = W - Screen:scaleBySize(16), max_width = W - Screen:scaleBySize(16),
    }
    self.status_frame = FrameContainer:new{
        bordersize = 0, padding = 0, padding_left = Screen:scaleBySize(8), padding_top = Screen:scaleBySize(4),
        background = Blitbuffer.COLOR_WHITE, width = W, height = self.status_h, self.status_text,
    }
    self.view_w, self.view_h = W, H - tb_h - self.status_h
    self.page = PageView:new{ w = self.view_w, h = self.view_h }
    self.page_dimen = Geom:new{ x = 0, y = tb_h + self.status_h, w = self.view_w, h = self.view_h }
    self.status_dimen = Geom:new{ x = 0, y = tb_h, w = W, h = self.status_h }
    if self.claude then
        self.chat_pad = Screen:scaleBySize(10)
        self.chat_holder = FrameContainer:new{
            bordersize = 0, margin = 0, padding = self.chat_pad, background = Blitbuffer.COLOR_WHITE,
            width = self.view_w, height = self.view_h,
            Widget:new{ dimen = Geom:new{ w = self.view_w - 2 * self.chat_pad, h = self.view_h - 2 * self.chat_pad } },
        }
    end
    self.vgroup = VerticalGroup:new{ align = "left", self.toolbar, self.status_frame, self.page }
    self[1] = FrameContainer:new{
        bordersize = 0, padding = 0, margin = 0, background = Blitbuffer.COLOR_WHITE,
        width = W, height = H,
        self.vgroup,
    }
    local range = function() return self.page_dimen end
    self.ges_events = {
        TapPage = { GestureRange:new{ ges = "tap", range = range } },
        SwipePage = { GestureRange:new{ ges = "swipe", range = range } },
    }
    self.cdp = CDP.new()
    self.poll_fn = function() self:pollTick() end
    self.shot_fn = function() self:captureNow() end
    self.start_t = os.time()
    self.tmp = "/tmp/kt-chromium"
end

-- Claude app: where its browser runs. "pc" (the default once the Claude Code bridge is set up) or "kobo".
function Browser:onPC()
    local e = self.settings:readSetting("engine")
    if e == "kobo" then return false end
    return self:bridgeConf() ~= nil
end

function Browser:startOnPC()
    self.tmp = "/tmp/kt-claudeweb"
    lfs.mkdir(self.tmp)
    local lf = io.open(self:logPath(), "w"); if lf then lf:close() end
    local ok, err = self.cdp:startRemote(self:bridgeConf(), self:logPath())
    if not ok then
        UIManager:show(InfoMessage:new{ text = "Cannot reach the PC: " .. tostring(err) })
        return
    end
    self.stage = "connecting to the PC"
    self.start_t = os.time()
    self.starting = true
    self.dead, self.wedged, self.low_mem = false, false, false
    self.exit_shown = false
    self:updateProgress(true)
    return self:afterStart()
end

function Browser:logPath() return (os.getenv("KT_CHROMIUM_LOG")) or (self.tmp .. "/chromium.log") end

function Browser:setStatus(text)
    if text == self.status_last then return end
    self.status_last = text
    self.status_text:setText(text)
    UIManager:setDirty(self, function() return "fast", self.status_dimen end)
end

function Browser:updateStatus()
    if self.text_mode then return self:updateTextStatus() end
    local t = self.title and self.title ~= "" and self.title or ""
    local u = self.url or ""
    local s = (self.lite and "[lite] " or "") .. (self.loading and "Loading... " or "")
        .. (t ~= "" and (t .. "  -  ") or "") .. u
    if self.mem_mb then s = string.format("%dM  ", self.mem_mb) .. s end
    self:setStatus(s)
end

---------------------------------------------------------------------------------------------------
-- Process / session management
---------------------------------------------------------------------------------------------------
function Browser:start()
    if self.claude and self:onPC() then return self:startOnPC() end
    local launcher = findLauncher()
    if lfs.attributes(launcher, "mode") ~= "file" then
        UIManager:show(InfoMessage:new{ text = "Chromium not installed:\n" .. launcher })
        self:setStatus("Chromium not found: " .. launcher)
        return
    end
    self.tmp = os.getenv("CHROMIUM_TMP") or (launcher:match("desktop%.sh$") and "/tmp/kt-chromium-pc" or "/tmp/kt-chromium")
    if self.claude and not os.getenv("CHROMIUM_TMP") then self.tmp = self.tmp:gsub("kt%-chromium", "kt-claudeweb") end
    local env = { CHROMIUM_TMP = self.tmp }
    if self.settings:readSetting("multi") then env.CHROMIUM_MULTI = "1" end
    if self.claude and self.settings:readSetting("light") ~= false then
        env.CHROMIUM_EXTRA_FLAGS = ((os.getenv("CHROMIUM_EXTRA_FLAGS") or "") .. " " .. CLAUDE_LIGHT_FLAGS)
    end
    killStaleChromium(self.tmp)
    self.stage = "launching chromium.sh"
    local ok, err = self.cdp:start(launcher, env)
    if not ok then
        UIManager:show(InfoMessage:new{ text = "Cannot start Chromium: " .. tostring(err) })
        return
    end
    self.start_t = os.time()
    self.starting = true
    self.dead, self.wedged, self.low_mem = false, false, false
    self.exit_shown = false
    self:updateProgress(true)
    return self:afterStart()
end

function Browser:afterStart()
    local h = self.cdp.handlers
    h["Page.frameStartedLoading"] = function() self:onLoadStart() end
    h["Page.frameStoppedLoading"] = function() self:onLoadStop() end
    h["Page.loadEventFired"] = function() self:armShot(0.8) end
    h["Page.lifecycleEvent"] = function(p)
        if p.name == "networkIdle" then self.loading = false; self:armShot(0.4) end
    end
    h["Page.frameNavigated"] = function(p)
        if p.frame and not p.frame.parentId then self.url = p.frame.url; self:updateStatus() end
    end
    h["Page.navigatedWithinDocument"] = function(p)
        self.url = p.url; self.settle = 0
        self:loginCheck()
        self:armShot(0.8)
    end
    h["Page.javascriptDialogOpening"] = function(p)
        self.cdp:send("Page.handleJavaScriptDialog", { accept = true, promptText = p.defaultPrompt or "" }, nil, self.session)
        UIManager:show(InfoMessage:new{ text = (p.type or "dialog") .. ": " .. tostring(p.message or ""), timeout = 4 })
    end
    h["Target.targetCreated"] = function(p)
        -- popups / new tabs we did not ask for: close them, the page stays in our tab
        local ti = p.targetInfo
        if ti and ti.type == "page" and ti.targetId ~= self.target_id and self.target_id then
            self.cdp:send("Target.closeTarget", { targetId = ti.targetId })
        end
    end
    self:schedulePoll(0.3)
    self.cdp:send("Target.getTargets", {}, function(res)
        self.stage = "DevTools connected"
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
end

function Browser:fail(msg)
    logger.err("kt_chromium:", msg)
    self:setStatus("Error: " .. tostring(msg))
    UIManager:show(InfoMessage:new{ text = "Chromium: " .. tostring(msg), timeout = 6 })
end

function Browser:attach(tid)
    self.target_id = tid
    self.stage = "attaching to the page"
    self.cdp:send("Target.attachToTarget", { targetId = tid, flatten = true }, function(res, err)
        if not res then return self:fail("attach: " .. tostring(err)) end
        self.session = res.sessionId
        local s = self.session
        local c = self.cdp
        c:send("Page.enable", {}, nil, s)
        c:send("Page.setLifecycleEventsEnabled", { enabled = true }, nil, s)
        c:send("Emulation.setFocusEmulationEnabled", { enabled = true }, nil, s)
        c:send("Browser.setDownloadBehavior", { behavior = "deny" })
        c:send("Target.setDiscoverTargets", { discover = true })
        c:send("Page.addScriptToEvaluateOnNewDocument", { source = [[
            (function(){
              document.addEventListener('click', function(e){
                var a = e.target && e.target.closest && e.target.closest('a[target]');
                if (a) a.removeAttribute('target');
              }, true);
              window.open = function(u){ if (u) location.href = u; return null; };
            })();]] }, nil, s)
        if self.claude then
            c:send("Page.addScriptToEvaluateOnNewDocument", { source = CLAUDE_CALM_JS }, nil, s)
            c:send("Emulation.setEmulatedMedia", { features = { { name = "prefers-reduced-motion", value = "reduce" } } }, nil, s)
        end
        self:applyEmulation()
        self:applyLite()
        if self.settings:readSetting("ignore_certs") then
            c:send("Security.setIgnoreCertificateErrors", { ignore = true })
        end
        self.starting = false
        self.ready = true
        self.page:setMessage(self.text_mode and "Opening claude.ai..." or nil)
        local function go()
            local goto_url = self.pending_url or self:homeURL()
            self.pending_url = nil
            self:navigate(goto_url)
        end
        if self.cookie_file then self:restoreCookies(go) else go() end
    end)
end

function Browser:homeURL()
    local e = os.getenv("KT_CHROMIUM_HOME")
    if e and e ~= "" then return e end
    if self.claude then return CLAUDE_HOME end
    return self.settings:readSetting("home") or DEFAULT_HOME
end

function Browser:applyEmulation()
    if not self.session then return end
    local c, s = self.cdp, self.session
    local dsf = self.dsf
    if self.text_mode then
        dsf, self.css_w, self.css_h = 1, TEXT_VIEW_W, TEXT_VIEW_H
    else
        self.css_w = math.floor(self.view_w / self.dsf)
        self.css_h = math.floor(self.view_h / self.dsf)
    end
    local mobile = self.settings:readSetting("mobile") ~= false
    c:send("Emulation.setDeviceMetricsOverride", {
        width = self.css_w, height = self.css_h, deviceScaleFactor = dsf,
        -- mobile=false on purpose: the layout viewport is then exactly css_w wide (so Zoom +/- works and
        -- pages without a viewport meta are not shrunk to a 980px layout); "Mobile sites" only sets the UA.
        mobile = false, screenWidth = self.css_w, screenHeight = self.css_h,
    }, nil, s)
    c:send("Emulation.setUserAgentOverride", { userAgent = mobile and MOBILE_UA or "", acceptLanguage = "en-US,en" }, nil, s)
    c:send("Emulation.setEmulatedVisionDeficiency",
        { type = (self.settings:readSetting("grey") == true) and "achromatopsia" or "none" }, nil, s)
end

-- Lite mode: no script execution, no images/media (Network.setBlockedURLs).  Also used to switch it off again.
function Browser:applyLite()
    if not self.session then return end
    local c, s = self.cdp, self.session
    c:send("Emulation.setScriptExecutionDisabled", { value = self.lite and true or false }, nil, s)
    if self.lite then
        c:send("Network.enable", { maxTotalBufferSize = 262144, maxResourceBufferSize = 65536 }, nil, s)
        c:send("Network.setBlockedURLs", { urls = LITE_BLOCKED }, nil, s)
    else
        c:send("Network.setBlockedURLs", { urls = {} }, nil, s)
        c:send("Network.disable", {}, nil, s)
    end
end

function Browser:setLite(on)
    self.lite = on and true or false
    self.settings:saveSetting("lite", self.lite):flush()
    local b = self.toolbar:getButtonById("lite")
    if b then b:setText(self.lite and "Lite*" or "Lite", b.width) ; UIManager:setDirty(self, function() return "ui", b.dimen end) end
    if not self.ready then self:updateStatus(); return end
    self:applyLite()
    self:updateStatus()
    UIManager:show(InfoMessage:new{
        text = self.lite and "Lite mode ON\nno JavaScript, no images/media" or "Lite mode OFF", timeout = 2 })
    self:reload()
end

function Browser:schedulePoll(delay)
    UIManager:unschedule(self.poll_fn)
    UIManager:scheduleIn(delay, self.poll_fn)
end

function Browser:pollTick()
    if self.closing or self.restarting then return end
    local alive = self.cdp:poll()
    self:watchMemory()
    if not alive then
        if not self.dead then self:onDied() end
        return
    end
    if self.starting then self:updateProgress() end
    -- wedge detection: requests outstanding but nothing received for a minute (or the write queue overflowed)
    local stuck = self.cdp.wedged or (not self.starting and self.cdp:silentFor(60))
    if stuck and not self.wedged then
        self.wedged = true
        self:setStatus("Chromium is not responding - tap Reload to restart it (or Exit)")
    elseif not stuck then
        self.wedged = false
    end
    local busy = self.starting or self.loading or self.shot_inflight or next(self.cdp.callbacks) ~= nil
    self:schedulePoll(busy and 0.25 or 1.5)
end

-- Start-up progress screen: elapsed seconds, what we are waiting for, memory, last log line.
function Browser:updateProgress(force)
    local el = os.time() - (self.start_t or os.time())
    if not force and el == self.progress_el then return end
    self.progress_el = el
    local lines = {
        "Starting Chromium...", "",
        string.format("Elapsed: %d s", el),
        "First start can take ~1 min",
        "(cold read of the 146 MB engine from flash)", "",
        "Step: " .. tostring(self.stage or "?"),
    }
    local mb = memAvailableMB()
    if mb then lines[#lines + 1] = string.format("Memory available: %d MB", mb) end
    local tail = readTail(self:logPath(), 3000)
    local ll = ""
    for l in (tail or ""):gmatch("[^\n]+") do if not l:find("^==") then ll = l end end
    if ll ~= "" then lines[#lines + 1] = "Log: " .. ll:sub(1, 90) end
    if el >= 150 then
        lines[#lines + 1] = ""
        lines[#lines + 1] = "Taking unusually long. See Log, or Exit."
    end
    self.page:setMessage(table.concat(lines, "\n"))
    local r = self.page:messageRect()
    local pd = self.page_dimen
    UIManager:setDirty(self, function() return "ui", Geom:new{ x = pd.x + r.x, y = pd.y + r.y, w = r.w, h = r.h } end)
    if force or el % 10 == 0 then self:setStatus("Starting Chromium... " .. el .. " s") end
end

---------------------------------------------------------------------------------------------------
-- Memory watch: the 4.9 kernel's OOM killer would rather take KOReader than Chromium without chromium.sh's
-- oom_score_adj; park the page on about:blank and warn before it comes to that.
---------------------------------------------------------------------------------------------------
function Browser:lowMemMessage(mb)
    return string.format("Low memory: %d MB available (limit %d MB).\n\nThe page was unloaded to keep KOReader alive. "
        .. "Turn on Lite mode (no JavaScript/images) or visit a lighter page.", mb, LOW_MEM_MB)
end

function Browser:watchMemory()
    local mb = memAvailableMB()
    self.mem_mb = mb
    if not mb then return end
    if mb >= RECOVER_MEM_MB then self.low_mem = false; return end
    if mb >= LOW_MEM_MB or self.low_mem then return end
    self.low_mem = true
    logger.warn("kt_chromium: low memory", mb)
    if self.ready then
        self.cdp:send("Page.stopLoading", {}, nil, self.session)
        self.cdp:send("Page.navigate", { url = "about:blank" }, nil, self.session)
        self.url, self.title, self.loading = "about:blank", "", false
        self:armShot(0.5)
    end
    self:setStatus(string.format("LOW MEMORY: %d MB available - page unloaded", mb))
    UIManager:show(InfoMessage:new{ text = self:lowMemMessage(mb) })
end

-- Process ended without us asking: say why, with the last log lines.
function Browser:onDied()
    self.dead = true
    self.ready = false
    local was_starting = self.starting
    self.starting = false
    self.page:setMessage(nil)
    if self.claude then self:showView("page") end
    self:setStatus("Chromium exited - tap Reload to restart")
    UIManager:setDirty(self, function() return "ui", self.page_dimen end)
    -- the exit status is usually available a moment later
    UIManager:scheduleIn(0.4, function()
        if self.closing or self.exit_shown then return end
        self.exit_shown = true
        self.cdp:reap()
        local reason = self.cdp:exitReason() or "exit status unknown"
        local hint = ""
        if reason:find("SIGKILL", 1, true) or reason:find("signal 9", 1, true) then
            hint = "\nProbably the out-of-memory killer. Turn on Lite mode, then Reload."
        end
        local tail = lastLines(denoise(readTail(self:logPath(), 16000) or ""), 20)
        self:showText("Chromium: " .. reason .. (was_starting and " (while starting)" or ""),
            "Last log lines (" .. self:logPath() .. "):\n" .. (tail ~= "" and tail or "(empty)")
            .. "\n\n== " .. reason .. " ==" .. hint)
    end)
end

-- Scrollable monospace viewer (starts at the bottom, where the news is).
function Browser:showText(title, text)
    local ok = pcall(function()
        local TextViewer = require("ui/widget/textviewer")
        local v = TextViewer:new{ title = title, text = text, text_type = "code", justified = false }
        pcall(function() v.scroll_widget:scrollToBottom() end)
        UIManager:show(v)
    end)
    if not ok then UIManager:show(InfoMessage:new{ text = title .. "\n" .. text:sub(-600) }) end
end

function Browser:showLog()
    local path = self:logPath()
    local text = denoise(readTail(path, LOG_TAIL_BYTES))
    if text == "" then text = "(no log yet)\n" .. path end
    local mb = memAvailableMB()
    text = text .. (text:sub(-1) == "\n" and "" or "\n") .. string.format("-- %s | MemAvailable %s MB%s --",
        os.date("%H:%M:%S"), mb and string.format("%d", mb) or "?", self.lite and " | lite" or "")
    self:showText("chromium.log (tail)", text)
end

---------------------------------------------------------------------------------------------------
-- Navigation and screenshots
---------------------------------------------------------------------------------------------------
-- Replace the chromium process: asynchronous (the old one is TERM/KILLed on timers), then start() again.
function Browser:restart(url)
    if self.restarting or self.closing then return end
    self.restarting = true
    self.ready, self.starting = false, false
    UIManager:unschedule(self.poll_fn)
    UIManager:unschedule(self.shot_fn)
    self.page:setImage(nil)
    self.page:setMessage("Restarting Chromium...")
    if self.claude then self:showView("page") end
    UIManager:setDirty(self, function() return "ui", self.page_dimen end)
    self:setStatus("Restarting Chromium...")
    local old = self.cdp
    old:shutdown(function()
        self.restarting = false
        if self.closing then return end
        self.cdp = CDP.new()
        self.session, self.target_id, self.ready = nil, nil, false
        self.shot_inflight, self.shot_again, self.loading = false, false, false
        self.pending_url = self.pending_url or url
        self:start()
    end)
end

function Browser:ensureRunning(action)
    if self.restarting then
        self:setStatus("Chromium is restarting...")
        return false
    end
    if self.dead or self.wedged then
        self:restart(self.url)
        return false
    end
    if not self.ready then
        self:setStatus("Chromium is still starting...")
        return false
    end
    return true
end

function Browser:normalizeURL(text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil end
    if text:match("^%a[%w+.-]*://") or text:match("^about:") or text:match("^data:") or text:match("^file:") then
        return text
    end
    if not text:find("%s") and (text:find("%.") or text:match("^localhost")) then
        return "http://" .. text:gsub("^http://", "")
    end
    local q = text:gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end)
    return (self.settings:readSetting("search") or DEFAULT_SEARCH):gsub("%%s", (q:gsub("%%", "%%%%")))
end

function Browser:navigate(url)
    url = self:normalizeURL(url)
    if not url then return end
    if url ~= "about:blank" then
        local mb = memAvailableMB()
        if mb and mb < LOW_MEM_MB then
            self.low_mem = true
            UIManager:show(InfoMessage:new{ text = self:lowMemMessage(mb) })
            return
        end
    end
    if not self:ensureRunning() then self.pending_url = url; return end
    self.url = url; self.title = ""
    self.settle = 0
    self.loading = true
    self.load_t = os.time()
    self:updateStatus()
    self.cdp:send("Page.navigate", { url = url }, function(res, err)
        if err then return self:fail(err) end
        if res and res.errorText then
            self.loading = false
            self:setStatus("Failed: " .. res.errorText .. "  " .. url)
            UIManager:show(InfoMessage:new{ text = "Could not load page:\n" .. res.errorText .. "\n" .. url, timeout = 6 })
            self:armShot(0.3) -- show the browser's error page
        end
    end, self.session)
    self:armShot(25) -- safety net if no load events arrive
    self:schedulePoll(0.2)
end

function Browser:reload()
    if self.ready and self.cdp:silentFor(15) then self.wedged = true end -- a second tap on Reload restarts a hung chromium
    if not self:ensureRunning() then return end
    self.loading = true
    self:updateStatus()
    self.cdp:send("Page.reload", {}, nil, self.session)
    self:armShot(25)
    self:schedulePoll(0.2)
end

function Browser:goHistory(delta)
    if not self:ensureRunning() then return end
    self.cdp:send("Page.getNavigationHistory", {}, function(res)
        if not res then return end
        local e = res.entries[res.currentIndex + 1 + delta]
        if not e then
            UIManager:show(InfoMessage:new{ text = delta < 0 and "No previous page" or "No next page", timeout = 1 })
            return
        end
        self.loading = true
        self:updateStatus()
        self.cdp:send("Page.navigateToHistoryEntry", { entryId = e.id }, nil, self.session)
        self:armShot(25)
    end, self.session)
    self:schedulePoll(0.2)
end

function Browser:onLoadStart()
    self.settle = 0
    self.loading = true
    self.load_t = os.time()
    self:armShot(25)
    self:updateStatus()
end

function Browser:onLoadStop()
    self.loading = false
    self:loginCheck()
    self:armShot(1.0)
    if self.cookie_file then self:saveCookiesSoon() end
end

function Browser:armShot(delay)
    UIManager:unschedule(self.shot_fn)
    UIManager:scheduleIn(delay, self.shot_fn)
    self:schedulePoll(0.25)
end

function Browser:captureNow()
    if not self.ready then return end
    if self.text_mode then return self:scrapeNow() end
    if self.shot_inflight then self.shot_again = true; return end
    self.shot_inflight = true
    self.loading = false
    local fmt = self.settings:readSetting("format") or "png"
    local params = { format = fmt, optimizeForSpeed = true, fromSurface = true }
    if fmt == "jpeg" then params.quality = 80 end
    self.cdp:send("Page.captureScreenshot", params, function(res, err)
        self.shot_inflight = false
        if self.shot_again then self.shot_again = false; self:armShot(0.3) end
        if not res then
            logger.warn("kt_chromium: screenshot failed", err)
            self:setStatus("Screenshot failed: " .. tostring(err))
            return
        end
        self:showShot(res.data)
    end, self.session)
end

function Browser:showShot(b64)
    local w = self.watch
    if w then
        if w.last == b64 then -- unchanged page: no decode, no e-ink refresh
            w.same = w.same + 1
            if w.same >= 2 and os.time() - w.t0 >= 8 then
                self:stopWatch("Claude has finished. Read shows the chat as text.")
                UIManager:setDirty(self, function() return "full", self.page_dimen end)
            end
            return
        end
        w.same, w.last = 0, b64
    end
    local mime = require("mime")
    local data = mime.unb64(b64)
    local RenderImage = require("ui/renderimage")
    local img = data and RenderImage:renderImageData(data, #data)
    if not img then
        self:setStatus("Could not decode screenshot")
        return
    end
    self.page:setImage(img)
    self.shots = self.shots + 1
    local mode = (self.shots % 8 == 0) and "full" or "ui"
    UIManager:setDirty(self, function() return mode, self.page_dimen, true end)
    -- refresh title / url / history state
    self.cdp:send("Page.getNavigationHistory", {}, function(res)
        if not res then return end
        local e = res.entries[res.currentIndex + 1]
        if e then self.url = e.url; self.title = e.title end
        self:updateStatus()
    end, self.session)
end

function Browser:scrollPage(frac)
    if not self:ensureRunning() then return end
    local dy = math.floor(frac * self.css_h)
    self.cdp:send("Input.dispatchMouseEvent", {
        type = "mouseWheel", x = math.floor(self.css_w / 2), y = math.floor(self.css_h / 2), deltaX = 0, deltaY = dy,
    }, nil, self.session)
    self:armShot(0.5)
end

function Browser:onSwipePage(_arg, ges)
    if not self.ready or self.text_mode then return true end
    local d = ges.direction
    local dist = (ges.distance or 300) / self.dsf
    local dx, dy = 0, 0
    if d == "north" or d == "northeast" or d == "northwest" then dy = dist
    elseif d == "south" or d == "southeast" or d == "southwest" then dy = -dist
    elseif d == "west" then dx = dist
    elseif d == "east" then dx = -dist end
    if dx == 0 and dy == 0 then return true end
    self.cdp:send("Input.dispatchMouseEvent", {
        type = "mouseWheel", x = math.floor(self.css_w / 2), y = math.floor(self.css_h / 2),
        deltaX = math.floor(dx), deltaY = math.floor(dy),
    }, nil, self.session)
    self:armShot(0.5)
    return true
end

function Browser:onTapPage(_arg, ges)
    if not self.ready or self.text_mode then return true end
    local x = (ges.pos.x - self.page_dimen.x) / self.dsf
    local y = (ges.pos.y - self.page_dimen.y) / self.dsf
    local c, s = self.cdp, self.session
    c:send("Input.dispatchMouseEvent", { type = "mouseMoved", x = x, y = y }, nil, s)
    c:send("Input.dispatchMouseEvent", { type = "mousePressed", x = x, y = y, button = "left", clickCount = 1 }, nil, s)
    c:send("Input.dispatchMouseEvent", { type = "mouseReleased", x = x, y = y, button = "left", clickCount = 1 }, nil, s)
    -- did the click focus a text field? then offer the keyboard right away
    c:send("Runtime.evaluate", { returnByValue = true, expression = [[
        (function(){var e=document.activeElement; if(!e) return null;
          var t=(e.tagName||'').toLowerCase();
          if(t=='textarea') return {v:e.value,k:'textarea'};
          if(t=='input'){var ty=(e.type||'text').toLowerCase();
            if(['checkbox','radio','button','submit','reset','image','file','range','color'].indexOf(ty)>=0) return null;
            return {v:e.value,k:ty};}
          if(e.isContentEditable) return {v:e.innerText,k:'editable'};
          return null;})()]] }, function(res)
        local v = res and res.result and res.result.value
        if type(v) == "table" then self:promptType(v.v, v.k) end
    end, s)
    self:armShot(1.2)
    return true
end

function Browser:zoom(dir)
    local idx = 1
    for i, v in ipairs(DSF_STEPS) do if v == self.dsf then idx = i end end
    idx = math.max(1, math.min(#DSF_STEPS, idx + dir))
    if DSF_STEPS[idx] == self.dsf then
        UIManager:show(InfoMessage:new{ text = "Zoom limit", timeout = 1 })
        return
    end
    self.dsf = DSF_STEPS[idx]
    self.settings:saveSetting("dsf", self.dsf):flush()
    if not self:ensureRunning() then return end
    self:applyEmulation()
    self:setStatus(string.format("Zoom x%.2f", self.dsf))
    self:armShot(0.8)
end

---------------------------------------------------------------------------------------------------
-- Dialogs: URL, text entry, bookmarks, settings
---------------------------------------------------------------------------------------------------
function Browser:inputDialog(o)
    local InputDialog = require("ui/widget/inputdialog")
    local dlg
    local function done(fn)
        return function()
            local t = dlg:getInputText()
            UIManager:close(dlg)
            fn(t)
        end
    end
    local row = { { text = "Cancel", id = "close", callback = function() UIManager:close(dlg) end } }
    for _, b in ipairs(o.buttons) do
        row[#row + 1] = { text = b.text, is_enter_default = b.default, callback = done(b.fn) }
    end
    dlg = InputDialog:new{ title = o.title, input = o.input or "", input_hint = o.hint, buttons = { row },
        allow_newline = o.multiline }
    UIManager:show(dlg)
    dlg:onShowKeyboard()
end

function Browser:promptURL(prefill)
    if self.dead or self.wedged then return self:ensureRunning() end
    self:inputDialog{
        title = "Address or search", input = prefill or "", hint = self.url or "example.com or search terms",
        buttons = {
            { text = "Edit current", fn = function() UIManager:nextTick(function() self:promptURL(self.url or "") end) end },
            { text = "Go", default = true, fn = function(t) self:navigate(t) end },
        },
    }
end

function Browser:pressEnter()
    local c, s = self.cdp, self.session
    local k = { key = "Enter", code = "Enter", windowsVirtualKeyCode = 13, nativeVirtualKeyCode = 13 }
    c:send("Input.dispatchKeyEvent", { type = "keyDown", key = k.key, code = k.code,
        windowsVirtualKeyCode = 13, nativeVirtualKeyCode = 13, text = "\r" }, nil, s)
    c:send("Input.dispatchKeyEvent", { type = "keyUp", key = k.key, code = k.code,
        windowsVirtualKeyCode = 13, nativeVirtualKeyCode = 13 }, nil, s)
end

function Browser:promptType(initial, kind)
    if not self:ensureRunning() then return end
    local function insert(text, replace, enter)
        local c, s = self.cdp, self.session
        if replace then
            c:send("Runtime.evaluate", { expression = [[(function(){var e=document.activeElement;
                if(e&&e.select){e.select();} else {document.execCommand('selectAll');}})()]] }, nil, s)
        end
        if text ~= "" then c:send("Input.insertText", { text = text }, nil, s)
        elseif replace then c:send("Runtime.evaluate", { expression = "document.execCommand('delete')" }, nil, s) end
        if enter then self:pressEnter() end
        self:armShot(enter and 1.5 or 0.8)
    end
    local buttons
    if initial ~= nil then -- editing an existing field value: replace it
        buttons = {
            { text = "Set", fn = function(t) insert(t, true, false) end },
            { text = "Set + Enter", default = true, fn = function(t) insert(t, true, true) end },
        }
    else
        buttons = {
            { text = "Insert", fn = function(t) insert(t, false, false) end },
            { text = "Insert + Enter", default = true, fn = function(t) insert(t, false, true) end },
        }
    end
    self:inputDialog{ title = kind and ("Text field (" .. kind .. ")") or "Type into focused field",
        input = initial or "", buttons = buttons, multiline = (kind == "textarea" or kind == "editable") }
end

-- Open the current page in the fast Lite Web reader (no JS, paged), on top of Chromium.
function Browser:openLite()
    local fn = rawget(_G, "KT_APPS") and _G.KT_APPS.liteweb
    if not fn then
        UIManager:show(InfoMessage:new{ text = "Lite Web is not installed." })
        return
    end
    fn(function() end, self.url)
end

function Browser:bookmarks() return self.settings:readSetting("bookmarks") or {} end

function Browser:showMarks()
    local Menu = require("ui/widget/menu")
    local ConfirmBox = require("ui/widget/confirmbox")
    local menu
    local function onoff(key, default)
        local v = self.settings:readSetting(key)
        if v == nil then v = default end
        return v
    end
    local function toggle(key, default)
        self.settings:saveSetting(key, not onoff(key, default)):flush()
    end
    local function build()
        local items = {
            { text = "+ Add current page", callback = function()
                local bm = self:bookmarks()
                bm[#bm + 1] = { title = (self.title ~= "" and self.title or self.url) or "?", url = self.url }
                self.settings:saveSetting("bookmarks", bm):flush()
                UIManager:close(menu); self:showMarks()
            end },
            { text = "Set current page as Home", callback = function()
                self.settings:saveSetting("home", self.url):flush()
                UIManager:show(InfoMessage:new{ text = "Home set:\n" .. tostring(self.url), timeout = 2 })
            end },
            { text = "Lite mode (no JS, no images): " .. (self.lite and "on" or "off"), callback = function()
                UIManager:close(menu); self:setLite(not self.lite)
            end },
            { text = "View Chromium log", callback = function() UIManager:close(menu); self:showLog() end },
            { text = string.format("Memory available: %s MB (warn < %d)",
                memAvailableMB() and string.format("%d", memAvailableMB()) or "?", LOW_MEM_MB) },
            { text = "Greyscale rendering: " .. (onoff("grey", false) and "on" or "off"), callback = function()
                toggle("grey", false); self:applyEmulation(); self:armShot(0.5)
                UIManager:close(menu); self:showMarks()
            end },
            { text = "Mobile sites: " .. (onoff("mobile", true) and "on" or "off"), callback = function()
                toggle("mobile", true); self:applyEmulation(); self:reload()
                UIManager:close(menu); self:showMarks()
            end },
            { text = "Screenshot format: " .. (self.settings:readSetting("format") or "png"), callback = function()
                self.settings:saveSetting("format", (self.settings:readSetting("format") or "png") == "png" and "jpeg" or "png"):flush()
                UIManager:close(menu); self:showMarks()
            end },
            { text = "Ignore SSL errors (e.g. wrong clock): " .. (onoff("ignore_certs", false) and "on" or "off"), callback = function()
                toggle("ignore_certs", false)
                if self.ready then
                    self.cdp:send("Security.setIgnoreCertificateErrors", { ignore = onoff("ignore_certs", false) })
                end
                UIManager:close(menu); self:showMarks()
            end },
        }
        for i, b in ipairs(self:bookmarks()) do
            items[#items + 1] = {
                text = b.title, mandatory = (b.url or ""):gsub("^https?://", ""):sub(1, 38),
                callback = function() UIManager:close(menu); self:navigate(b.url) end,
                hold_callback = function()
                    UIManager:show(ConfirmBox:new{ text = "Delete bookmark?\n" .. b.title, ok_callback = function()
                        local bm = self:bookmarks(); table.remove(bm, i)
                        self.settings:saveSetting("bookmarks", bm):flush()
                        UIManager:close(menu); self:showMarks()
                    end })
                end,
            }
        end
        return items
    end
    menu = Menu:new{
        title = "Bookmarks & settings (hold = delete)", item_table = build(),
        width = Screen:getWidth(), height = Screen:getHeight(), is_borderless = true, is_popout = false,
        is_enable_shortcut = false, items_per_page = 9,
        close_callback = function() UIManager:close(menu) end,
    }
    menu.onMenuSelect = function(_self, item) if item.callback then item.callback() end return true end
    menu.onMenuHold = function(_self, item) if item.hold_callback then item.hold_callback() end return true end
    UIManager:show(menu)
end

-- Exit never blocks and never leaves chromium behind: fd 3 is closed + SIGTERM to the process group at once,
-- SIGKILL after 2 s (timers, see CDP:shutdown), whether or not the pipe still works; only then KOReader quits.
function Browser:exit()
    if self.closing then return end
    if self.cookie_file and self.ready and not self.dead and not self.exit_saving then
        self.exit_saving = true
        local done = false
        local function go() if done then return end done = true; self:exit() end
        self:stopWatch(nil)
        self:setStatus("Saving your sign-in...")
        self:saveCookies(go)
        UIManager:scheduleIn(2, go)
        return
    end
    self.closing = true
    if self.watch_fn then UIManager:unschedule(self.watch_fn) end
    UIManager:unschedule(self.poll_fn)
    UIManager:unschedule(self.shot_fn)
    self.page:setMessage("Closing Chromium...")
    UIManager:setDirty(self, function() return "ui", self.page_dimen end)
    self:setStatus("Closing Chromium...")
    self.cdp:shutdown(function()
        if self.page.bb then self.page:setImage(nil) end
        UIManager:close(self)
        if self.on_close then self.on_close() end
    end)
end

-- Last-resort cleanup if KOReader goes away by another route (menu Exit/Restart, widget closed).
function Browser:onCloseWidget()
    if self.cdp and self.cdp.pid then pcall(function() self.cdp:killNow() end) end
end
function Browser:onExit()
    if self.cdp and self.cdp.pid then pcall(function() self.cdp:killNow() end) end
end

---------------------------------------------------------------------------------------------------
-- Claude app: claude.ai with the person's own account. Everything goes through the real page, driven by
-- the person's taps: Ask types their message into Claude's box and presses Enter, Wait keeps the
-- screenshot fresh while the answer is written, Read shows the page's text in a crisp viewer.
-- The sign-in (claude.ai / anthropic.com cookies) is kept in <dataDir>/cookies.json between starts.
---------------------------------------------------------------------------------------------------
local function cookieWanted(domain)
    domain = (type(domain) == "string" and domain or ""):gsub("^%.", "")
    for _, d in ipairs(CLAUDE_COOKIE_DOMAINS) do
        if domain == d or domain:sub(-(#d + 1)) == "." .. d then return true end
    end
    return false
end

function Browser:saveCookies(cb)
    if not (self.cookie_file and self.ready) then if cb then cb() end return end
    self.cdp:send("Storage.getCookies", {}, function(res, err)
        if res and type(res.cookies) == "table" then
            local keep = {}
            for _, ck in ipairs(res.cookies) do
                if type(ck) == "table" and cookieWanted(ck.domain) then keep[#keep + 1] = ck end
            end
            local tmp = self.cookie_file .. ".tmp"
            local f = io.open(tmp, "w")
            if f then
                f:write(#keep > 0 and rapidjson.encode(keep) or "[]")
                f:close()
                os.rename(tmp, self.cookie_file)
            end
        elseif err then
            logger.warn("kt_chromium claude: getCookies", err)
        end
        if cb then cb() end
    end)
    self:schedulePoll(0.25)
end

function Browser:saveCookiesSoon()
    local now = os.time()
    if self.cookies_t and now - self.cookies_t < 20 then return end
    self.cookies_t = now
    self:saveCookies()
end

-- The PC's claude.ai sign-in through tools/cc-bridge.py (address + token from the Claude Code app's settings).
function Browser:bridgeConf()
    local KT = package.loaded["kt_common"]
    if not (KT and KT.dataDir) then return nil end
    local ok, cc = pcall(function()
        return require("luasettings"):open(KT.dataDir("ccremote") .. "/settings.lua"):readSetting("bridge")
    end)
    if not ok or type(cc) ~= "table" or (cc.host or "") == "" or (cc.token or "") == "" then return nil end
    return cc
end

function Browser:signInFromPC(quiet)
    local cc = self:bridgeConf()
    if not cc then
        if not quiet then UIManager:show(InfoMessage:new{ text = "Set up the bridge first: Claude Code app > Settings "
            .. "(the PC's address and token). On the PC run python3 tools/cc-bridge.py." }) end
        return
    end
    local K = require("ktkit")
    local msg = InfoMessage:new{ text = "Getting the claude.ai sign-in from the PC..." }
    UIManager:show(msg); UIManager:forceRePaint()
    local body, err = K.fetch(string.format("http://%s:%d/api/claude/cookies", cc.host, tonumber(cc.port) or 8765),
        { Authorization = "Bearer " .. cc.token })
    UIManager:close(msg)
    local ok, d = pcall(rapidjson.decode, body or "")
    if not ok or type(d) ~= "table" or d.ok ~= true or type(d.cookies) ~= "table" then
        local why = (ok and type(d) == "table" and d.error) or err or "no answer"
        logger.warn("kt_chromium claude: sign-in from PC", why)
        if not quiet then UIManager:show(InfoMessage:new{ text = "Couldn't get the sign-in from the PC:\n" .. tostring(why) }) end
        return
    end
    local f = io.open(self.cookie_file .. ".tmp", "w")
    if not f then return end
    f:write(rapidjson.encode(d.cookies)); f:close()
    os.rename(self.cookie_file .. ".tmp", self.cookie_file)
    if not self.ready then return end -- the start restores it
    self:restoreCookies(function()
        self.cookies_t = nil
        UIManager:show(InfoMessage:new{ text = "Signed in with the PC's claude.ai account.", timeout = 3 })
        self:navigate(CLAUDE_HOME)
    end)
end

function Browser:restoreCookies(cb)
    local list
    local f = io.open(self.cookie_file, "r")
    if f then
        local ok, d = pcall(rapidjson.decode, f:read("*a") or "")
        f:close()
        if ok and type(d) == "table" then list = d end
    end
    local params, now = {}, os.time()
    for _, ck in ipairs(list or {}) do
        if type(ck) == "table" and type(ck.name) == "string" and type(ck.value) == "string" and cookieWanted(ck.domain) then
            local exp = tonumber(ck.expires)
            if not (exp and exp > 0 and exp < now) then
                local p = { name = ck.name, value = ck.value, domain = ck.domain,
                    path = type(ck.path) == "string" and ck.path or "/", secure = ck.secure == true, httpOnly = ck.httpOnly == true }
                if exp and exp > 0 then p.expires = exp end
                for _, k in ipairs({ "sameSite", "priority", "sourceScheme" }) do
                    if type(ck[k]) == "string" then p[k] = ck[k] end
                end
                if type(ck.sourcePort) == "number" then p.sourcePort = ck.sourcePort end
                if type(ck.partitionKey) == "table" then p.partitionKey = ck.partitionKey end
                params[#params + 1] = p
            end
        end
    end
    if #params == 0 then return cb() end
    local done = false
    local function go() if done then return end done = true; cb() end
    self.cdp:send("Storage.setCookies", { cookies = params }, function(_, err)
        if err then logger.warn("kt_chromium claude: setCookies", err) end
        go()
    end)
    UIManager:scheduleIn(5, go) -- never hang the start on it
    self:schedulePoll(0.25)
end

function Browser:signOut()
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = "Sign out of claude.ai on this Kobo?\n\nThe saved sign-in is deleted. Your chats stay in your Claude account.",
        ok_text = "Sign out",
        ok_callback = function()
            os.remove(self.cookie_file)
            if self.ready then
                self.cdp:send("Storage.clearCookies", {})
                for _, o in ipairs({ "https://claude.ai", "https://claude.com", "https://www.anthropic.com" }) do
                    self.cdp:send("Storage.clearDataForOrigin", { origin = o, storageTypes = "all" })
                end
                self.cookies_t = nil
                self:navigate(CLAUDE_HOME)
            end
            UIManager:show(InfoMessage:new{ text = "Signed out on this Kobo.", timeout = 3 })
        end,
    })
end

-- The message box on claude.ai: a ProseMirror contenteditable (or a textarea on some pages).
local CLAUDE_FOCUS_JS = [[
(function(){
  var e = document.querySelector('[data-testid="chat-input"][contenteditable="true"]')
       || document.querySelector('div.ProseMirror[contenteditable="true"]')
       || document.querySelector('[contenteditable="true"][role="textbox"]')
       || document.querySelector('fieldset [contenteditable="true"]')
       || document.querySelector('[contenteditable="true"]')
       || document.querySelector('textarea');
  if (!e) return false;
  e.scrollIntoView({block: 'center'});
  e.focus();
  if (e.tagName === 'TEXTAREA') { e.select(); } else { document.execCommand('selectAll'); }
  return true;
})()]]

function Browser:promptAsk()
    if not self:ensureRunning() then return end
    self:inputDialog{
        title = "Message Claude", input = self.ask_draft or "", hint = "Your message", multiline = true,
        buttons = {
            { text = "Keep draft", fn = function(t) self.ask_draft = t end },
            { text = "Send", default = true, fn = function(t) self:sendAsk(t) end },
        },
    }
end

function Browser:sendAsk(text)
    text = ((text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    if text == "" then return end
    if not self:ensureRunning() then self.ask_draft = text; return end
    self.ask_draft = text -- kept until it is in Claude's box
    local c, s = self.cdp, self.session
    c:send("Runtime.evaluate", { returnByValue = true, expression = CLAUDE_FOCUS_JS }, function(res)
        if not (res and res.result and res.result.value == true) then
            UIManager:show(InfoMessage:new{ text = "Claude's message box isn't on this page.\n"
                .. "Tap New for a new chat, or open a chat from Chats. Your message is kept: tap Ask again.", timeout = 6 })
            return
        end
        c:send("Input.insertText", { text = text }, function(_, err)
            if err then return self:setStatus("Typing failed: " .. tostring(err)) end
            self.ask_draft = nil
            self:pressEnter()
            self.follow = true
            self:watchReply()
        end, s)
        self:schedulePoll(0.25)
    end, s)
    self:schedulePoll(0.25)
end

function Browser:watchReply()
    self.watch_fn = self.watch_fn or function() self:watchTick() end
    UIManager:unschedule(self.watch_fn)
    self.watch = { t0 = os.time(), same = 0 }
    self:setStatus("Waiting for Claude... (tap Wait to stop)")
    UIManager:scheduleIn(1.5, self.watch_fn)
end

function Browser:stopWatch(msg)
    local was = self.watch
    self.watch = nil
    if self.watch_fn then UIManager:unschedule(self.watch_fn) end
    if msg then self:setStatus(msg) end
    -- text view: while watching only the last messages were read; read the whole chat again
    if was and self.text_mode and self.ready and not self.closing then
        self.chat_sig = nil
        self:armShot(0.5)
    end
end

function Browser:toggleWatch()
    if self.watch then return self:stopWatch("Stopped waiting.") end
    if not self:ensureRunning() then return end
    self:watchReply()
end

function Browser:watchTick()
    local w = self.watch
    if not w or self.closing then return end
    if self.dead or self.restarting then return self:stopWatch(nil) end
    if os.time() - w.t0 > WATCH_MAX then
        return self:stopWatch("Stopped waiting after 4 minutes. Tap Wait to keep watching.")
    end
    self:captureNow()
    UIManager:scheduleIn(self.text_mode and TEXT_WATCH_EVERY or WATCH_EVERY, self.watch_fn)
end

function Browser:readConversation()
    if not self:ensureRunning() then return end
    self.cdp:send("Runtime.evaluate", { returnByValue = true, expression = [[
        (function(){ var m = document.querySelector('main') || document.body;
          return m ? m.innerText : ''; })()]] }, function(res)
        local t = res and res.result and res.result.value
        if type(t) ~= "string" or not t:find("%S") then
            UIManager:show(InfoMessage:new{ text = "No text on this page yet.", timeout = 3 })
            return
        end
        t = t:gsub("\n%s*\n%s*\n+", "\n\n")
        local ok = pcall(function()
            local TextViewer = require("ui/widget/textviewer")
            local v = TextViewer:new{ title = (self.title and self.title ~= "" and self.title or "Claude") .. " (text)",
                text = t, justified = false }
            pcall(function() v.scroll_widget:scrollToBottom() end)
            UIManager:show(v)
        end)
        if not ok then UIManager:show(InfoMessage:new{ text = t:sub(-1500) }) end
    end, self.session)
    self:schedulePoll(0.25)
end

function Browser:showClaudeMenu()
    local Menu = require("ui/widget/menu")
    local menu
    local function onoff(key, default)
        local v = self.settings:readSetting(key)
        if v == nil then v = default end
        return v
    end
    local function again() UIManager:close(menu); self:showClaudeMenu() end
    local items = {
        { text = "Sign out on this Kobo", callback = function() UIManager:close(menu); self:signOut() end },
        { text = "Light engine (no images, no web fonts): " .. (onoff("light", true) and "on" or "off"), callback = function()
            self.settings:saveSetting("light", not onoff("light", true)):flush()
            UIManager:close(menu)
            UIManager:show(InfoMessage:new{ text = "Restarting Chromium to apply...", timeout = 2 })
            self:restart(self.url)
        end },
        { text = "Page as plain text (Read)", callback = function() UIManager:close(menu); self:readConversation() end },
        { text = "Type into the page", callback = function() UIManager:close(menu); self:promptType() end },
        { text = "Browser runs on: " .. (self:onPC() and "PC (cc-bridge)" or "Kobo"), callback = function()
            if not self:bridgeConf() then
                return UIManager:show(InfoMessage:new{ text = "Set up the bridge first: Claude Code app > Settings." })
            end
            self.settings:saveSetting("engine", self:onPC() and "kobo" or "pc"):flush()
            UIManager:close(menu)
            UIManager:show(InfoMessage:new{ text = "Restarting the browser...", timeout = 2 })
            self:restart(self.url)
        end },
        { text = "Sign in from PC (cc-bridge)", callback = function() UIManager:close(menu); self:signInFromPC(false) end },
        { text = "Settings on claude.ai", callback = function() UIManager:close(menu); self:navigate("https://claude.ai/settings") end },
        { text = "View Chromium log", callback = function() UIManager:close(menu); self:showLog() end },
        { text = string.format("Memory available: %s MB (warn < %d)",
            memAvailableMB() and string.format("%d", memAvailableMB()) or "?", LOW_MEM_MB) },
        { text = "Greyscale rendering: " .. (onoff("grey", false) and "on" or "off"), callback = function()
            self.settings:saveSetting("grey", not onoff("grey", false)):flush()
            self:applyEmulation(); self:armShot(0.5); again()
        end },
        { text = "Screenshot format: " .. (self.settings:readSetting("format") or "png"), callback = function()
            self.settings:saveSetting("format", (self.settings:readSetting("format") or "png") == "png" and "jpeg" or "png"):flush()
            again()
        end },
        { text = "About this app", callback = function()
            UIManager:close(menu)
            self:showText("Claude on the Kobo",
                "claude.ai in the Kobo's Chromium, signed in with your own Claude account, so your Pro plan works and no API key is needed.\n\n"
                .. "Sign in once with your email: tap the email box, type it, then type the code Claude emails you. "
                .. "Google sign-in opens a pop-up, which this browser can't show.\n\n"
                .. "Text view (the default) is the light client: Chromium keeps running claude.ai for your sign-in, "
                .. "but in a small viewport with no images, web fonts or animations, and no screenshots are taken. "
                .. "The chat is read from the page as text and drawn sharp on e-ink; tap the left or right half "
                .. "(or swipe) to page through it. Earlier loads older messages. Page shows the real page, for "
                .. "signing in and anything the text view can't show (the app switches to it by itself to sign in).\n\n"
                .. "New: a new chat. Chats: your recent chats. Ask: type a message, it goes into Claude's box and is sent. "
                .. "Wait: follows Claude's answer until it stops writing (Ask starts it for you). "
                .. "A-/A+: text size (page zoom in Page view). More > Type into the page: types into the box you tapped.\n\n"
                .. "Your sign-in is saved on this Kobo in .kobotools/claudeweb/cookies.json. Anyone with the Kobo and a "
                .. "USB cable could copy it and use your Claude account, so use More > Sign out before you lend the Kobo.\n\n"
                .. "claude.ai is a heavy web app. If Chromium runs out of memory, Exit and start again.")
        end },
    }
    menu = Menu:new{
        title = "Claude: more", item_table = items,
        width = Screen:getWidth(), height = Screen:getHeight(), is_borderless = true, is_popout = false,
        is_enable_shortcut = false, items_per_page = 9,
        close_callback = function() UIManager:close(menu) end,
    }
    menu.onMenuSelect = function(_self, item) if item.callback then item.callback() end return true end
    UIManager:show(menu)
end

---------------------------------------------------------------------------------------------------
-- Claude text view: the light client
---------------------------------------------------------------------------------------------------
function Browser:showView(which)
    local w = (which == "chat" and self.chat_holder) or self.page
    if self.vgroup[3] == w then return end
    self.vgroup[3] = w
    self.vgroup:resetLayout()
    UIManager:setDirty(self, function() return "ui", self.page_dimen end)
end

function Browser:setTextMode(on, msg, keep_setting)
    on = on and true or false
    self.text_mode = on
    if not keep_setting then self.settings:saveSetting("view", on and "text" or "page"):flush() end
    local b = self.toolbar:getButtonById("view")
    if b then b:setText(on and "Page" or "Text", b.width) end
    self.chat_sig = nil
    if self.ready then self:applyEmulation() end
    if on then
        self.login_auto = false
        if self.chat_scroll then self:showView("chat") else
            self.page:setImage(nil)
            self.page:setMessage(self.ready and "Reading the chat..." or nil)
            self:showView("page")
        end
    else
        self.page:setMessage(nil)
        self:showView("page")
    end
    self.status_last = nil
    self:updateStatus()
    UIManager:setDirty(self, function() return "full", self.dimen end)
    if self.ready then self:armShot(0.6) end
    if msg then UIManager:show(InfoMessage:new{ text = msg, timeout = 8 }) end
end

local function claudeLoginURL(url)
    local path = (url or ""):match("^https?://claude%.ai(/[^?#]*)") or ""
    return path:match("^/login") or path:match("^/logout") or path:match("^/magic%-link") or path:match("^/verify")
        or path:match("^/onboarding") or path:match("^/sign%-?up")
end

-- Back to the text view by itself once the person has signed in on the page.
function Browser:loginCheck()
    if not (self.claude and self.login_auto and not self.text_mode) then return end
    local url = self.url or ""
    if url:match("^https://claude%.ai/") and not claudeLoginURL(url)
        and not (self.title or ""):lower():match("^just a moment") then
        UIManager:scheduleIn(1, function()
            if self.login_auto and not self.text_mode and not self.closing then
                self:setTextMode(true, nil, true)
            end
        end)
    end
end

function Browser:updateTextStatus()
    local parts = {}
    if self.mem_mb then parts[#parts + 1] = string.format("%dM", self.mem_mb) end
    if self.loading then parts[#parts + 1] = "Loading..." end
    parts[#parts + 1] = (self.title and self.title ~= "" and self.title) or "Claude"
    if (self.chat_n or 0) > 0 then parts[#parts + 1] = self.chat_n .. (self.chat_n == 1 and " message" or " messages") end
    if self.chat_streaming then parts[#parts + 1] = "Claude is writing..." end
    self:setStatus(table.concat(parts, "  ·  "))
end

local function chatText(st, top)
    local out = {}
    local items = st.items or {}
    if (tonumber(st.cut) or 0) > 0 then
        out[#out + 1] = string.format("(%d earlier messages: shown when Claude has finished)", st.cut)
    elseif top then out[#out + 1] = "(start of the chat)"
    elseif items[1] and (tonumber(items[1].p) or 1) > 1 then out[#out + 1] = "(tap Earlier for older messages)" end
    for _, it in ipairs(items) do
        local t = type(it.t) == "string" and it.t or ""
        if it.r == "u" then out[#out + 1] = "▶ You\n" .. t
        elseif it.r == "a" then out[#out + 1] = "◆ Claude\n" .. (t ~= "" and t or "...")
        else out[#out + 1] = "· " .. t end
    end
    return table.concat(out, "\n\n")
end

-- scroll: "bottom", "top", or nil (follow the end if we were at the end, else keep the position)
function Browser:renderChat(text, scroll)
    local ScrollTextWidget = require("ui/widget/scrolltextwidget")
    local old = self.chat_scroll
    local want = scroll or (self.follow and "bottom") or "keep"
    local keep = old and old.text_widget and old.text_widget.virtual_line_num or 1
    local inner_w = self.view_w - 2 * self.chat_pad
    local inner_h = self.view_h - 2 * self.chat_pad
    local w = ScrollTextWidget:new{
        text = text, face = Font:getFace("cfont", self.text_size), width = inner_w, height = inner_h,
        dialog = self, justified = false,
    }
    local tw = w.text_widget
    if want == "bottom" then tw:scrollToBottom()
    elseif want == "keep" and keep > 1 then tw:scrollLines(keep - 1) end
    w:resetScroll()
    local _, high = tw:getVisibleHeightRatios()
    self.follow = high >= 0.999
    w.scroll_callback = function(_, h) self.follow = h >= 0.999 end
    self.chat_scroll = w
    self.chat_holder[1] = w
    if old then old:free() end
    self.chat_text = text
    self:showView("chat")
    self.renders = (self.renders or 0) + 1
    local mode = (self.renders % 12 == 0) and "full" or "ui"
    UIManager:setDirty(self, function() return mode, self.page_dimen end)
end

function Browser:emptyChatText(st)
    local path = st.path or ""
    if path:match("^/recents") then return "Your chats. Tap Chats to pick one, or New for a new chat." end
    if st.box then return "New chat.\n\nTap Ask to write your message." end
    if (self.settle or 0) <= 12 then return "Reading the chat..." end
    return "Nothing to show as text on this page.\n\nTap Page to see the page itself."
end

function Browser:scrapeNow()
    if not (self.ready and self.text_mode) then return end
    if self.scrape_inflight then self.scrape_again = true; return end
    self.scrape_inflight = true
    self.scrape_tail = self.watch and 6 or 0
    local expr = CLAUDE_KT_JS .. ";window.__kt.state(" .. rapidjson.encode(self.chat_sig or "") .. "," .. self.scrape_tail .. ")"
    self.cdp:send("Runtime.evaluate", { returnByValue = true, expression = expr }, function(res, err)
        self.scrape_inflight = false
        if self.scrape_again then self.scrape_again = false; self:armShot(0.3) end
        local v = res and res.result and res.result.value
        if type(v) ~= "table" then
            local ex = res and res.exceptionDetails
            logger.warn("kt_chromium claude: read failed", err, ex and ex.text)
            return
        end
        self:onChatState(v)
    end, self.session)
    self:schedulePoll(0.25)
end

function Browser:onChatState(st, scroll)
    if self.closing or not self.text_mode then return end
    if type(st.url) == "string" then self.url = st.url end
    if type(st.title) == "string" then self.title = st.title end
    if st.challenge == true then -- Cloudflare's check: the person taps its box on the real page
        self.login_auto = true
        self:stopWatch(nil)
        return self:setTextMode(false, "claude.ai is showing Cloudflare's check (\"Just a moment\"). Tap its checkbox "
            .. "on this page. The text view comes back by itself once claude.ai opens. If the box never appears, "
            .. "turn off More > Light engine.", true)
    end
    if st.login == true then
        self.login_auto = true
        self:stopWatch(nil)
        if not self.pc_signin_tried and self:bridgeConf() then -- once per start: take the PC's sign-in
            self.pc_signin_tried = true
            UIManager:nextTick(function() self:signInFromPC(true) end)
        end
        return self:setTextMode(false, "Sign in to Claude on this page: tap the email box, type your email, then the code "
            .. "Claude emails you. The light text view comes back by itself once you're in.\n"
            .. "Google sign-in says this browser isn't secure: instead use More > Sign in from PC "
            .. "(the PC runs tools/cc-bridge.py and is signed in to claude.ai).", true)
    end
    self.chat_streaming = st.streaming == true
    if st.path ~= self.chat_path then
        self.chat_path, self.older_done, self.chat_top = st.path, false, false
    end
    if st.top == true then self.chat_top = true end
    local next_look = 10 -- idle: look again in 10 s (an unchanged page answers {same=true}: nothing is redrawn)
    if not st.same then
        self.chat_sig = st.sig
        local items = type(st.items) == "table" and st.items or {}
        self.chat_items, self.chat_n = items, tonumber(st.total) or #items
        local text = #items > 0 and chatText(st, self.chat_top) or self:emptyChatText(st)
        if text ~= self.chat_text or scroll then self:renderChat(text, scroll) end
        -- a chat still loading (or an empty page right after a navigation): look again shortly
        if #items == 0 and (st.path or ""):match("^/chat/") or (#items == 0 and not st.box) then
            self.settle = (self.settle or 0) + 1
            if self.settle <= 12 then next_look = 1.5 end
        end
        -- a chat just opened: collect a couple of screens of older messages once
        if #items > 0 and not self.older_done and not self.chat_streaming and (st.path or ""):match("^/chat/") then
            self.older_done = true
            UIManager:scheduleIn(0.5, function() self:loadOlder(2, true) end)
        end
    end
    local w = self.watch
    if w then
        if self.chat_streaming then w.seen, w.same = true, 0
        elseif st.same then w.same = w.same + 1
        else w.same = 0 end
        if not self.chat_streaming and w.same >= 2 and os.time() - w.t0 >= 6 then
            self:stopWatch(nil)
            if (tonumber(st.cut) or 0) > 0 or self.scrape_tail > 0 then
                self.chat_sig = nil -- read the whole chat again, not just the tail
                next_look = 0.3
            end
            UIManager:setDirty(self, function() return "full", self.page_dimen end)
        end
    elseif self.chat_streaming then
        self:watchReply()
    end
    if not self.watch then
        self:updateTextStatus()
        self:armShot(next_look)
    end
end

function Browser:loadOlder(screens, auto)
    if not self.text_mode then
        if not auto then self:scrollPage(-0.85) end
        return
    end
    if not self:ensureRunning() or self.older_busy then return end
    if self.chat_top and not auto then
        UIManager:show(InfoMessage:new{ text = "This is the start of the chat.", timeout = 2 })
        return
    end
    self.older_busy = true
    if not auto then self:setStatus("Loading earlier messages...") end
    local expr = CLAUDE_KT_JS .. ";window.__kt.older(" .. math.floor(screens) .. ")"
    self.cdp:send("Runtime.evaluate", { returnByValue = true, awaitPromise = true, expression = expr }, function(res, err)
        self.older_busy = false
        local v = res and res.result and res.result.value
        if type(v) ~= "table" then
            logger.warn("kt_chromium claude: older failed", err)
            if not auto then self:setStatus("Couldn't load earlier messages.") end
            return
        end
        self.chat_text = nil -- re-render: the scroll position changes
        self:onChatState(v, (not auto) and "top" or nil)
    end, self.session)
    self:schedulePoll(0.25)
end

function Browser:claudeScroll(dir)
    if not self.text_mode then return self:scrollPage(dir * 0.85) end
    if self.chat_scroll then self.chat_scroll:scrollText(dir) end
end

function Browser:claudeZoom(dir)
    if not self.text_mode then return self:zoom(dir) end
    local size = math.max(14, math.min(40, self.text_size + 2 * dir))
    if size == self.text_size then
        UIManager:show(InfoMessage:new{ text = "Text size limit", timeout = 1 })
        return
    end
    self.text_size = size
    self.settings:saveSetting("text_size", size):flush()
    if self.chat_text then self:renderChat(self.chat_text) end
end

-- Chats: the Recents page, read as a list of links and shown as a KOReader menu.
function Browser:openChats()
    if not self.text_mode then return self:navigate(CLAUDE_RECENTS) end
    if not self:ensureRunning() then return end
    self:navigate(CLAUDE_RECENTS)
    local tries = 0
    local function try()
        if self.closing or not self.ready or not self.text_mode then return end
        tries = tries + 1
        local expr = CLAUDE_KT_JS .. ";window.__kt.chats()"
        self.cdp:send("Runtime.evaluate", { returnByValue = true, expression = expr }, function(res)
            local v = res and res.result and res.result.value
            if type(v) == "table" and type(v.chats) == "table" and #v.chats > 0 and (v.path or ""):match("^/recents") then
                return self:showChatList(v.chats)
            end
            if type(v) == "table" and v.login == true then return self:armShot(0.1) end -- onChatState switches to the page
            if tries < 15 then UIManager:scheduleIn(1.5, try)
            else self:setStatus("Couldn't read your chats. Tap Page to see the page.") end
        end, self.session)
        self:schedulePoll(0.25)
    end
    self:setStatus("Loading your chats...")
    UIManager:scheduleIn(2, try)
end

function Browser:showChatList(chats)
    local Menu = require("ui/widget/menu")
    local menu
    local items = {}
    for _, ch in ipairs(chats) do
        if type(ch.href) == "string" then
            items[#items + 1] = { text = type(ch.title) == "string" and ch.title or "Untitled", href = ch.href }
        end
    end
    menu = Menu:new{
        title = "Your chats", item_table = items,
        width = Screen:getWidth(), height = Screen:getHeight(), is_borderless = true, is_popout = false,
        is_enable_shortcut = false, items_per_page = 10,
        close_callback = function() UIManager:close(menu) end,
    }
    menu.onMenuSelect = function(_self, item)
        UIManager:close(menu)
        self.follow = true
        self:navigate(item.href)
        return true
    end
    UIManager:show(menu)
end

---------------------------------------------------------------------------------------------------
-- App registration
---------------------------------------------------------------------------------------------------
local function openApp(on_close)
    local KT = package.loaded["kt_common"]
    local dir
    if KT and KT.dataDir then dir = KT.dataDir("chromium") else
        dir = "/tmp/kobotools-chromium"; lfs.mkdir(dir)
    end
    local settings = require("luasettings"):open(dir .. "/settings.lua")
    local b = Browser:new{ settings = settings, on_close = on_close }
    UIManager:show(b, "full")
    local NetworkMgr = require("ui/network/manager")
    NetworkMgr:runWhenOnline(function() b:start() end)
end

-- The Claude app (apps/kt_claudeweb.koplugin) opens through this: same engine, its own data dir and profile.
local function openClaude(on_close)
    local KT = package.loaded["kt_common"]
    local dir
    if KT and KT.dataDir then dir = KT.dataDir("claudeweb") else
        dir = "/tmp/kobotools-claudeweb"; lfs.mkdir(dir)
    end
    local settings = require("luasettings"):open(dir .. "/settings.lua")
    local b = Browser:new{ settings = settings, on_close = on_close, claude = true, cookie_file = dir .. "/cookies.json" }
    UIManager:show(b, "full")
    local NetworkMgr = require("ui/network/manager")
    NetworkMgr:runWhenOnline(function() b:start() end)
end

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chromium = openApp
_G.KT_CHROMIUM_CLAUDE = openClaude

return WidgetContainer:extend{ name = "kt_chromium", is_doc_only = false }
