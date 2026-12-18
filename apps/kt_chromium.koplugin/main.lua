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
        buttons = {
            {
                btn("New", function() self:navigate(CLAUDE_HOME) end),
                btn("Chats", function() self:navigate(CLAUDE_RECENTS) end),
                btn("Read", function() self:readConversation() end),
                btn("Reload", function() self:reload() end),
                btn("Back", function() self:goHistory(-1) end),
                btn("More", function() self:showClaudeMenu() end),
                btn("Exit", function() self:exit() end),
            },
            {
                btn("Ask", function() self:promptAsk() end),
                btn("Type", function() self:promptType() end),
                btn("Wait", function() self:toggleWatch() end),
                btn("Up", function() self:scrollPage(-0.85) end),
                btn("Down", function() self:scrollPage(0.85) end),
                btn("Zoom-", function() self:zoom(-1) end),
                btn("Zoom+", function() self:zoom(1) end),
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
    self[1] = FrameContainer:new{
        bordersize = 0, padding = 0, margin = 0, background = Blitbuffer.COLOR_WHITE,
        width = W, height = H,
        VerticalGroup:new{ align = "left", self.toolbar, self.status_frame, self.page },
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

function Browser:logPath() return (os.getenv("KT_CHROMIUM_LOG")) or (self.tmp .. "/chromium.log") end

function Browser:setStatus(text)
    self.status_text:setText(text)
    UIManager:setDirty(self, function() return "fast", self.status_dimen end)
end

function Browser:updateStatus()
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
    h["Page.navigatedWithinDocument"] = function(p) self.url = p.url; self:armShot(0.8) end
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
        self:applyEmulation()
        self:applyLite()
        if self.settings:readSetting("ignore_certs") then
            c:send("Security.setIgnoreCertificateErrors", { ignore = true })
        end
        self.starting = false
        self.ready = true
        self.page:setMessage(nil)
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
    self.css_w = math.floor(self.view_w / self.dsf)
    self.css_h = math.floor(self.view_h / self.dsf)
    local mobile = self.settings:readSetting("mobile") ~= false
    c:send("Emulation.setDeviceMetricsOverride", {
        width = self.css_w, height = self.css_h, deviceScaleFactor = self.dsf,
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
    self.loading = true
    self.load_t = os.time()
    self:armShot(25)
    self:updateStatus()
end

function Browser:onLoadStop()
    self.loading = false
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
    if not self.ready then return true end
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
    if not self.ready then return true end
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
  var e = document.querySelector('div.ProseMirror[contenteditable="true"]')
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
    self.watch = nil
    if self.watch_fn then UIManager:unschedule(self.watch_fn) end
    if msg then self:setStatus(msg) end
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
    UIManager:scheduleIn(WATCH_EVERY, self.watch_fn)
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
                .. "New: a new chat. Chats: your recent chats. Ask: type a message, it goes into Claude's box and is sent. "
                .. "Wait: refreshes the page every 3 s until Claude stops writing (Ask starts it for you). "
                .. "Read: the page as plain text, sharp on e-ink. Type: types into the box you tapped.\n\n"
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
