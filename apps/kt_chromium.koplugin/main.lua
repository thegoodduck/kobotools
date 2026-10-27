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
local DSF_STEPS = { 1, 1.25, 1.5, 1.75, 2, 2.5, 3 }
local MOBILE_UA = "Mozilla/5.0 (Linux; Android 12; Kobo) AppleWebKit/537.36 (KHTML, like Gecko) "
    .. "Chrome/150.0.0.0 Mobile Safari/537.36"

pcall(ffi.cdef, [[ typedef void (*kt_sighandler_t)(int); kt_sighandler_t signal(int, kt_sighandler_t); ]])
pcall(ffi.cdef, [[ int setenv(const char *, const char *, int); ]])

local function null_to_nil(v)
    if v == rapidjson.null then return nil end
    return v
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
---------------------------------------------------------------------------------------------------
local CDP = {}
CDP.__index = CDP

function CDP.new()
    return setmetatable({
        next_id = 0, callbacks = {}, handlers = {}, chunks = {}, buf = ffi.new("uint8_t[?]", 262144),
        alive = false,
    }, CDP)
end

function CDP:start(launcher, env)
    pcall(function() C.signal(13, ffi.cast("kt_sighandler_t", 1)) end) -- SIGPIPE -> ignore
    local argv_strs = { "sh", launcher }
    local pid, rfd, wfd = ffiutil.runInSubProcess(function(_cpid, child_write_fd, child_read_fd)
        -- child: arrange fd 3 (chromium reads) and fd 4 (chromium writes), drop everything else
        C.dup2(child_read_fd, 100)
        C.dup2(child_write_fd, 101)
        C.dup2(100, 3)
        C.dup2(101, 4)
        for fd = 5, 1023 do C.close(fd) end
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
    local fl = C.fcntl(rfd, C.F_GETFL)
    C.fcntl(rfd, C.F_SETFL, ffi.new("int", bit.bor(fl, C.O_NONBLOCK)))
    self.alive = true
    return true
end

function CDP:send(method, params, cb, session)
    if not self.alive or not self.wfd then return nil end
    self.next_id = self.next_id + 1
    local msg = { id = self.next_id, method = method, params = params or {} }
    if session then msg.sessionId = session end
    if cb then self.callbacks[self.next_id] = cb end
    local data = rapidjson.encode(msg) .. "\0"
    local off, len = 0, #data
    while off < len do
        local n = tonumber(C.write(self.wfd, ffi.cast("const char *", data) + off, len - off))
        if n <= 0 then
            local e = ffi.errno()
            if n < 0 and (e == 4 or e == 11) then
                C.usleep(2000)
            else
                self.alive = false
                return nil
            end
        else
            off = off + n
        end
    end
    return self.next_id
end

-- Read everything currently available; dispatch complete messages. Returns false once the pipe is dead.
function CDP:poll()
    if not self.rfd then return false end
    local got_eof = false
    local msgs = {}
    for _ = 1, 64 do
        local n = tonumber(C.read(self.rfd, self.buf, 262144))
        if n > 0 then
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
            break
        else
            local e = ffi.errno()
            if e ~= 11 and e ~= 4 then got_eof = true end
            break
        end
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

function CDP:isRunning()
    if not self.pid then return false end
    return not ffiutil.isSubProcessDone(self.pid)
end

-- Clean shutdown: closing fd 3 makes chromium exit; escalate to SIGTERM/SIGKILL on the process group.
function CDP:stop()
    if self.wfd then C.close(self.wfd); self.wfd = nil end
    self.alive = false
    if self.pid then
        local waited = 0
        while waited < 4000 and not ffiutil.isSubProcessDone(self.pid) do
            C.usleep(100000); waited = waited + 100
        end
        if not ffiutil.isSubProcessDone(self.pid) then
            C.kill(-self.pid, 15)
            C.usleep(500000)
            if not ffiutil.isSubProcessDone(self.pid) then C.kill(-self.pid, 9) end
        end
        self.pid = nil
    end
    if self.rfd then C.close(self.rfd); self.rfd = nil end
end

---------------------------------------------------------------------------------------------------
-- Page image widget
---------------------------------------------------------------------------------------------------
local PageView = Widget:extend{ w = 0, h = 0, bb = nil }
function PageView:getSize() return Geom:new{ w = self.w, h = self.h } end
function PageView:paintTo(bb, x, y)
    self.dimen = Geom:new{ x = x, y = y, w = self.w, h = self.h }
    bb:paintRect(x, y, self.w, self.h, Blitbuffer.COLOR_WHITE)
    if self.bb then
        bb:blitFrom(self.bb, x, y, 0, 0, math.min(self.w, self.bb:getWidth()), math.min(self.h, self.bb:getHeight()))
    end
end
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
    self.shots = 0

    local function btn(text, cb) return { text = text, callback = cb } end
    self.toolbar = ButtonTable:new{
        width = W, show_parent = self, zero_sep = false,
        buttons = {
            {
                btn("Back", function() self:goHistory(-1) end),
                btn("Fwd", function() self:goHistory(1) end),
                btn("Reload", function() self:reload() end),
                btn("URL", function() self:promptURL() end),
                btn("Marks", function() self:showMarks() end),
                btn("Exit", function() self:exit() end),
            },
            {
                btn("Type", function() self:promptType() end),
                btn("Zoom-", function() self:zoom(-1) end),
                btn("Zoom+", function() self:zoom(1) end),
                btn("Up", function() self:scrollPage(-0.85) end),
                btn("Down", function() self:scrollPage(0.85) end),
                btn("Home", function() self:navigate(self:homeURL()) end),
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
end

function Browser:setStatus(text)
    self.status_text:setText(text)
    UIManager:setDirty(self, function() return "fast", self.status_dimen end)
end

function Browser:updateStatus()
    local t = self.title and self.title ~= "" and self.title or ""
    local u = self.url or ""
    local s = (self.loading and "Loading... " or "") .. (t ~= "" and (t .. "  -  ") or "") .. u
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
    self:setStatus("Starting Chromium... (first start can take a minute)")
    local env = {}
    if self.settings:readSetting("multi") then env.CHROMIUM_MULTI = "1" end
    local ok, err = self.cdp:start(launcher, env)
    if not ok then
        UIManager:show(InfoMessage:new{ text = "Cannot start Chromium: " .. tostring(err) })
        return
    end
    self.start_t = os.time()
    self.starting = true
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
        if self.settings:readSetting("ignore_certs") then
            c:send("Security.setIgnoreCertificateErrors", { ignore = true })
        end
        self.starting = false
        self.ready = true
        self:navigate(self.pending_url or self:homeURL())
    end)
end

function Browser:homeURL()
    local e = os.getenv("KT_CHROMIUM_HOME")
    if e and e ~= "" then return e end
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
        { type = (self.settings:readSetting("grey") ~= false) and "achromatopsia" or "none" }, nil, s)
end

function Browser:schedulePoll(delay)
    UIManager:unschedule(self.poll_fn)
    UIManager:scheduleIn(delay, self.poll_fn)
end

function Browser:pollTick()
    if self.closing then return end
    local alive = self.cdp:poll()
    if not alive then
        if not self.dead then
            self.dead = true
            self.ready = false
            self:setStatus("Chromium exited - tap Reload to restart")
            UIManager:show(InfoMessage:new{ text = "Chromium process ended.\nTap Reload to restart.", timeout = 5 })
        end
        return
    end
    if self.starting then
        local el = os.time() - (self.start_t or os.time())
        if el >= 5 and el % 5 == 0 then self:setStatus("Starting Chromium... " .. el .. " s") end
    end
    local busy = self.starting or self.loading or self.shot_inflight or next(self.cdp.callbacks) ~= nil
    self:schedulePoll(busy and 0.25 or 1.5)
end

---------------------------------------------------------------------------------------------------
-- Navigation and screenshots
---------------------------------------------------------------------------------------------------
function Browser:ensureRunning(action)
    if self.dead then
        self.dead = false
        pcall(function() self.cdp:stop() end)
        self.cdp = CDP.new()
        self.session, self.target_id, self.ready = nil, nil, false
        self.pending_url = self.url
        self:start()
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
    if self.dead then return self:ensureRunning() end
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
    if self.dead then return self:ensureRunning() end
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
            { text = "Greyscale rendering: " .. (onoff("grey", true) and "on" or "off"), callback = function()
                toggle("grey", true); self:applyEmulation(); self:armShot(0.5)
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

function Browser:exit()
    self.closing = true
    UIManager:unschedule(self.poll_fn)
    UIManager:unschedule(self.shot_fn)
    self:setStatus("Closing Chromium...")
    UIManager:forceRePaint()
    pcall(function() self.cdp:stop() end)
    if self.page.bb then self.page:setImage(nil) end
    UIManager:close(self)
    if self.on_close then self.on_close() end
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

_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.chromium = openApp

return WidgetContainer:extend{ name = "kt_chromium", is_doc_only = false }
