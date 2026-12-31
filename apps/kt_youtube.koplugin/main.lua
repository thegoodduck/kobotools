-- kt_youtube: YouTube for the Kobo Clara Colour.
--   Browse (native e-ink UI): Home (subscriptions / Explore / Trending), Shorts, Subscriptions, Library, Search.
--   Play: YouTube's stream addresses (InnerTube /player as a token-free app client) in a plain <video>, or
--   YouTube's official embedded player as the fallback, in the shared headless Chromium bundle; screencast frames
--   blitted to the framebuffer and refreshed with hand-picked hwtcon waveforms (ktyt_eink).
--   Data: RSS (keyless), YouTube Data API v3 via Google sign-in (OAuth device flow) or an API key.
local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InfoMessage = require("ui/widget/infomessage")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local logger = require("logger")
local Screen = Device.screen

local RED = Blitbuffer.ColorRGB32(0xE0, 0x10, 0x10, 0xFF)
local DARKRED = Blitbuffer.ColorRGB32(0xA0, 0x00, 0x00, 0xFF)
local BLACK, WHITE = Blitbuffer.COLOR_BLACK, Blitbuffer.COLOR_WHITE
local GREY = Blitbuffer.COLOR_DARK_GRAY
local LIGHT = Blitbuffer.COLOR_GRAY_E
local MID = Blitbuffer.COLOR_LIGHT_GRAY

local K, A, E, PL, N, WB, AWB -- lazily required modules
local App = {}

---------------------------------------------------------------------------------------------------
-- small drawing helpers
---------------------------------------------------------------------------------------------------
local function dropLastChar(s) return (s:gsub("[%z\1-\127\194-\244][\128-\191]*$", "")) end
-- emoji (U+1F000+, 4-byte UTF-8) and variation selectors / ZWJ render as boxes in KOReader's fonts
local function noEmoji(s)
    s = tostring(s or ""):gsub("[\240-\244][\128-\191][\128-\191][\128-\191]", "")
    s = s:gsub("\239\184[\128-\143]", ""):gsub("\226\128\141", "")
    return s
end

-- word wrap into at most maxl lines (ellipsis on the last one)
local function wrap(text, px, w, maxl, bold)
    local lines, line = {}, ""
    text = noEmoji(text):gsub("%s+", " ")
    for wd in text:gmatch("%S+") do
        local try = line == "" and wd or (line .. " " .. wd)
        if K.textWidth(try, px, bold) > w then
            if line == "" then -- single over-long word: cut it
                while #try > 1 and K.textWidth(try, px, bold) > w do try = dropLastChar(try) end
                lines[#lines + 1] = try
                line = ""
            else
                lines[#lines + 1] = line
                line = wd
            end
            if #lines >= maxl then line = ""; lines.cut = true; break end
        else
            line = try
        end
    end
    if line ~= "" then
        if #lines < maxl then lines[#lines + 1] = line else lines.cut = true end
    end
    if lines.cut and #lines > 0 then
        local l = lines[#lines]
        while #l > 1 and K.textWidth(l .. "…", px, bold) > w do l = dropLastChar(l) end
        lines[#lines] = l .. "…"
    end
    return lines
end

local function drawLines(bb, lines, px, x, y, color, bold, gap)
    local lh = math.floor(px * (gap or 1.25))
    for i, l in ipairs(lines) do K.drawTextL(bb, l, px, x, y + (i - 1) * lh, color, bold) end
    return #lines * lh
end

local function fitText(text, px, w, bold)
    text = noEmoji(text)
    if K.textWidth(text, px, bold) <= w then return text end
    while #text > 1 and K.textWidth(text .. "…", px, bold) > w do text = dropLastChar(text) end
    return text .. "…"
end

-- button: rounded box with centred text; returns hit rect
local function button(bb, x, y, w, h, text, px, opts)
    opts = opts or {}
    local bg = opts.bg or WHITE
    K.rrect(bb, x, y, w, h, opts.border or MID, math.floor(h / 4))
    K.rrect(bb, x + 3, y + 3, w - 6, h - 6, bg, math.floor(h / 4) - 2)
    K.drawText(bb, fitText(text, px, w - 16, opts.bold ~= false), px, x, y, w, h, opts.fg or BLACK, opts.bold ~= false)
end

---------------------------------------------------------------------------------------------------
-- thumbnails: decoded + scaled BlitBuffers, cropped to fill (kept for the session)
---------------------------------------------------------------------------------------------------
local Thumbs = { cache = {}, order = {}, queue = {}, pre = {}, dirty = nil, dirty_t = 0 }
-- (a number always: a KOReader without ffi/util.getTimestamp, or a stand-in that returns nothing, gets the
-- socket clock, else whole seconds; the thumbnail loader does arithmetic on it)
local function clockNow()
    local fu = require("ffi/util")
    local t = type(fu.getTimestamp) == "function" and fu.getTimestamp() or nil
    if type(t) == "number" then return t end
    local oks, socket = pcall(require, "socket")
    t = oks and type(socket) == "table" and type(socket.gettime) == "function" and socket.gettime() or nil
    return type(t) == "number" and t or os.time()
end
function Thumbs.key(id, kind, w, h) return id .. "|" .. kind .. "|" .. w .. "x" .. h end
function Thumbs.get(id, kind, w, h) return Thumbs.cache[Thumbs.key(id, kind, w, h)] end
-- Small images on purpose: decoding is the slow part on the Kobo. Shorts: frame0 is a 268x480 portrait
-- JPEG (~20 KB) where oardefault is 1080x1920 (~140 KB, ~7x slower to fetch and decode).
function Thumbs.urls(it, kind)
    local base = "https://i.ytimg.com/vi/" .. it.id .. "/"
    if kind == "short" then return { base .. "frame0.jpg", base .. "hqdefault.jpg" } end
    if it.thumb and not it.thumb:find("maxres") then return { it.thumb, base .. "mqdefault.jpg" } end
    return { base .. "mqdefault.jpg", base .. "hqdefault.jpg" }
end
-- decode a downloaded thumbnail. nil = not downloaded yet; false = unavailable.
-- blocking = download it right here if needed (used for the few small ones in the player).
function Thumbs.load(it, kind, w, h, blocking)
    local key = Thumbs.key(it.id, kind, w, h)
    if Thumbs.cache[key] ~= nil then return Thumbs.cache[key] end
    local path = A.thumbPath(it.id, kind)
    if not N.exists(path) then
        if N.exists(path .. ".fail") then Thumbs.cache[key] = false; return false end
        if not blocking then return nil end
        local urls = Thumbs.urls(it, kind)
        if not A.fetchThumb(it.id, kind, urls[1]) and not A.fetchThumb(it.id, kind, urls[2]) then
            Thumbs.cache[key] = false; return false
        end
    end
    local result = false
    local ok, res = pcall(function()
        local f = io.open(path, "rb")
        local data = f:read("*a"); f:close()
        local RenderImage = require("ui/renderimage")
        local bb = RenderImage:renderImageData(data, #data, false)
        if not bb then return false end
        local iw, ih = bb:getWidth(), bb:getHeight()
        -- hqdefault of a Short is letterboxed 4:3: use the middle (portrait) part only
        local cx, cy, cw, ch = 0, 0, iw, ih
        if kind == "short" and iw > ih then
            cw = math.floor(ih * 9 / 16); cx = math.floor((iw - cw) / 2)
            if ih == 360 and iw == 480 then cy = 45; ch = 270; cw = math.floor(ch * 9 / 16); cx = math.floor((iw - cw) / 2) end
        end
        local sc = math.max(w / cw, h / ch)
        local sw, sh = math.ceil(iw * sc), math.ceil(ih * sc)
        local scaled = RenderImage:scaleBlitBuffer(bb, sw, sh, true)
        local ox = math.floor(cx * sc + (cw * sc - w) / 2)
        local oy = math.floor(cy * sc + (ch * sc - h) / 2)
        return { bb = scaled, ox = math.max(0, ox), oy = math.max(0, oy) }
    end)
    if ok and res then result = res else logger.warn("kt_youtube thumb:", res); os.remove(path) end
    Thumbs.cache[key] = result
    Thumbs.order[#Thumbs.order + 1] = key
    if #Thumbs.order > 120 then
        local old = table.remove(Thumbs.order, 1)
        local t = Thumbs.cache[old]
        if t and t.bb then t.bb:free() end
        Thumbs.cache[old] = nil
    end
    return result
end
function Thumbs.draw(bb, t, x, y, w, h)
    if t and t.bb then
        bb:blitFrom(t.bb, x, y, t.ox, t.oy, math.min(w, t.bb:getWidth() - t.ox), math.min(h, t.bb:getHeight() - t.oy))
    else
        K.fill(bb, x, y, w, h, LIGHT)
        K.drawText(bb, "▶", math.floor(h / 3), x, y, w, h, MID, true)
    end
end
-- jobs: thumbnails visible now { {it, kind, w, h, rect} } (decoded, then ONE refresh for the lot);
-- pre: the next page (downloaded + decoded while idle, so turning the page is instant);
-- dl: the page after (download only). Downloads run 4-wide in ktyt_net workers.
function Thumbs.request(jobs, pre, dl, owner)
    Thumbs.queue, Thumbs.pre, Thumbs.owner = jobs, pre or {}, owner
    local want, seen = {}, {}
    local function add(j)
        local path = A.thumbPath(j.it.id, j.kind)
        if not seen[path] and Thumbs.cache[Thumbs.key(j.it.id, j.kind, j.w, j.h)] == nil then
            seen[path] = true
            want[#want + 1] = { path = path, urls = Thumbs.urls(j.it, j.kind) }
        end
    end
    for _, j in ipairs(jobs) do add(j) end
    for _, j in ipairs(pre or {}) do add(j) end
    for _, j in ipairs(dl or {}) do add(j) end
    N.want(want)
end
local function addDirty(r)
    local d = Thumbs.dirty
    if not d then Thumbs.dirty = { r[1], r[2], r[1] + r[3], r[2] + r[4] }; Thumbs.dirty_t = clockNow(); return end
    d[1], d[2] = math.min(d[1], r[1]), math.min(d[2], r[2])
    d[3], d[4] = math.max(d[3], r[1] + r[3]), math.max(d[4], r[2] + r[4])
end
-- decode what has arrived (within `budget` seconds); returns true while work remains
function Thumbs.step(budget)
    local t0 = clockNow()
    local i = 1
    while i <= #Thumbs.queue and clockNow() - t0 < budget do
        local j = Thumbs.queue[i]
        local r = Thumbs.load(j.it, j.kind, j.w, j.h)
        if r == nil then i = i + 1
        else
            table.remove(Thumbs.queue, i)
            if r and j.rect then addDirty(j.rect) end
        end
    end
    -- one e-ink refresh for everything that became ready: when the visible page is complete,
    -- or at most every 0.7 s while it's still filling in
    if Thumbs.dirty and (#Thumbs.queue == 0 or clockNow() - Thumbs.dirty_t > 0.7) then
        local d = Thumbs.dirty
        Thumbs.dirty = nil
        if Thumbs.on_flush then pcall(Thumbs.on_flush, d[1], d[2], d[3] - d[1], d[4] - d[2], Thumbs.owner) end
    end
    if #Thumbs.queue == 0 then
        local k = 1
        while k <= #Thumbs.pre and clockNow() - t0 < budget do
            local j = Thumbs.pre[k]
            if Thumbs.load(j.it, j.kind, j.w, j.h) == nil then k = k + 1 else table.remove(Thumbs.pre, k) end
        end
    end
    return #Thumbs.queue > 0 or Thumbs.dirty ~= nil
end
-- keep only the `keep` most recently decoded thumbnails (frees their pixel buffers)
function Thumbs.trim(keep)
    while #Thumbs.order > keep do
        local old = table.remove(Thumbs.order, 1)
        local t = Thumbs.cache[old]
        if t and t.bb then t.bb:free() end
        Thumbs.cache[old] = nil
    end
end
function Thumbs.freeAll()
    for _, t in pairs(Thumbs.cache) do if t and t.bb then t.bb:free() end end
    Thumbs.cache, Thumbs.order, Thumbs.queue, Thumbs.pre, Thumbs.dirty = {}, {}, {}, {}, nil
end

---------------------------------------------------------------------------------------------------
-- CPU while playing. On battery the Kobo's default governor keeps the clock low and the decode +
-- screencast pipeline (Chromium software video + JPEG encode, our JPEG decode) ran ~2x slower than
-- on the charger. While the player is open: "performance" governor and every core online; the
-- previous values are restored when it closes.
---------------------------------------------------------------------------------------------------
local function readLine(path)
    local f = io.open(path, "r")
    if not f then return nil end
    local v = f:read("*l")
    f:close()
    return v
end
local function writeSys(path, v)
    local f = io.open(path, "w")
    if not f then return false end
    local ok = f:write(v)
    f:close()
    return ok and true or false
end
local CPU_SYS = "/sys/devices/system/cpu"
local cpu_saved = nil
function App.cpuBoost(on)
    if not Device:isKobo() then return end
    if on and not cpu_saved then
        cpu_saved = { gov = {}, online = {} }
        for n = 1, 7 do
            local p = CPU_SYS .. "/cpu" .. n .. "/online"
            local v = readLine(p)
            if v then cpu_saved.online[p] = v; if v ~= "1" then writeSys(p, "1") end end
        end
        for n = 0, 7 do
            for _, p in ipairs({ CPU_SYS .. "/cpufreq/policy" .. n .. "/scaling_governor", CPU_SYS .. "/cpu" .. n .. "/cpufreq/scaling_governor" }) do
                local v = readLine(p)
                if v and not cpu_saved.gov[p] then cpu_saved.gov[p] = v; if v ~= "performance" then writeSys(p, "performance") end end
            end
        end
        logger.info("kt_youtube cpu boost:", App.sysInfo())
    elseif not on and cpu_saved then
        for p, v in pairs(cpu_saved.gov) do writeSys(p, v) end
        for p, v in pairs(cpu_saved.online) do writeSys(p, v) end
        cpu_saved = nil
    end
end
-- one-line power/thermal state for the perf log (to tell "slow today" causes apart)
function App.sysInfo()
    local out = {}
    out[#out + 1] = "gov=" .. (readLine(CPU_SYS .. "/cpufreq/policy0/scaling_governor") or readLine(CPU_SYS .. "/cpu0/cpufreq/scaling_governor") or "?")
    local cur = tonumber(readLine(CPU_SYS .. "/cpu0/cpufreq/scaling_cur_freq") or "")
    local max = tonumber(readLine(CPU_SYS .. "/cpu0/cpufreq/scaling_max_freq") or "")
    local hw = tonumber(readLine(CPU_SYS .. "/cpu0/cpufreq/cpuinfo_max_freq") or "")
    out[#out + 1] = string.format("mhz=%s/%s/%s", cur and math.floor(cur / 1000) or "?", max and math.floor(max / 1000) or "?", hw and math.floor(hw / 1000) or "?")
    out[#out + 1] = "online=" .. (readLine(CPU_SYS .. "/online") or "?")
    -- (the Kobo device's sysfs directory when it is a path; a stand-in Device may answer anything here)
    local bat = type(Device.battery_sysfs) == "string" and Device.battery_sysfs or "/sys/class/power_supply/battery"
    out[#out + 1] = "bat=" .. (readLine(bat .. "/capacity") or "?") .. "% " .. (readLine(bat .. "/status") or "?")
    local t = tonumber(readLine(bat .. "/temp") or "")
    if t then out[#out + 1] = string.format("battemp=%.1fC", t / 10) end
    for z = 0, 3 do
        local tz = tonumber(readLine("/sys/class/thermal/thermal_zone" .. z .. "/temp") or "")
        if tz then out[#out + 1] = string.format("tz%d=%.1fC", z, tz >= 1000 and tz / 1000 or tz) end
    end
    return table.concat(out, " ")
end

---------------------------------------------------------------------------------------------------
-- Poll loop: one timer drives Chromium's pipe, video frames and thumbnail loading.
---------------------------------------------------------------------------------------------------
function App.schedule(delay)
    if App.closing then return end
    if App.tick_scheduled then UIManager:unschedule(App.tick_fn) end
    App.tick_scheduled = true
    UIManager:scheduleIn(delay, App.tick_fn)
end
function App.tick()
    App.tick_scheduled = false
    if App.closing then return end
    local ok, err = pcall(function()
        App.session:poll()
        if App.player and App.player.visible then App.player:frameTick() end
    end)
    if not ok then logger.err("kt_youtube tick:", err) end
    local delay = 0.5
    local st = App.session.state
    if App.player and App.player.visible then
        delay = App.player:wantsFast() and 0.02 or 0.12
        -- wake up right when the panel can take the next frame instead of up to one poll period later
        -- (at A2's 0.12 s interval a 20 ms grid alone cost ~10% of the frame rate)
        if delay == 0.02 and (App.session.frame or App.player.pending or App.session.nat) then
            local r = App.player.engine:readyIn(App.player:mode())
            -- native: wake when it is time to take the next picture (see PlayerView:natLead); if that
            -- time has come but ktvdec has no new picture yet, when its next one is due (ktvideo
            -- waitDelay) instead of every millisecond (paused, or ktvdec slower than the panel)
            if App.session.nat and not App.player.pending then
                r = r - App.player:natLead()
                local why = App.player.nat_wait
                if why and r < 0.002 then r = App.session.nat:waitDelay(E.now(), why) end
            end
            -- (due within 2 ms or overdue: come straight back, not a whole 20 ms later)
            if r < delay then delay = math.max(0.001, r) end
        end
        -- screencast with early frame requests: also wake when an ack falls due or the asked-for frame
        -- should be arriving (see PlayerView:scWakeIn)
        if delay <= 0.02 and App.player.visible and not App.session.nat then
            local w = App.player:scWakeIn()
            if w and w < delay then delay = math.max(0.001, w) end
        end
    elseif st == "starting" or st == "loading" then
        delay = 0.3
    end
    local busy = false
    pcall(function()
        N.setMode((App.player and App.player.visible) and "playing"
            or ((st == "off" or st == "dead" or st == "failed" or st == "missing") and "idle" or "browser"))
        busy = N.poll()
    end)
    if not App.player or not App.player.visible then
        local ok2, more = pcall(Thumbs.step, 0.07)
        if not ok2 then logger.err("kt_youtube thumbs:", more) elseif more then delay = math.min(delay, 0.05) end
        if #Thumbs.pre > 0 then delay = math.min(delay, 0.15) end
    end
    if busy then delay = math.min(delay, 0.1) end
    App.schedule(delay)
end

---------------------------------------------------------------------------------------------------
-- Browser: one full-screen widget with a view stack
---------------------------------------------------------------------------------------------------
local Browser = InputContainer:extend{ name = "kt_youtube", covers_fullscreen = true }

local TABS = { "Home", "Shorts", "Subscriptions", "Library" }

function Browser:init()
    local W, H = Screen:getWidth(), Screen:getHeight()
    self.W, self.H = W, H
    self.u = W / 1072
    local u = self.u
    self.L = { header = math.floor(104 * u), tabs = math.floor(92 * u), footer = math.floor(112 * u), side = math.floor(22 * u) }
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Hold = { GestureRange:new{ ges = "hold", range = self.dimen } },
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self.key_events = { Back = { { "Back" } } }
    self.tab = 1
    self.stack = {}
    self.hits = {}
    self.roots = {}
end

function Browser:getSize() return Geom:new{ w = self.W, h = self.H } end
function Browser:view() return self.stack[#self.stack] or self.roots[self.tab] end
function Browser:contentRect()
    local L = self.L
    local top = L.header + (#self.stack == 0 and L.tabs or 0)
    return 0, top, self.W, self.H - top - L.footer
end

function Browser:refresh(kind)
    UIManager:setDirty(self, function() return kind or "ui", self.dimen, true end)
end
function Browser:refreshRect(x, y, w, h)
    UIManager:setDirty(self, function() return "ui", Geom:new{ x = x, y = y, w = w, h = h }, true end)
end

function Browser:addHit(x, y, w, h, fn, hold) self.hits[#self.hits + 1] = { x = x, y = y, w = w, h = h, fn = fn, hold = hold } end

function Browser:paintTo(bb, x0, y0)
    self.hits = {}
    local W, H, L, u = self.W, self.H, self.L, self.u
    K.fill(bb, 0, 0, W, H, WHITE)
    -- header
    local v = self:view()
    local hh = L.header
    if #self.stack > 0 then
        button(bb, L.side, math.floor(hh * 0.14), math.floor(hh * 0.95), math.floor(hh * 0.72), "◀", math.floor(40 * u))
        self:addHit(0, 0, math.floor(hh * 1.2), hh, function() self:pop() end)
        K.drawTextL(bb, fitText(v.title or "", math.floor(40 * u), W - 3 * hh - 60 * u, true), math.floor(40 * u),
            L.side + math.floor(hh * 1.15), math.floor(hh * 0.28), BLACK, true)
    else
        local lw, lh = math.floor(76 * u), math.floor(54 * u)
        local lx, ly = L.side, math.floor((hh - lh) / 2)
        K.rrect(bb, lx, ly, lw, lh, RED, math.floor(lh / 3.2))
        K.drawText(bb, "▶", math.floor(34 * u), lx + 3, ly, lw, lh, WHITE, true)
        K.drawTextL(bb, "YouTube", math.floor(46 * u), lx + lw + math.floor(12 * u), math.floor(hh * 0.22), BLACK, true)
        local acct = App.store:get("me")
        if acct and acct.name then
            K.drawTextL(bb, fitText(acct.name, math.floor(22 * u), 260 * u), math.floor(22 * u), lx + lw + math.floor(232 * u), math.floor(hh * 0.38), GREY)
        end
    end
    local bs = math.floor(hh * 0.72)
    local by = math.floor((hh - bs) / 2)
    button(bb, W - L.side - bs, by, bs, bs, "✕", math.floor(40 * u))
    self:addHit(W - L.side - bs - 10, 0, bs + L.side + 10, hh, function() App.exit() end)
    button(bb, W - L.side - 2 * bs - math.floor(16 * u), by, bs, bs, "⌕", math.floor(44 * u))
    self:addHit(W - L.side - 2 * bs - math.floor(26 * u), 0, bs + math.floor(20 * u), hh, function() App.search() end)
    K.fill(bb, 0, hh - 2, W, 2, LIGHT)
    -- tabs
    if #self.stack == 0 then
        local tw = math.floor(W / #TABS)
        for i, name in ipairs(TABS) do
            local tx = (i - 1) * tw
            local active = i == self.tab
            K.drawText(bb, name, math.floor(31 * u), tx, hh, tw, L.tabs, active and BLACK or GREY, active)
            if active then K.fill(bb, tx + math.floor(tw * 0.15), hh + L.tabs - math.floor(8 * u), math.floor(tw * 0.7), math.floor(8 * u), RED) end
            self:addHit(tx, hh, tw, L.tabs, function() self:setTab(i) end)
        end
        K.fill(bb, 0, hh + L.tabs - 1, W, 1, LIGHT)
    end
    -- content
    local cx, cy, cw, ch = self:contentRect()
    if v then
        if v.chips then cy, ch = self:paintChips(bb, v, cy, ch) end
        if v.loading and #(v.items or v.rows or {}) == 0 then
            K.drawText(bb, v.loading, math.floor(30 * u), 0, cy, W, math.floor(ch * 0.4), GREY, false)
        elseif v.kind == "grid" then self:paintGrid(bb, v, cx, cy, cw, ch)
        elseif v.kind == "rows" then self:paintRows(bb, v, cx, cy, cw, ch)
        elseif v.kind == "account" then App.paintAccount(self, bb, v, cx, cy, cw, ch)
        else self:paintCards(bb, v, cx, cy, cw, ch) end
    end
    -- footer
    self:paintFooter(bb, v)
end

function Browser:paintChips(bb, v, y, h)
    local u = self.u
    local chh = math.floor(70 * u)
    local x = self.L.side
    for _, c in ipairs(v.chips) do
        local px = math.floor(27 * u)
        local w = K.textWidth(c.label, px, true) + math.floor(44 * u)
        local active = c.active and c.active()
        K.rrect(bb, x, y + math.floor(12 * u), w, chh - math.floor(18 * u), active and BLACK or LIGHT, math.floor(chh / 3))
        K.drawText(bb, c.label, px, x, y + math.floor(12 * u), w, chh - math.floor(18 * u), active and WHITE or BLACK, true)
        self:addHit(x, y, w, chh, c.fn)
        x = x + w + math.floor(14 * u)
    end
    return y + chh, h - chh
end

-- items per page for the current geometry
local function pageCount(n, per) return math.max(1, math.ceil(n / per)) end

-- visible thumbnails + prefetch of the next two pages
function Browser:requestAhead(v, items, first, per, jobs, kind, tw, th)
    local pre, dl = {}, {}
    for k = first + per, math.min(#items, first + 2 * per - 1) do pre[#pre + 1] = { it = items[k], kind = kind, w = tw, h = th } end
    for k = first + 2 * per, math.min(#items, first + 3 * per - 1) do dl[#dl + 1] = { it = items[k], kind = kind, w = tw, h = th } end
    Thumbs.request(jobs, pre, dl, { v = v, page = v.page })
end

function Browser:paintCards(bb, v, x, y, w, h)
    local u, L = self.u, self.L
    local items = v.items or {}
    local per = math.max(1, math.floor(h / math.floor(232 * u)))
    local card_h = math.floor(h / per)
    v.per = per
    v.page = math.min(v.page or 1, pageCount(#items, per))
    if #items == 0 then
        local lines = wrap(v.empty or "Nothing here yet.", math.floor(30 * u), w - 2 * L.side - 40, 8)
        drawLines(bb, lines, math.floor(30 * u), L.side + 20, y + math.floor(40 * u), GREY, false)
        return
    end
    local tw, th = math.floor(368 * u), math.floor(207 * u)
    local first = (v.page - 1) * per + 1
    local jobs = {}
    for i = first, math.min(#items, first + per - 1) do
        local it = items[i]
        local cy = y + (i - first) * card_h
        local tx, ty = L.side, cy + math.floor((card_h - th) / 2)
        local t = Thumbs.get(it.id, "video", tw, th)
        if t == nil then
            jobs[#jobs + 1] = { it = it, kind = "video", w = tw, h = th, rect = { tx, ty, tw, th } }
        end
        Thumbs.draw(bb, t, tx, ty, tw, th)
        if it.duration and it.duration > 0 then
            local ds = A.clock(it.duration)
            local dpx = math.floor(22 * u)
            local dw = K.textWidth(ds, dpx, true) + math.floor(14 * u)
            local dh = math.floor(32 * u)
            K.rrect(bb, tx + tw - dw - 8, ty + th - dh - 8, dw, dh, BLACK, 6)
            K.drawText(bb, ds, dpx, tx + tw - dw - 8, ty + th - dh - 8, dw, dh, WHITE, true)
        end
        local rp = App.store:resumePos(it.id)
        if rp and it.duration and it.duration > 0 then
            K.fill(bb, tx, ty + th - math.floor(7 * u), tw, math.floor(7 * u), MID)
            K.fill(bb, tx, ty + th - math.floor(7 * u), math.floor(tw * math.min(1, rp / it.duration)), math.floor(7 * u), RED)
        end
        local mx = tx + tw + math.floor(20 * u)
        local mw = self.W - mx - L.side
        local tpx = math.floor(30 * u)
        local used = drawLines(bb, wrap(it.title, tpx, mw, 3, true), tpx, mx, ty, BLACK, true, 1.2)
        local spx = math.floor(24 * u)
        K.drawTextL(bb, fitText(it.channel or "", spx, mw), spx, mx, ty + used + math.floor(8 * u), GREY)
        local meta = {}
        if it.views then meta[#meta + 1] = A.views(it.views) end
        if it.published then meta[#meta + 1] = A.ago(it.published) end
        if it.short then meta[#meta + 1] = "Short" end
        K.drawTextL(bb, fitText(table.concat(meta, " · "), spx, mw), spx, mx, ty + used + math.floor(42 * u), GREY)
        if i < first + per - 1 then K.fill(bb, L.side, cy + card_h - 1, self.W - 2 * L.side, 1, LIGHT) end
        self:addHit(0, cy, self.W, card_h, function() App.play(it, items, i) end,
            function() App.itemMenu(it, v) end)
    end
    self:requestAhead(v, items, first, per, jobs, "video", tw, th)
end

function Browser:paintGrid(bb, v, x, y, w, h)
    local u, L = self.u, self.L
    local items = v.items or {}
    local cols, rows = 3, 2
    local gap = math.floor(16 * u)
    local tw = math.floor((w - 2 * L.side - (cols - 1) * gap) / cols)
    local tile_h = math.floor((h - gap) / rows)
    local th = tile_h - math.floor(92 * u)
    local per = cols * rows
    v.per = per
    v.page = math.min(v.page or 1, pageCount(#items, per))
    if #items == 0 then
        local lines = wrap(v.empty or "No Shorts yet.", math.floor(30 * u), w - 2 * L.side - 40, 8)
        drawLines(bb, lines, math.floor(30 * u), L.side + 20, y + math.floor(40 * u), GREY, false)
        return
    end
    local first = (v.page - 1) * per + 1
    local jobs = {}
    for i = first, math.min(#items, first + per - 1) do
        local it = items[i]
        local k = i - first
        local tx = L.side + (k % cols) * (tw + gap)
        local ty = y + math.floor(k / cols) * (tile_h + gap) + math.floor(6 * u)
        local t = Thumbs.get(it.id, "short", tw, th)
        if t == nil then
            jobs[#jobs + 1] = { it = it, kind = "short", w = tw, h = th, rect = { tx, ty, tw, th } }
        end
        Thumbs.draw(bb, t, tx, ty, tw, th)
        local tpx = math.floor(24 * u)
        drawLines(bb, wrap(it.title, tpx, tw, 2, true), tpx, tx, ty + th + math.floor(8 * u), BLACK, true, 1.15)
        if it.views then
            K.drawTextL(bb, A.views(it.views), math.floor(21 * u), tx, ty + th + math.floor(66 * u), GREY)
        end
        self:addHit(tx, ty, tw, tile_h, function() App.play(it, items, i) end, function() App.itemMenu(it, v) end)
    end
    self:requestAhead(v, items, first, per, jobs, "short", tw, th)
end

function Browser:paintRows(bb, v, x, y, w, h)
    local u, L = self.u, self.L
    local rows = v.rows or {}
    local rh = math.floor(118 * u)
    local per = math.max(1, math.floor(h / rh))
    v.per = per
    v.page = math.min(v.page or 1, pageCount(#rows, per))
    if #rows == 0 then
        local lines = wrap(v.empty or "Nothing here yet.", math.floor(30 * u), w - 2 * L.side - 40, 10)
        drawLines(bb, lines, math.floor(30 * u), L.side + 20, y + math.floor(40 * u), GREY, false)
        return
    end
    local first = (v.page - 1) * per + 1
    for i = first, math.min(#rows, first + per - 1) do
        local r = rows[i]
        local ry = y + (i - first) * rh
        local ix = L.side
        if r.icon then
            local s = math.floor(74 * u)
            K.rrect(bb, ix, ry + math.floor((rh - s) / 2), s, s, r.icon_bg or RED, math.floor(s / 2))
            K.drawText(bb, r.icon, math.floor(36 * u), ix, ry + math.floor((rh - s) / 2), s, s, WHITE, true)
            ix = ix + s + math.floor(22 * u)
        end
        local tw = self.W - ix - L.side - math.floor(40 * u)
        if r.sub then
            K.drawTextL(bb, fitText(r.text, math.floor(31 * u), tw, true), math.floor(31 * u), ix, ry + math.floor(18 * u), BLACK, true)
            K.drawTextL(bb, fitText(r.sub, math.floor(23 * u), tw), math.floor(23 * u), ix, ry + math.floor(64 * u), GREY)
        else
            K.drawText(bb, fitText(r.text, math.floor(31 * u), tw, true), math.floor(31 * u), ix, ry, tw, rh, BLACK, true)
            -- left-align: draw again via drawTextL instead of centred text
        end
        K.drawTextL(bb, "›", math.floor(40 * u), self.W - L.side - math.floor(30 * u), ry + math.floor(30 * u), MID, true)
        K.fill(bb, L.side, ry + rh - 1, self.W - 2 * L.side, 1, LIGHT)
        self:addHit(0, ry, self.W, rh, r.fn, r.hold)
    end
end

function Browser:paintFooter(bb, v)
    local u, L = self.u, self.L
    local fy = self.H - L.footer
    K.fill(bb, 0, fy, self.W, 1, LIGHT)
    local bw, bh = math.floor(190 * u), math.floor(L.footer * 0.7)
    local by = fy + math.floor((L.footer - bh) / 2)
    local n = v and #(v.items or v.rows or {}) or 0
    local pages = v and v.per and pageCount(n, v.per) or 1
    local page = v and v.page or 1
    if page > 1 then
        button(bb, L.side, by, bw, bh, "◀ Prev", math.floor(28 * u))
        self:addHit(0, fy, bw + L.side, L.footer, function() self:turn(-1) end)
    end
    if page < pages then
        button(bb, self.W - L.side - bw, by, bw, bh, "Next ▶", math.floor(28 * u))
        self:addHit(self.W - L.side - bw, fy, bw + L.side, L.footer, function() self:turn(1) end)
    end
    local mid = (pages > 1) and string.format("%d / %d", page, pages) or ""
    K.drawText(bb, mid, math.floor(28 * u), 0, fy + math.floor(6 * u), self.W, math.floor(L.footer * 0.5), BLACK, true)
    K.drawText(bb, App.playerStatusLine(), math.floor(20 * u), bw + L.side, fy + math.floor(L.footer * 0.5),
        self.W - 2 * (bw + L.side), math.floor(L.footer * 0.42), GREY, false)
end

function Browser:turn(d)
    local v = self:view()
    if not v or not v.per then return end
    local n = #(v.items or v.rows or {})
    local np = math.max(1, math.min(pageCount(n, v.per), (v.page or 1) + d))
    if np ~= v.page then
        v.page = np
        v.turns = (v.turns or 0) + 1
        self:refresh(v.turns % 6 == 0 and "full" or "ui")
    end
end

function Browser:setTab(i)
    self.tab = i
    local v = self.roots[i]
    if not v then v = App.makeRoot(i); self.roots[i] = v end
    if v.onShow then v.onShow(v) end
    self:refresh("ui")
end
function Browser:push(v)
    self.stack[#self.stack + 1] = v
    if v.onShow then v.onShow(v) end
    self:refresh("ui")
end
function Browser:pop()
    if #self.stack > 0 then
        table.remove(self.stack)
        local v = self:view()
        if v and v.onShow then v.onShow(v) end
        self:refresh("ui")
    end
end

local function inside(h, x, y) return x >= h.x and x < h.x + h.w and y >= h.y and y < h.y + h.h end
function Browser:onTap(_, ges)
    local x, y = ges.pos.x, ges.pos.y
    for i = #self.hits, 1, -1 do
        local h = self.hits[i]
        if inside(h, x, y) then
            if h.fn then
                local ok, err = pcall(h.fn)
                if not ok then logger.err("kt_youtube tap:", err); K.info("Error: " .. tostring(err), 6) end
            end
            return true
        end
    end
    return true
end
function Browser:onHold(_, ges)
    local x, y = ges.pos.x, ges.pos.y
    for i = #self.hits, 1, -1 do
        local h = self.hits[i]
        if inside(h, x, y) then
            local f = h.hold or h.fn
            if f then pcall(f) end
            return true
        end
    end
    return true
end
function Browser:onSwipe(_, ges)
    local d = ges.direction
    if d == "north" then self:turn(1)
    elseif d == "south" then self:turn(-1)
    elseif #self.stack == 0 and (d == "west" or d == "east") then
        local i = self.tab + (d == "west" and 1 or -1)
        if i >= 1 and i <= #TABS then self:setTab(i) end
    elseif d == "east" and #self.stack > 0 then self:pop() end
    return true
end
function Browser:onBack()
    if #self.stack > 0 then self:pop() else App.exit() end
    return true
end

---------------------------------------------------------------------------------------------------
-- Views
---------------------------------------------------------------------------------------------------
function App.playerStatusLine()
    local s = App.session
    if not s then return "" end
    local st = s.state
    if st == "ready" then
        local mode = E.BY_KEY[App.store:get("mode", "hybrid")] or E.MODES[1]
        return "Player ready · " .. mode.short .. (E.isMTK() and "" or " (emulated refresh)")
    elseif st == "starting" or st == "loading" then
        return string.format("Player warming up… %ds", os.time() - (s.start_t or os.time()))
    elseif st == "missing" then return "Chromium bundle missing: install it to play videos"
    elseif st == "dead" or st == "failed" then return "Player stopped: tap a video to restart"
    end
    return ""
end

local function feedChips(v, shorts)
    return {
        { label = "Mix", active = function() return v.source == "mix" end, fn = function() App.setHomeSource(v, "mix") end },
        { label = "Subscriptions", active = function() return v.source == "subs" end, fn = function() App.setHomeSource(v, "subs") end },
        { label = "Topics ▾", active = function() return v.source == "topic" end, fn = function() App.chooseTopic(v, shorts) end },
        { label = "⟳", fn = function() App.reshuffle(v) end },
    }
end

function App.makeRoot(i)
    if i == 1 then
        local v = { kind = "cards", title = "Home", items = {}, page = 1, source = "mix" }
        v.chips = feedChips(v, false)
        v.onShow = function() App.ensureFeed() end
        return v
    elseif i == 2 then
        local v = { kind = "grid", title = "Shorts", items = {}, page = 1, source = "mix" }
        v.chips = feedChips(v, true)
        v.chips[2].label = "Channels"
        table.insert(v.chips, 4, { label = "▶ Play", fn = function()
            local first = ((v.page or 1) - 1) * (v.per or 6) + 1
            if v.items[first] then App.play(v.items[first], v.items, first) end
        end })
        v.onShow = function() App.ensureFeed() end
        return v
    elseif i == 3 then
        local v = { kind = "rows", title = "Subscriptions", rows = {}, page = 1 }
        v.chips = {
            { label = "＋ Add channel", fn = function() App.addChannel() end },
            { label = "Import from Google", fn = function() App.importSubs() end },
        }
        v.onShow = function() App.fillSubs(v) end
        return v
    else
        local v = { kind = "rows", title = "Library", rows = {}, page = 1 }
        v.onShow = function() App.fillLibrary(v) end
        return v
    end
end

function App.fillSubs(v)
    local rows = {}
    local subs = App.store:subs()
    for _, c in ipairs(subs) do
        rows[#rows + 1] = { text = c.name, sub = "Channel · tap for videos and Shorts", icon = (c.name or "?"):sub(1, 1):upper(),
            icon_bg = K.SEQ[(#rows % #K.SEQ) + 1],
            fn = function() App.openChannel(c.id, c.name) end,
            hold = function()
                K.confirm("Unsubscribe from " .. c.name .. "?", function()
                    App.store:removeSub(c.id); App.fillSubs(v); App.browser:refresh("ui")
                end, "Unsubscribe")
            end }
    end
    v.rows = rows
    v.empty = "No subscriptions yet.\n\nTap \"＋ Add channel\" (URL, @handle or channel id), or sign in with Google (Library → Google account) and import your subscriptions.\n\nUntil then Home shows a starter set of popular channels. Hold a channel to unsubscribe."
end

function App.fillLibrary(v)
    local signed = App.store:signedIn()
    local me = App.store:get("me")
    v.rows = {
        { icon = "G", icon_bg = K.C.blue, text = "Google account",
          sub = signed and ("Signed in" .. (me and me.name and (" as " .. me.name) or "")) or "Sign in to see subscriptions, likes and playlists",
          fn = function() App.openAccount() end },
        { icon = "⟲", icon_bg = GREY, text = "History", sub = "Videos you watched on this Kobo", fn = function()
            App.openList("History", App.store:get("history", {}), "Nothing watched yet.") end },
        { icon = "☆", icon_bg = K.C.orange, text = "Saved (watch later)", sub = "Hold any video and choose Save", fn = function()
            App.openList("Saved", App.store:get("saved", {}), "Hold a video in any list and choose \"Save\" to keep it here.") end },
        { icon = "♥", icon_bg = RED, text = "Liked videos", sub = signed and "From your Google account" or "Needs Google sign-in", fn = function()
            App.loadList("Liked videos", function() return A.liked(App.store) end) end },
        { icon = "≡", icon_bg = K.C.purple, text = "Your playlists", sub = signed and "From your Google account" or "Needs Google sign-in", fn = function()
            App.openPlaylists() end },
        { icon = "▶", icon_bg = K.C.green, text = "Open a link or video id", sub = "youtube.com/watch?v=…, youtu.be/…, /shorts/…", fn = function()
            K.input("Video link or id", "https://youtu.be/…", function(t) App.openRef(t) end) end },
        { icon = "⚙", icon_bg = K.C.teal, text = "Playback & e-ink settings", sub = App.settingsSummary(), fn = function() App.openSettings() end },
        { icon = "?", icon_bg = K.C.navy, text = "Help & about", sub = "How it works, refresh modes, setup", fn = function() App.help() end },
    }
end

-- Settings -> Playback report (see PlayerView:endDiag)
function App.playReport()
    local function cut(t, n)
        local out, k = {}, 0
        for ch in tostring(t):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
            k = k + 1
            if k > n then out[#out + 1] = "…" break end
            out[#out + 1] = ch
        end
        return table.concat(out)
    end
    local log = App.store:get("playlog", {})
    local out = { "What each video got on this Kobo, newest first. To compare a setting (Colour processing, mode, quality), play the same video with it on, then off." }
    if #log == 0 then out[#out + 1] = "\nNothing yet: play a video for a minute, then look here again." end
    for _, r in ipairs(log) do
        out[#out + 1] = string.format("\n● %s · watched %s · %s", os.date("%d %b %H:%M", r.t or 0), A.clock(r.secs or 0), cut(r.title or "?", 50))
        if (r.frames or 0) > 0 then
            out[#out + 1] = string.format("   %.1f fps · %s · %s · colour processing %s", r.fps or 0, tostring(r.mode), tostring(r.size),
                r.fx == "Kobo" and "on the Kobo" or "in Chromium")
            out[#out + 1] = string.format("   per frame: decode %.1f ms, show %.1f ms (screen driver %.1f ms) · %d frames",
                r.dec or 0, r.pres or 0, r.wait or 0, r.frames)
            if r.ack then
                out[#out + 1] = string.format("   frame requests %s · Chromium capture %.0f ms (ack to frame)", r.ack, r.cap or 0)
            end
        end
        if r.opts and r.opts ~= "" then out[#out + 1] = "   experiments: " .. tostring(r.opts) end
        if r.lat and r.lat ~= "" then out[#out + 1] = "   " .. tostring(r.lat):gsub("\n", "\n   ") end
        local b = r.breaks or {}
        local tail = r.ended and (" · " .. r.ended) or ""
        if #b == 0 then out[#out + 1] = "   stream: no breaks" .. tail
        else
            local parts = {}
            for _, x in ipairs(b) do parts[#parts + 1] = A.clock(x.at or 0) .. " " .. tostring(x.why) .. (x.ok and " → recovered" or " → not recovered") end
            out[#out + 1] = "   stream breaks: " .. table.concat(parts, "; ") .. tail
        end
    end
    K.viewer("Playback report", table.concat(out, "\n"))
end

function App.settingsSummary()
    local m = E.BY_KEY[App.store:get("mode", "hybrid")] or E.MODES[1]
    local q = App.store:get("quality", "small")
    local qn = ({ tiny = "144p", small = "240p", medium = "360p", large = "480p" })[q] or q
    return m.name .. " · " .. qn .. " · captions " .. (App.store:get("cc", true) and "on" or "off")
end

function App.openList(title, items, empty)
    App.browser:push({ kind = "cards", title = title, items = items, page = 1, empty = empty })
end

-- Blocking load with a busy message (network)
function App.loadList(title, fn, kind)
    K.work("Loading " .. title .. "…", function() return fn() end, function(items, err)
        if not items then K.info(tostring(err or "Could not load"), 6) return end
        App.browser:push({ kind = kind or "cards", title = title, items = items, page = 1, empty = "Nothing here." })
    end)
end

function App.openPlaylists()
    K.work("Loading playlists…", function() return A.myPlaylists(App.store) end, function(pls, err)
        if not pls then K.info(tostring(err), 6) return end
        local rows = {}
        for _, p in ipairs(pls) do
            rows[#rows + 1] = { icon = "≡", icon_bg = K.C.purple, text = p.name, sub = (p.count or "?") .. " videos", fn = function()
                App.loadList(p.name, function() return A.enrich(App.store, (A.playlistItems(App.store, p.id, 100))) end)
            end }
        end
        App.browser:push({ kind = "rows", title = "Your playlists", rows = rows, page = 1, empty = "No playlists in this account." })
    end)
end

function App.openChannel(cid, name)
    local v = { kind = "cards", title = name or "Channel", items = {}, page = 1, loading = "Loading…", shorts = false }
    local function load()
        v.loading = "Loading…"; v.items = {}; v.page = 1
        v.kind = v.shorts and "grid" or "cards"
        App.browser:refresh("ui")
        local shorts = v.shorts
        N.run(function()
            local items, ch = WB.channel(cid, shorts and "shorts" or "videos")
            if items and #items > 0 then return { items = items, name = type(ch) == "table" and ch.name or nil } end
            local r, err = A.channelRSS(cid)
            if r then
                local vids, sh = A.split(r)
                return { items = shorts and sh or vids, name = r[1] and r[1].channel }
            end
            return { error = tostring(ch or err) }
        end, function(res, err)
            if v.shorts ~= shorts then return end
            v.loading = nil
            if (not res or res.error) and App.store:hasAPI() then
                local items, e2 = A.channelVideos(App.store, cid, shorts)
                if items then
                    res = { items = shorts and items or (A.split(items)) }
                else err = e2 end
            end
            if not res or res.error then
                v.items = {}; v.empty = "Could not load: " .. tostring(err or (res and res.error))
            else
                v.items = res.items or {}
                if res.name and (name == nil or v.title == "Channel") then v.title = res.name end
                v.empty = shorts and "No Shorts from this channel." or "No videos."
            end
            App.browser:refresh("ui")
        end, 60)
    end
    v.chips = {
        { label = "Videos", active = function() return not v.shorts end, fn = function() v.shorts = false; load() end },
        { label = "Shorts", active = function() return v.shorts end, fn = function() v.shorts = true; load() end },
        { label = App.store:isSub(cid) and "✓ Subscribed" or "＋ Subscribe", fn = function()
            if App.store:isSub(cid) then
                K.confirm("Unsubscribe from " .. (v.title or "this channel") .. "?", function()
                    App.store:removeSub(cid); v.chips[3].label = "＋ Subscribe"; App.browser:refresh("ui")
                end, "Unsubscribe")
            else
                App.subscribe(cid, v.title); v.chips[3].label = "✓ Subscribed"; App.browser:refresh("ui")
            end
        end },
    }
    App.browser:push(v)
    load()
end

---------------------------------------------------------------------------------------------------
-- Home / Shorts feed (incremental: one channel per tick so the UI stays usable)
---------------------------------------------------------------------------------------------------
-- Built-in catalogue (ktyt_catalog.lua, ~1900 videos + ~2000 Shorts, all embeddable): works offline,
-- needs no API key, shuffled differently every session.
function App.catalog(reshuffle)
    if App.cat and not reshuffle then return App.cat end
    local cat = App.cat
    if not cat then
        cat = { videos = {}, shorts = {}, topics = {}, channels = {} }
        local ok, C = pcall(require, "ktyt_catalog")
        if ok and type(C) == "table" then
            local tcount = {}
            for _, r in ipairs(C.videos or {}) do
                local it = { id = r[1], title = r[2], channel = r[3], channel_id = r[4] ~= "" and r[4] or nil,
                    duration = r[5] > 0 and r[5] or nil, views = r[6] > 0 and r[6] or nil,
                    published = r[7] > 0 and r[7] or nil, short = r[8] == 1, topic = r[9] }
                if it.short then cat.shorts[#cat.shorts + 1] = it else cat.videos[#cat.videos + 1] = it end
                if it.topic ~= "" then tcount[it.topic] = (tcount[it.topic] or 0) + 1 end
            end
            for t, n in pairs(tcount) do cat.topics[#cat.topics + 1] = { name = t, n = n } end
            table.sort(cat.topics, function(x, y) return x.name < y.name end)
            for _, c in ipairs(C.channels or {}) do cat.channels[#cat.channels + 1] = { id = c[1], name = c[2], topic = c[3] } end
        else
            logger.warn("kt_youtube: no catalogue:", C)
        end
        App.cat = cat
    end
    math.randomseed(os.time())
    for _, list in ipairs({ cat.videos, cat.shorts }) do
        for i = #list, 2, -1 do local j = math.random(i); list[i], list[j] = list[j], list[i] end
    end
    return cat
end

function App.catalogSearch(q, shorts)
    local cat = App.catalog()
    local words = {}
    for w in q:lower():gmatch("%S+") do words[#words + 1] = w end
    local out = {}
    for _, it in ipairs(shorts and cat.shorts or cat.videos) do
        local hay = (it.title .. " " .. (it.channel or "") .. " " .. (it.topic or "")):lower()
        local all = true
        for _, w in ipairs(words) do if not hay:find(w, 1, true) then all = false; break end end
        if all then out[#out + 1] = it end
    end
    return out
end

-- interleave fresh feed items with catalogue items (fresh first, then 1 fresh : 2 catalogue)
local function mix(fresh, cat, watched)
    local out, seen = {}, {}
    local function push(it) if it and not seen[it.id] then seen[it.id] = true; out[#out + 1] = it end end
    local fi, ci = 1, 1
    for _ = 1, 3 do push(fresh[fi]); fi = fi + 1 end
    while fi <= #fresh or ci <= #cat do
        push(fresh[fi]); fi = fi + 1
        for _ = 1, 2 do
            -- skip things already watched (they're still in History)
            while cat[ci] and watched[cat[ci].id] do ci = ci + 1 end
            push(cat[ci]); ci = ci + 1
        end
    end
    return out
end
local function watchedSet()
    local w = {}
    for _, it in ipairs(App.store:get("history", {})) do w[it.id] = true end
    return w
end

function App.ensureFeed(force)
    local stale = false
    if not App.feed_items then
        local cache = App.store:get("feed_cache2")
        if cache and cache.items and #cache.items > 0 then
            App.feed_items, App.feed_defaults = cache.items, cache.defaults
            stale = os.time() - (cache.t or 0) >= 1800
        end
    end
    App.fillHome(); App.fillShorts()
    if App.feed_loading then return end
    if force or stale or not App.feed_items then App.reloadFeed() end
end

-- the channels whose newest uploads make up the feed: your subscriptions, else popular channels
local function feedChannels()
    local chans = App.store:subs()
    local defaults = #chans == 0
    local list = {}
    if defaults then
        for _, c in ipairs(A.DEFAULT_CHANNELS) do list[#list + 1] = c end
        local cat = App.catalog()
        for i = 1, math.min(#cat.channels, 24) do list[#list + 1] = cat.channels[i] end
    else
        for _, c in ipairs(chans) do list[#list + 1] = c end
    end
    local max_ch = App.store:get("feed_channels", 40)
    while #list > max_ch do table.remove(list) end
    return list, defaults
end

-- newest uploads of a channel, in a worker: RSS (tiny) when YouTube serves it, else the channel's
-- Videos + Shorts pages. rss_ok: false = skip RSS (it's been failing).
local function channelUploads(c, rss_ok)
    local items
    if rss_ok ~= false then items = A.channelRSS(c.id) end
    local rss = items ~= nil
    if not items then
        items = {}
        local v = WB.channel(c.id, "videos")
        for k = 1, math.min(#(v or {}), 12) do items[#items + 1] = v[k] end
        local sh = WB.channel(c.id, "shorts")
        for k = 1, math.min(#(sh or {}), 10) do items[#items + 1] = sh[k] end
    end
    for _, it in ipairs(items) do
        it.desc = it.desc and it.desc:sub(1, 300) or nil
        if (it.channel or "") == "" then it.channel = c.name end
        it.channel_id = it.channel_id or c.id
    end
    return items, rss
end

-- Incremental: small jobs of ~4 channels each; ktyt_net runs as many in parallel as memory allows
-- (one at a time while Chromium plays), results merge as they arrive.
function App.reloadFeed()
    if App.feed_loading then return end
    local list, defaults = feedChannels()
    if #list == 0 then return end
    App.feed_loading = true
    local acc, seen = {}, {}
    local home = App.browser.roots[1]
    local rss_ok = not (App.store:get("rss_down_until", 0) > os.time())
    local workers = math.max(1, math.ceil(#list / 4))
    local left, failed, done_ch = workers, 0, 0
    if home and #(home.items or {}) == 0 then home.loading = "Loading the newest videos…" end
    local function merge(items)
        for _, it in ipairs(items or {}) do
            if type(it) == "table" and it.id and not seen[it.id] then seen[it.id] = true; acc[#acc + 1] = it end
        end
        table.sort(acc, function(x, y) return (x.published or 0) > (y.published or 0) end)
    end
    local function finish()
        App.feed_loading = false
        if #acc > 0 then
            if #acc > 500 then for i = #acc, 501, -1 do acc[i] = nil end end
            App.feed_items, App.feed_defaults = acc, defaults
            App.store:set("feed_cache2", { t = os.time(), items = acc, defaults = defaults }); App.store:flush()
        elseif failed > 0 and not App.feed_items then
            K.info("Could not load new videos (is Wi-Fi on?). Showing the built-in catalogue.", 4)
        end
        if home then home.loading = nil end
        App.fillHome(); App.fillShorts()
        App.browser:refresh("ui")
    end
    local function go()
        for w = 1, workers do
            local share = {}
            for i = w, #list, workers do share[#share + 1] = list[i] end
            N.run(function()
                local out, rss_fail, rss_used = {}, 0, rss_ok
                for _, c in ipairs(share) do
                    local items, rss = channelUploads(c, rss_used)
                    if rss_used and not rss then rss_fail = rss_fail + 1; if rss_fail >= 2 then rss_used = false end end
                    for _, it in ipairs(items) do out[#out + 1] = it end
                    items = nil
                    collectgarbage() -- each channel page is ~1.3 MB of JSON: don't let them pile up
                end
                return { items = out, rss_down = rss_ok and not rss_used }
            end, function(res, err)
                left = left - 1
                done_ch = done_ch + #share
                if not res then failed = failed + 1; logger.warn("kt_youtube feed worker:", err)
                else
                    merge(res.items)
                    if res.rss_down then App.store:set("rss_down_until", os.time() + 3 * 3600) end
                end
                if left == 0 then return finish() end
                if home then home.loading = string.format("Loading the newest videos… %d/%d channels", done_ch, #list) end
                -- show what we have so far (first run)
                if #acc > 0 and not App.feed_items then
                    App.feed_items, App.feed_defaults = acc, defaults
                    App.fillHome(); App.fillShorts(); App.browser:refresh("ui")
                end
            end, 150)
        end
    end
    local NetworkMgr = require("ui/network/manager")
    NetworkMgr:runWhenOnline(function() UIManager:nextTick(go) end)
    -- runWhenOnline may never call back (Wi-Fi declined): don't stay "loading" forever
    UIManager:scheduleIn(150, function() if App.feed_loading and left == workers then App.feed_loading = false end end)
end

function App.fillHome()
    local v = App.browser.roots[1]
    if not v then return end
    local fresh = A.split(App.feed_items or {})
    if v.source == "subs" then
        v.items = fresh
        v.empty = App.feed_loading and "Loading…" or "No videos from your channels yet (needs Wi-Fi). Try ⟳."
    elseif v.source == "topic" then
        return -- filled by App.openTopic
    else
        v.items = mix(fresh, App.catalog().videos, watchedSet())
        v.empty = "Nothing to show."
    end
end
function App.fillShorts()
    local v = App.browser.roots[2]
    if not v then return end
    local _, fresh = A.split(App.feed_items or {})
    if v.source == "subs" then
        v.items = fresh
        v.empty = App.feed_loading and "Loading…" or "No Shorts from your channels yet."
    elseif v.source == "topic" then
        return
    else
        v.items = mix(fresh, App.catalog().shorts, watchedSet())
        v.empty = "No Shorts."
    end
end

function App.setHomeSource(v, src)
    v.source = src; v.page = 1
    if v == App.browser.roots[2] then App.fillShorts() else App.fillHome() end
    App.browser:refresh("ui")
end

-- Topics: catalogue items for the topic right away, plus fresh results from a live search on top.
function App.chooseTopic(v, shorts)
    local cat = App.catalog()
    local names = {}
    for _, t in ipairs(cat.topics) do names[#names + 1] = t.name end
    if #names == 0 then K.info("No topics available.", 3) return end
    K.choose("Pick a topic", names, function(i) App.openTopic(v, names[i], shorts) end)
end
function App.openTopic(v, topic, shorts)
    local cat = App.catalog()
    local base = {}
    for _, it in ipairs(shorts and cat.shorts or cat.videos) do if it.topic == topic then base[#base + 1] = it end end
    v.source, v.topic, v.page, v.items = "topic", topic, 1, base
    App.browser:refresh("ui")
    N.run(function() return WB.search(topic:lower(), { shorts = shorts }) end, function(items)
        if v.source ~= "topic" or v.topic ~= topic or type(items) ~= "table" then return end
        local seen, out = {}, {}
        for _, it in ipairs(items) do if not seen[it.id] then seen[it.id] = true; out[#out + 1] = it end end
        for _, it in ipairs(base) do if not seen[it.id] then seen[it.id] = true; out[#out + 1] = it end end
        v.items = out
        App.browser:refresh("ui")
    end, 60)
end

function App.reshuffle(v)
    App.catalog(true)
    -- forget failed thumbnail downloads so they're retried
    for f in require("libs/libkoreader-lfs").dir(A.THUMB_DIR) do
        if f:find("%.fail$") then os.remove(A.THUMB_DIR .. "/" .. f) end
    end
    App.store:set("rss_down_until", 0)
    if v.source == "topic" then v.source = "mix" end
    v.page = 1
    App.fillHome(); App.fillShorts()
    App.browser:refresh("ui")
    App.reloadFeed()
end

---------------------------------------------------------------------------------------------------
-- Search, links, channels, subscriptions
---------------------------------------------------------------------------------------------------
function App.search()
    K.input("Search YouTube", "words, a video link or a channel @handle", function(q)
        q = (q or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if q == "" then return end
        local id, short = A.parseVideoRef(q)
        if id and (q:find("/") or #q == 11 and not q:find(" ")) and q:find("[/=]") then return App.openRef(q) end
        if q:match("^@[%w%._%-]+$") or q:find("youtube%.com/@") or q:find("youtube%.com/channel/") then return App.addChannel(q, true) end
        local v = { kind = "cards", title = "“" .. q .. "”", items = {}, page = 1, shorts = false, loading = "Searching…" }
        local function apiSearch(shorts, why)
            K.work("Searching…", function() return A.search(App.store, q, { short = shorts, max = 30 }) end, function(items, err)
                v.loading = nil
                if items and #items > 0 then v.items = items
                else v.items = App.catalogSearch(q, shorts); v.empty = "No results. " .. tostring(err or why or "") end
                App.browser:refresh("ui")
            end)
        end
        local function run()
            v.items = {}; v.loading = "Searching…"; v.page = 1
            v.kind = v.shorts and "grid" or "cards"
            App.browser:refresh("ui")
            local shorts = v.shorts
            -- keyless: YouTube's own results page, parsed in a worker
            N.run(function() return WB.search(q, { shorts = shorts }) end, function(items, err)
                if v.shorts ~= shorts then return end
                if (not items or #items == 0) and App.store:hasAPI() then return apiSearch(shorts, err) end
                v.loading = nil
                if items and #items > 0 then
                    v.items = items
                else
                    -- offline / blocked: search the built-in catalogue instead
                    v.items = App.catalogSearch(q, shorts)
                    v.empty = "No results" .. (err and (" (" .. tostring(err) .. ")") or "") .. "."
                    if #v.items > 0 then K.info("Live search failed (" .. tostring(err or "no results") .. "). Showing matches from the built-in catalogue.", 4) end
                end
                App.browser:refresh("ui")
            end, 60)
        end
        v.chips = {
            { label = "Videos", active = function() return not v.shorts end, fn = function() v.shorts = false; run() end },
            { label = "Shorts", active = function() return v.shorts end, fn = function() v.shorts = true; run() end },
            { label = "Channels", fn = function() App.channelSearch(q) end },
        }
        App.browser:push(v)
        run()
    end)
end

function App.showChannels(title, chs)
    local rows = {}
    for _, c in ipairs(chs) do
        rows[#rows + 1] = { text = c.name, sub = (c.subs and c.subs ~= "" and (c.subs .. " · ") or "") .. (c.desc or ""):sub(1, 90),
            icon = (c.name or "?"):sub(1, 1):upper(), icon_bg = K.SEQ[(#rows % #K.SEQ) + 1],
            fn = function() App.openChannel(c.id, c.name) end,
            hold = function() App.subscribe(c.id, c.name); if App.browser.roots[3] then App.fillSubs(App.browser.roots[3]) end end }
    end
    App.browser:push({ kind = "rows", title = title, rows = rows, page = 1, empty = "No channels found." })
end
function App.channelSearch(q)
    local info = InfoMessage:new{ text = "Searching channels…" }
    UIManager:show(info)
    N.run(function() return WB.searchChannels(q) end, function(chs, err)
        UIManager:close(info)
        if (not chs or #chs == 0) and App.store:hasAPI() then
            chs, err = A.searchChannels(App.store, q)
        end
        if not chs then K.info("Channel search failed: " .. tostring(err), 5) return end
        App.showChannels("Channels: " .. q, chs)
    end, 60)
end

function App.openRef(t)
    local id, short = A.parseVideoRef(t)
    if not id then K.info("That doesn't look like a YouTube video link or id.", 5) return end
    local it = { id = id, title = "", short = short, channel = "" }
    if App.store:hasAPI() then
        local info = A.videoInfo(App.store, id)
        if info then it = info; it.short = short or (info.duration and info.duration <= 60) end
    else
        local info = WB.oembed(id)
        if info then it.title, it.channel = info.title, info.channel end
    end
    App.play(it, { it }, 1)
end

function App.subscribe(cid, name)
    App.store:addSub(cid, name)
    App.feed_items = nil
    if App.store:signedIn() then
        local _, err = A.subscribe(App.store, cid)
        if err and not tostring(err):find("already") then K.info("Saved on this Kobo. Google: " .. tostring(err), 5)
        else K.info("Subscribed to " .. (name or "channel") .. ".", 3) end
    else
        K.info("Subscribed on this Kobo (" .. (name or cid) .. ").", 3)
    end
end

function App.addChannel(prefill, direct)
    local function resolve(t)
        local cid, handle = A.parseChannelRef(t)
        if cid then
            local info = InfoMessage:new{ text = "Looking up the channel…" }
            UIManager:show(info)
            N.run(function()
                local _, ch = WB.channel(cid, "videos")
                if type(ch) == "table" and ch.name then return ch end
                local items, title = A.channelRSS(cid)
                if items then return { id = cid, name = (type(title) == "string" and title ~= "") and title or (items[1] and items[1].channel) } end
                return nil
            end, function(ch)
                UIManager:close(info)
                if not ch then K.info("Channel not found (or offline).", 5) return end
                App.subscribe(cid, ch.name or cid)
                if App.browser.roots[3] then App.fillSubs(App.browser.roots[3]) end
                App.browser:refresh("ui")
            end, 60)
            return
        end
        if not App.store:hasAPI() then
            local info = InfoMessage:new{ text = "Looking up " .. tostring(handle) .. "…" }
            UIManager:show(info)
            local is_handle = t:find("@") ~= nil
            N.run(function()
                if is_handle then
                    local c = WB.resolveHandle(handle)
                    if c then return { c } end
                end
                local chs = WB.searchChannels(handle)
                return chs
            end, function(chs, err)
                UIManager:close(info)
                if not chs or #chs == 0 then K.info("No channel found. " .. tostring(err or ""), 5) return end
                if #chs == 1 then
                    App.subscribe(chs[1].id, chs[1].name)
                    if App.browser.roots[3] then App.fillSubs(App.browser.roots[3]) end
                    App.browser:refresh("ui")
                    return
                end
                local names = {}
                for _, c in ipairs(chs) do names[#names + 1] = c.name .. (c.subs and c.subs ~= "" and (" · " .. c.subs) or "") end
                K.choose("Subscribe to…", names, function(i)
                    App.subscribe(chs[i].id, chs[i].name)
                    if App.browser.roots[3] then App.fillSubs(App.browser.roots[3]) end
                    App.browser:refresh("ui")
                end)
            end, 60)
            return
        end
        K.work("Looking up " .. tostring(handle) .. "…", function()
            if t:find("@") then
                local c = A.channelForHandle(App.store, handle)
                if c then return { c } end
            end
            return A.searchChannels(App.store, handle)
        end, function(chs, err)
            if not chs or #chs == 0 then K.info("No channel found. " .. tostring(err or ""), 5) return end
            local names = {}
            for _, c in ipairs(chs) do names[#names + 1] = c.name end
            K.choose("Subscribe to…", names, function(i)
                App.subscribe(chs[i].id, chs[i].name)
                if App.browser.roots[3] then App.fillSubs(App.browser.roots[3]) end
                App.browser:refresh("ui")
            end)
        end)
    end
    if direct and prefill then return resolve(prefill) end
    K.input("Add a channel", "youtube.com/@name, @handle, UC… id or a name", resolve, prefill)
end

function App.importSubs()
    if not App.store:signedIn() then
        K.info("Sign in with Google first: Library → Google account.", 5)
        return
    end
    K.work("Importing your subscriptions…", function() return A.mySubscriptions(App.store) end, function(list, err)
        if not list then K.info(tostring(err), 6) return end
        local n = 0
        for _, c in ipairs(list) do if not App.store:isSub(c.id) then n = n + 1 end end
        local merged = {}
        for _, c in ipairs(list) do merged[#merged + 1] = { id = c.id, name = c.name } end
        for _, c in ipairs(App.store:subs()) do
            local found = false
            for _, m in ipairs(merged) do if m.id == c.id then found = true end end
            if not found then merged[#merged + 1] = c end
        end
        App.store:set("subs", merged); App.store:set("feed_cache2", nil); App.store:flush()
        App.feed_items = nil
        if App.browser.roots[3] then App.fillSubs(App.browser.roots[3]) end
        App.browser:refresh("ui")
        K.info(string.format("Imported %d subscriptions (%d new). Home now shows their latest videos.", #list, n), 6)
        App.reloadFeed()
    end)
end

function App.itemMenu(it, v)
    local saved = App.store:isSaved(it.id)
    local opts = { "▶ Play", saved and "☆ Remove from Saved" or "☆ Save (watch later)", "Channel: " .. (it.channel ~= "" and it.channel or "open") }
    K.choose(it.title ~= "" and it.title or it.id, opts, function(i)
        if i == 1 then App.play(it, v and v.items or { it }, 1)
        elseif i == 2 then
            local now = App.store:toggleSaved(it)
            K.info(now and "Saved." or "Removed from Saved.", 2)
        elseif i == 3 and it.channel_id then App.openChannel(it.channel_id, it.channel) end
    end)
end

---------------------------------------------------------------------------------------------------
-- Colour calibration: user correction on top of each mode's CSS filter (applied by Chromium, so it
-- costs the Kobo nothing). White balance (manual warmth/tint x automatic gains) goes through the page's
-- kt.setcal: a multiply-blended colour layer + brightness, standing in for the "url(#ktcal)" placeholder.
---------------------------------------------------------------------------------------------------
local CAL0 = { sat = 1, con = 1, bri = 1, gamma = 1, warm = 0, tint = 0, hue = 0, boost = true }
function App.calib()
    local c = App.store:get("calib", {})
    local out = {}
    for k, v in pairs(CAL0) do if c[k] == nil then out[k] = v else out[k] = c[k] end end
    return out
end
local function r2(x) return math.floor(x * 100 + 0.5) / 100 end
-- mode -> css filter string, svg channel table, signature
-- auto colour balance strength for a mode (0 = off; never in the black & white modes)
function App.awbStrength(mode)
    if mode.grey then return 0 end
    return AWB.LEVELS[App.store:get("autocolor", "gentle")] or 0
end
-- per-channel SVG amplitudes/exponents: manual warmth/tint/gamma times the automatic gains
function App.calTable(mode, gains)
    local c = App.calib()
    local ex = r2(1 / c.gamma)
    local m = { 1 + 0.04 * c.warm, 1 + 0.03 * c.tint, 1 - 0.04 * c.warm }
    gains = gains or { 1, 1, 1 }
    local t = {}
    for i = 1, 3 do t[i] = { math.floor(m[i] * gains[i] * 1000 + 0.5) / 1000, ex } end
    return t
end
-- Settings > "Dither on the Kobo's CPU (Native, B&W modes)" (nat_cpu_dither, off by default): for the
-- black & white / grey modes the Native engine's ktvdec dithers the picture itself, with the mode's
-- brightness / contrast (and the calibration's) folded into its grey curve, at the video rectangle's size;
-- nothing is upscaled, coloured or sharpened here and the panel's own dither is off for these frames.
-- -> nil (setting off, or a mode it doesn't fit) or { fmt = "y8d" | "y8d16", curve = { A, D } }
function App.natPre(mode)
    if not App.store:get("nat_cpu_dither", false) then return nil end
    local fmt = E.preDitherFmt(mode)
    if not fmt then return nil end
    -- the CSS chain as Chromium would get it (gamma as brightness / contrast), folded to v' = A v + D
    local _, A, D = E.parseCSS((App.calibFilter(mode, nil, false)))
    return { fmt = fmt, curve = { A, D } }
end
-- colour correction done on the Kobo (ktyt_eink applyFX) instead of by Chromium's CSS filters
function App.colorOnKobo() return App.store:get("colorfx", true) end
-- the unsharp mask for the chosen strength (nil = off); rebuilt only when the setting changes
function App.sharpener()
    if App.sharp_off then return nil end
    local lv = App.store:get("sharpen", "medium")
    if App.sharp_lv ~= lv then App.sharp_lv, App.sharp = lv, E.makeSharpen(E.SHARPEN[lv] or 0) end
    return App.sharp
end
function App.calibFilter(mode, gains, kobo)
    local c = App.calib()
    local base = mode.css or ""
    if mode.color and not c.boost then base = "" end
    local parts, cal = {}, nil
    local auto = App.awbStrength(mode) > 0
    if auto or c.warm ~= 0 or c.tint ~= 0 then
        cal = App.calTable(mode, gains)
        parts[#parts + 1] = "url(#ktcal)"
    end
    -- gamma can't be done by CSS filters on the player iframe; brighter mid-tones ~ brightness up, contrast down
    if c.gamma ~= 1 and not kobo then -- (on the Kobo the gamma is exact: calTable's exponent)
        parts[#parts + 1] = "brightness(" .. r2(1 + 0.35 * (c.gamma - 1)) .. ") contrast(" .. r2(1 - 0.3 * (c.gamma - 1)) .. ")"
    end
    if c.hue ~= 0 and not mode.grey then parts[#parts + 1] = "hue-rotate(" .. c.hue .. "deg)" end
    if c.sat ~= 1 and not mode.grey then parts[#parts + 1] = "saturate(" .. r2(c.sat) .. ")" end
    if c.con ~= 1 then parts[#parts + 1] = "contrast(" .. r2(c.con) .. ")" end
    if c.bri ~= 1 then parts[#parts + 1] = "brightness(" .. r2(c.bri) .. ")" end
    -- correction first, then the mode's e-ink boost (if kept)
    local css = table.concat(parts, " ") .. (base ~= "" and (" " .. base) or "")
    css = css:gsub("^%s+", "")
    -- (the automatic gains change all the time and go through S:setCal, so they stay out of the signature)
    local sig = css .. "|" .. c.warm .. "/" .. c.tint .. "/" .. c.gamma
    return css ~= "" and css or "none", cal, sig
end
local CAL_PRESETS = {
    { "As shipped (mode boost, no correction)", {} },
    { "Accurate (no boost: closest to the real video)", { boost = false } },
    { "Gentle (light boost)", { boost = false, sat = 1.2, con = 1.05 } },
    { "Vivid (extra saturation)", { sat = 1.15 } },
    { "Fix: picture too blue / cold", { boost = false, warm = 2 } },
    { "Fix: picture too yellow / warm", { boost = false, warm = -2 } },
    { "Fix: picture too green", { boost = false, tint = -2 } },
    { "Fix: picture too dark", { boost = false, gamma = 1.25, bri = 1.05 } },
}
-- Live tuning panel. view = the PlayerView (re-applied instantly) or nil (from Settings).
-- Bluetooth volume. Set on YouTube's player (setVolume), i.e. Chromium scales the PCM before it reaches
-- the FIFO -> GStreamer -> A2DP chain: instant, no audio restart. Steps are ~3 dB apart (the player's
-- volume is linear amplitude, so 50% is only -6 dB); the default is quiet because A2DP headphones that
-- don't sync volume play everything at their own full level.
App.VOL_STEPS = { 0, 1, 2, 3, 5, 7, 10, 14, 20, 28, 40, 56, 80, 100 }
function App.volume() return App.store:get("volume", 20) end
-- "chromium" (normal) or "native" (Kobo's own player, kt_video); KT_YOUTUBE_ENGINE overrides for tests
function App.engine()
    local e = os.getenv("KT_YOUTUBE_ENGINE")
    if e == "native" or e == "chromium" then return e end
    return App.store:get("engine", "chromium")
end
function App.setVolume(v)
    v = math.max(0, math.min(100, math.floor(v + 0.5)))
    App.store:set("volume", v); App.store:flush()
    if App.session then App.session:cmd("vol", v) end
    return v
end
function App.volumeStep(dir)
    local v, st = App.volume(), App.VOL_STEPS
    if dir > 0 then
        for _, s in ipairs(st) do if s > v then return App.setVolume(s) end end
        return App.setVolume(100)
    end
    for i = #st, 1, -1 do if st[i] < v then return App.setVolume(st[i]) end end
    return App.setVolume(0)
end
function App.volumeDialog(view)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dlg
    local function again(fn) return function() fn(); UIManager:close(dlg); App.volumeDialog(view); if view then UIManager:setDirty(view, "ui") end end end
    local v = App.volume()
    dlg = ButtonDialog:new{
        title = "Volume: " .. (v == 0 and "muted" or (v .. "%")) .. (App.sound_dev and ("  ·  " .. App.sound_dev) or ""),
        title_align = "center",
        buttons = {
            { { text = "− Quieter", callback = again(function() App.volumeStep(-1) end) },
              { text = "+ Louder", callback = again(function() App.volumeStep(1) end) } },
            { { text = "Mute", callback = again(function() App.setVolume(0) end) },
              { text = "Quiet (10%)", callback = again(function() App.setVolume(10) end) },
              { text = "Done", callback = function() UIManager:close(dlg); if view then UIManager:setDirty(view, "ui") end end } },
        },
    }
    UIManager:show(dlg)
end

function App.tune(view)
    local ButtonDialog = require("ui/widget/buttondialog")
    local dlg
    local function apply()
        App.store:flush()
        if view and App.session and view.geometry then
            view.geo = view:geometry()
            if view.natLook then view:natLook() end
            App.session:applyGeometry(view.geo, true)
            if view.engine then view.engine:resetStats() end
            view.first_frame = true
        end
    end
    local function reopen() if dlg then UIManager:close(dlg) end; App.tune(view) end
    local function set(k, v)
        local c = App.store:get("calib", {})
        c[k] = v
        App.store:set("calib", c)
        apply(); reopen()
    end
    local c = App.calib()
    local function step(k, d, lo, hi)
        return function() set(k, math.max(lo, math.min(hi, r2(c[k] + d)))) end
    end
    local function row(label, value, k, d, lo, hi, minus, plus)
        return {
            { text = minus or "−", callback = step(k, -d, lo, hi) },
            { text = label .. " " .. value, enabled = false, callback = function() end },
            { text = plus or "+", callback = step(k, d, lo, hi) },
        }
    end
    local function sgn(n) return (n > 0 and "+" or "") .. n end
    local buttons = {
        row("Saturation", string.format("%.2f", c.sat), "sat", 0.1, 0.3, 2.5),
        row("Contrast", string.format("%.2f", c.con), "con", 0.05, 0.6, 1.8),
        row("Brightness", string.format("%.2f", c.bri), "bri", 0.05, 0.6, 1.6),
        row("Gamma", string.format("%.2f", c.gamma), "gamma", 0.1, 0.5, 2.0),
        row("Warmth", sgn(c.warm), "warm", 1, -6, 6, "Cooler", "Warmer"),
        row("Tint", sgn(c.tint), "tint", 1, -6, 6, "Magenta", "Green"),
        row("Hue", sgn(c.hue) .. "°", "hue", 5, -60, 60),
        {
            { text = "Mode boost: " .. (c.boost and "on" or "off"), callback = function() set("boost", not c.boost) end },
            { text = "Presets…", callback = function()
                local names = {}
                for i, pr in ipairs(CAL_PRESETS) do names[i] = pr[1] end
                UIManager:close(dlg)
                K.choose("Colour presets", names, function(i)
                    local t = {}
                    for k, v in pairs(CAL_PRESETS[i][2]) do t[k] = v end
                    App.store:set("calib", t)
                    apply(); App.tune(view)
                end)
            end },
        },
        {
            { text = "Reset", callback = function() App.store:set("calib", {}); apply(); reopen() end },
            { text = "Done", callback = function() UIManager:close(dlg); dlg = nil
                if view then view.flash_now = true; UIManager:setDirty(view, "full") end end },
        },
    }
    local mode = view and view.mode and view:mode()
    local vy = 0
    if view and view.videoRect then
        local _, y, _, h = view:videoRect()
        vy = (y or 0) + (h or 0)
    end
    dlg = ButtonDialog:new{
        title = view and ("Colour · " .. (mode and mode.name or "") .. (mode and mode.grey and " (greyscale mode: colour rows off)" or ""))
            or "Colour calibration (open a video to see changes live)",
        buttons = buttons, width_factor = 1,
        anchor = view and function() return Geom:new{ x = 0, y = vy, w = Screen:getWidth(), h = 0 }, true end or nil,
    }
    UIManager:show(dlg)
end

---------------------------------------------------------------------------------------------------
-- Settings & help
---------------------------------------------------------------------------------------------------
function App.openSettings()
    local s = App.store
    local function rows()
        local mode = E.BY_KEY[s:get("mode", "hybrid")] or E.MODES[1]
        local q = s:get("quality", "small")
        local qn = ({ tiny = "144p (lightest)", small = "240p", medium = "360p", large = "480p (heavy)" })[q] or q
        return {
            { icon = "◐", icon_bg = RED, text = "Refresh mode: " .. mode.name, sub = mode.about, fn = function() App.chooseMode() end },
            { icon = "◑", icon_bg = K.C.purple or K.C.blue, text = "Colour calibration", sub = "Saturation, contrast, gamma, warmth, tint, hue; tap Tune in the player to adjust live", fn = function() App.tune(nil) end },
            { icon = "Q", icon_bg = K.C.blue, text = "Video quality: " .. qn, sub = "Lower = smoother on the Kobo's CPU (decoding is software)", fn = function() App.chooseQuality() end },
            { icon = "▤", icon_bg = K.C.green or K.C.blue, text = "Capture size: " .. ({ auto = "Automatic", third = "Third (fastest)", half = "Half", full = "Full" })[s:get("capture", "auto")],
              sub = "Smaller: Chromium draws fewer pixels, frames are scaled up here. Half keeps all the detail up to 360p, a third up to 144p", fn = function()
                local keys = { "auto", "third", "half", "full" }
                K.choose("Capture size", { "Automatic (third for 144p, full for 480p, else half)", "Third (fastest, softer)", "Half (same detail up to 360p)", "Full (sharpest at 480p)" }, function(i)
                    s:set("capture", keys[i]); s:flush()
                    if App.player and App.player.visible then App.player:applyCapture() end
                    App.refreshTop()
                end) end },
            { icon = "▣", icon_bg = K.C.brown, text = "Codec: " .. (s:get("codec", "auto") == "h264" and "H.264 only" or "Automatic (VP9/AV1, faster on the Kobo)"),
              sub = "Automatic is faster here (H.264 measured much slower on the device); H.264 only if a video won't play", fn = function()
                local c = s:get("codec", "auto") == "h264" and "auto" or "h264"
                s:set("codec", c); s:flush()
                App.session.opts.codec = c
                if App.session:isUp() then App.session:stop(function() App.session:start() end) end
            end },
            { icon = "⚙", icon_bg = K.C.orange, text = "Engine: " .. (App.engine() == "native" and "Native (Kobo's own player, experimental)" or "Chromium (normal)"),
              sub = PL.nativeAvailable() and "Native: Chromium only finds the video, the Kobo decodes and draws it itself (no screen capture: faster, smoother). If a video won't play natively it falls back to Chromium. Chromium: the normal way"
                  or "Native needs the kobotools video engine (kt_video): run Updates", fn = function()
                K.choose("Engine", { "Chromium (normal)", "Native (experimental, faster)" }, function(i)
                    local e = i == 2 and "native" or "chromium"
                    if e == App.engine() then return end
                    if e == "native" and not PL.nativeAvailable() then
                        K.info("The video engine (kt_video) isn't installed yet: run Updates first.", 4); return
                    end
                    s:set("engine", e); s:flush()
                    App.session.opts.native = e == "native"
                    if App.session:isUp() then App.session:stop(function() App.session:start() end) end
                    App.refreshTop()
                end) end },
            { icon = "▶", icon_bg = RED, text = "Streams: " .. (s:get("direct", true) and "direct (whole video)" or "YouTube embed only"),
              sub = "Direct: plays YouTube's stream addresses itself, so videos aren't cut off after ~45 s; the embed is used only when a video refuses. Embed only: the old way", fn = function()
                s:set("direct", not s:get("direct", true)); s:flush()
                App.session.opts.direct = s:get("direct", true)
                if App.session:isUp() then App.session:stop(function() App.session:start() end) end
            end },
            { icon = "♫", icon_bg = K.C.purple, text = "Sound: " .. (s:get("sound", "auto") == "off" and "off"
                    or (App.sound_dev and ("on (" .. App.sound_dev .. ")") or "Bluetooth headphones (none connected)")),
              sub = "Plays through Bluetooth headphones connected in the Bluetooth app. Tap to re-check / switch", fn = function()
                K.choose("Sound", { "Bluetooth headphones (auto) — re-check now", "Off" }, function(i)
                    s:set("sound", i == 1 and "auto" or "off"); s:flush()
                    App.restartForSound(); App.refreshTop() end) end },
            { icon = "♪", icon_bg = K.C.purple, text = "Volume: " .. (App.volume() == 0 and "muted" or (App.volume() .. "%")),
              sub = "Headphone volume (also the ♪ button in the player)", fn = function() App.volumeDialog(nil) end },
            { icon = "CC", icon_bg = BLACK, text = "Captions: " .. (s:get("cc", true) and "on" or "off"), sub = "The Clara Colour has no speaker: captions recommended", fn = function()
                s:set("cc", not s:get("cc", true)); s:flush() end },
            { icon = "⏭", icon_bg = K.C.green, text = "Autoplay next: " .. (s:get("autoplay", true) and "on" or "off"), sub = "Plays the next video of the list when one ends", fn = function()
                s:set("autoplay", not s:get("autoplay", true)); s:flush() end },
            { icon = "▦", icon_bg = K.C.teal, text = "Dithering: " .. ({ auto = "Automatic", ordered = "Ordered (stable)", diffusion = "Diffusion (smooth)" })[s:get("dither2", "auto")],
              sub = "Automatic: smooth in colour, stable grid in black & white. Ordered can show a dot screen in colour", fn = function()
                local d = ({ auto = "ordered", ordered = "diffusion", diffusion = "auto" })[s:get("dither2", "auto")] or "auto"
                s:set("dither2", d); s:flush(); E.dither_algo = d; App.refreshTop() end },
            { icon = "◇", icon_bg = K.C.orange, text = "Sharpen: " .. ({ off = "off", light = "light", medium = "medium", strong = "strong" })[s:get("sharpen", "medium")],
              sub = "Crisper edges after the e-ink dither (an unsharp mask on the Kobo, before the picture is dithered)", fn = function()
                K.choose("Sharpen", { "Off", "Light", "Medium", "Strong" }, function(i)
                    s:set("sharpen", ({ "off", "light", "medium", "strong" })[i]); s:flush(); App.refreshTop() end) end },
            { icon = "⚙", icon_bg = K.C.navy, text = "Colour processing: " .. (s:get("colorfx", true) and "on the Kobo (faster)" or "in Chromium"),
              sub = "On the Kobo: Chromium skips its colour filters (about a third less work per frame), exact gamma", fn = function()
                s:set("colorfx", not s:get("colorfx", true)); s:flush()
                if App.player and App.player.visible and App.player.item then App.player:applyCapture() end
                App.refreshTop() end },
            { icon = "≋", icon_bg = K.C.teal, text = "Playback report",
              sub = "fps, timings and stream breaks of the last 12 videos, measured on this Kobo", fn = function() App.playReport() end },
            { icon = "◐", icon_bg = K.C.orange, text = "Auto colour balance: " .. ({ off = "off", gentle = "gentle", strong = "strong" })[s:get("autocolor", "gentle")],
              sub = "Fixes orange / blue-tinted videos by itself, per video. Strong = more neutral, gentle keeps sunsets warm", fn = function()
                local d = ({ gentle = "strong", strong = "off", off = "gentle" })[s:get("autocolor", "gentle")] or "gentle"
                s:set("autocolor", d); s:flush(); App.refreshTop() end },
            { icon = "♪", icon_bg = K.C.blue, text = "Sound delay (lip sync): " .. s:get("av_delay_ms", 200) .. " ms",
              sub = "Holds the sound back so it matches the e-ink picture. Words before lips: more. Lips first: less", fn = function()
                local opts = { 0, 100, 200, 300, 400, 500, 600, 800, 1000 }
                local names = {}
                for i, v in ipairs(opts) do names[i] = v .. " ms" end
                K.choose("Sound delay (applies after pause / next video)", names, function(i)
                    s:set("av_delay_ms", opts[i]); s:flush(); require("ktyt_audio").setDelay(opts[i] / 1000); App.refreshTop() end) end },
            { icon = "◉", icon_bg = BLACK, text = "Colour reset (flash): " .. (s:get("flash_every", 0) > 0 and ("after " .. s:get("flash_every", 0) .. " frames of motion") or "never"),
              sub = "Stops colours drifting; counts only the parts of the picture that moved", fn = function()
                K.choose("Colour reset flash", { "After 60 frames of motion", "After 120 frames of motion", "After 300 frames of motion", "Never" }, function(i)
                    s:set("flash_every", ({ 60, 120, 300, 0 })[i]); s:flush(); App.refreshTop() end) end },
            { icon = "✦", icon_bg = K.C.orange, text = "Ghost cleanup: every " .. s:get("hq_every", 40) .. " frames", sub = "A sharp non-flashing frame in the fast modes (0 = never)", fn = function()
                K.choose("Ghost cleanup", { "Every 20 frames", "Every 40 frames", "Every 80 frames", "Never" }, function(i)
                    s:set("hq_every", ({ 20, 40, 80, 0 })[i]); s:flush(); App.refreshTop() end) end },
            { icon = "↻", icon_bg = K.C.purple, text = "Landscape direction: " .. (s:get("rot", 90) == 90 and "top on the right" or "top on the left"),
              sub = "Which way to hold the Kobo in full screen", fn = function() s:set("rot", s:get("rot", 90) == 90 and 270 or 90); s:flush() end },
            { icon = "⏱", icon_bg = K.C.teal, text = "Wait for panel between frames: " .. (s:get("wait_panel", true) and "on" or "off"),
              sub = "Off = faster fast modes (A2/DU). Turn on if the picture smears or stutters", fn = function()
                s:set("wait_panel", not s:get("wait_panel", true)); s:flush(); E.wait_complete = s:get("wait_panel", true) end },
            { icon = "⏲", icon_bg = K.C.teal, text = "Latency log: " .. (({ off = "off", on = "on", probe = "on + exact timings" })[s:get("lat_log", "off")] or "off"),
              sub = "Times every screen update (Playback report). Exact timings pause one frame in 25", fn = function()
                s:set("lat_log", ({ off = "on", on = "probe", probe = "off" })[s:get("lat_log", "off")] or "off"); s:flush()
                E.configure(function(k, d) return s:get(k, d) end); App.refreshTop() end },
            { icon = "░", icon_bg = K.C.orange, text = "Colour dither (fast modes): " .. (({ off = "hardware", bluenoise = "blue noise", bayer = "Bayer grid" })[s:get("sw_dither", "off")] or "hardware"),
              sub = "Experimental: a stable pattern flips fewer pixels per frame (less ghosting)", fn = function()
                s:set("sw_dither", ({ off = "bluenoise", bluenoise = "bayer", bayer = "off" })[s:get("sw_dither", "off")] or "off"); s:flush()
                E.configure(function(k, d) return s:get(k, d) end); App.refreshTop() end },
            { icon = "◐", icon_bg = K.C.purple, text = "DU before A2: " .. (s:get("a2_prep", false) and "on" or "off"),
              sub = "Experimental: black & white motion starts from clean black & white after a colour redraw", fn = function()
                s:set("a2_prep", not s:get("a2_prep", false)); s:flush()
                E.configure(function(k, d) return s:get(k, d) end); App.refreshTop() end },
            { icon = "▭", icon_bg = K.C.blue, text = "One rectangle for full-screen motion: " .. ((s:get("flow_bbox", 0) or 0) > 0 and "on" or "off"),
              sub = "Experimental (Flow modes): one screen update instead of many when nearly everything moved", fn = function()
                s:set("flow_bbox", (s:get("flow_bbox", 0) or 0) > 0 and 0 or 0.85); s:flush()
                E.configure(function(k, d) return s:get(k, d) end); App.refreshTop() end },
            { icon = "▦", icon_bg = K.C.blue, text = "Flow rectangles: " .. (s:get("flow_merge", "cost") == "legacy" and "legacy" or "cost model"),
              sub = "Experimental (Flow modes): how changed blocks become screen updates. Cost model: fewest updates for the area; legacy: the older merge", fn = function()
                s:set("flow_merge", s:get("flow_merge", "cost") == "legacy" and "cost" or "legacy"); s:flush()
                E.configure(function(k, d) return s:get(k, d) end); App.refreshTop() end },
            { icon = "↓", icon_bg = K.C.green or K.C.blue, text = "Download ahead (Native): " .. (s:get("yt_cache", "off") == "ahead" and "on" or "off"),
              sub = "Native engine: saves the video to the Kobo up to 3 min ahead of the picture (no Wi-Fi stalls, quick seeks); a video saved to the end plays again with no network", fn = function()
                s:set("yt_cache", s:get("yt_cache", "off") == "ahead" and "off" or "ahead"); s:flush(); App.refreshTop() end },
            { icon = "MB", icon_bg = K.C.green or K.C.blue, text = "Download-ahead storage: " .. PL.cacheSizeName(s:get("yt_cache_mb", 2048)),
              sub = "Most space the saved videos may take on the Kobo; the least recently played go first", fn = function()
                local names = {}
                for i, mb in ipairs(PL.CACHE_SIZES) do names[i] = PL.cacheSizeName(mb) end
                K.choose("Download-ahead storage", names, function(i)
                    s:set("yt_cache_mb", PL.CACHE_SIZES[i]); s:flush(); App.refreshTop() end) end },
            { icon = "PC", icon_bg = K.C.navy or K.C.blue, text = "PC transcode (Native): " .. (s:get("yt_pc_transcode", false) and "on" or "off"),
              sub = "Needs the PC bridge (tools/cc-bridge.py) running with yt-dlp and ffmpeg installed on the PC. The PC makes the video at the screen's size: less work for the Kobo, and videos start without Chromium. If the PC doesn't answer, Chromium plays as usual", fn = function()
                s:set("yt_pc_transcode", not s:get("yt_pc_transcode", false)); s:flush(); App.refreshTop() end },
            { icon = "▒", icon_bg = K.C.teal, text = "Dither on the Kobo's CPU (Native, B&W modes): " .. (s:get("nat_cpu_dither", false) and "on" or "off"),
              sub = "Experimental: in the Black & white and Greyscale modes the Native engine dithers the picture itself (a stable pattern, at full size) and the panel shows it as it is. Not used by Flow greyscale or the colour modes", fn = function()
                s:set("nat_cpu_dither", not s:get("nat_cpu_dither", false)); s:flush()
                if App.player and App.player.visible and App.player.item then App.player:natLook() end
                App.refreshTop() end },
            { icon = "⇄", icon_bg = K.C.teal, text = "Frame requests (Chromium): " .. (({ auto = "automatic", early = "1 ahead", early2 = "2 ahead", classic = "classic" })[s:get("sc_ack", "classic")] or "classic"),
              sub = "How many frames Chromium makes ahead (automatic: 2 when it is the bottleneck, else 1). Classic (default): the timing measured on the Kobo", fn = function()
                local n = ({ auto = "early", early = "early2", early2 = "classic", classic = "auto" })[s:get("sc_ack", "classic")] or "auto"
                s:set("sc_ack", n); s:flush(); App.refreshTop() end },
            { icon = "⚙", icon_bg = K.C.red or RED, text = "Full CPU speed while playing: " .. (s:get("cpu_boost", true) and "on" or "off"),
              sub = "Much smoother on battery; uses a little more battery", fn = function() s:set("cpu_boost", not s:get("cpu_boost", true)); s:flush() end },
            { icon = "⚡", icon_bg = K.C.teal, text = "Warm up player at start: " .. (s:get("prewarm", true) and "on" or "off"),
              sub = "Starts Chromium while you browse (first start can take a minute)", fn = function() s:set("prewarm", not s:get("prewarm", true)); s:flush() end },
            { icon = "#", icon_bg = GREY, text = "Region for Trending: " .. s:get("region", "US"), sub = "Two-letter country code", fn = function()
                K.input("Region (ISO country code)", "US", function(t) t = (t or ""):upper():gsub("[^A-Z]", ""):sub(1, 2)
                    if #t == 2 then s:set("region", t); s:set("tshorts", nil); s:flush(); App.refreshTop() end end, s:get("region", "US")) end },
            { icon = "N", icon_bg = GREY, text = "Channels in Home feed: " .. s:get("feed_channels", 40), sub = "More = slower refresh (one request per channel)", fn = function()
                K.choose("Channels in the feed", { "20", "40", "80", "150" }, function(_, t) s:set("feed_channels", tonumber(t)); s:flush(); App.refreshTop() end) end },
        }
    end
    local v = { kind = "rows", title = "Playback & e-ink", page = 1 }
    -- rebuilt on every show; each action re-shows (dialog-based ones refresh from their own callback)
    v.onShow = function()
        v.rows = rows()
        for _, r in ipairs(v.rows) do
            local f = r.fn
            r.fn = function() f(); App.refreshTop() end
        end
    end
    App.browser:push(v)
end
function App.refreshTop()
    local v = App.browser:view()
    if v and v.onShow then v.onShow(v) end
    App.browser:refresh("ui")
end

function App.chooseMode(cb)
    local names = {}
    local cur = App.store:get("mode", "hybrid")
    for _, m in ipairs(E.MODES) do names[#names + 1] = (m.key == cur and "● " or "") .. m.group .. " · " .. m.name end
    K.choose("Refresh mode (Settings explains each)", names, function(i)
        App.store:set("mode", E.MODES[i].key); App.store:flush()
        if cb then cb(E.MODES[i]) end
        App.refreshTop()
    end)
end
-- Fraction of the panel size Chromium renders the video at (see ktyt_player capSize).
function App.captureScale()
    local c = App.store:get("capture", "auto")
    if c == "full" then return 1 end
    if c == "half" then return 0.5 end
    if c == "third" then return 1 / 3 end
    -- automatic: never capture many more pixels than the stream has (144p = 256x144 < a third of the panel)
    local q = App.store:get("quality", "small")
    return q == "large" and 1 or (q == "tiny" and 1 / 3 or 0.5)
end
function App.chooseQuality(cb)
    local keys = { "tiny", "small", "medium", "large" }
    K.choose("Video quality", { "144p (lightest, blurriest)", "240p (recommended)", "360p", "480p (heavy for the Kobo)" }, function(i)
        App.store:set("quality", keys[i]); App.store:flush()
        if App.player and App.player.visible and App.player.item then App.player:applyCapture() end -- auto capture follows quality
        if cb then cb(keys[i]) end
        App.refreshTop()
    end)
end

function App.modeGuide()
    local out = {}
    for _, m in ipairs(E.MODES) do out[#out + 1] = "• " .. m.group .. " · " .. m.name .. " — " .. m.about end
    return table.concat(out, "\n")
end

function App.help()
    K.viewer("YouTube for Kobo", table.concat({
        "HOW IT PLAYS",
        "Videos play inside the bundled Chromium engine (installed with the Chromium app): straight from YouTube's video servers, the way YouTube's own apps get them, or in YouTube's embedded player for the few videos that refuse that (live streams, some music and kids' videos). Instead of screenshots of a whole web page, the app streams just the video picture and drives the e-ink panel itself with the fastest waveform for the mode you choose.",
        "",
        "REFRESH MODES (Kobo Clara Colour) — pick with ◐ / Colour button in the player",
        App.modeGuide(),
        "Classic = the whole picture changes at once. Streaming = the picture is cut into bands refreshed one after another (the panel works on several at the same time), so it rolls smoothly instead of jumping. Hybrid = only moving parts are refreshed fast; parts that stop moving are redrawn in full colour.",
        "Paused frames are redrawn in full quality. In fast modes a sharp frame is mixed in every N frames to clear ghosting (Settings).",
        "The live frame rate is shown under the video.",
        "",
        "SOUND",
        "The Clara Colour has no speaker or headphone jack, so videos play muted with captions on (CC button).",
        "",
        "CONTROLS",
        "Tap the video: pause/play. Swipe left/right on it: ±10 s. Shorts: swipe up for the next, down for the previous. ⛶ = landscape full screen.",
        "In lists: swipe up/down to turn pages, left/right to switch tabs; hold a video for Save / channel.",
        "",
        "GOOGLE ACCOUNT",
        "Library → Google account. Signing in uses Google's official “sign in on another device” flow: you get a code, open google.com/device on your phone and approve. You need your own free Google Cloud OAuth client (type “TVs and Limited Input devices”, YouTube Data API v3 enabled) — the Account page explains the 3-minute setup. An API key is optional (it's only a fallback).",
        "Without any of this everything else still works: Home/Shorts mix a built-in catalogue of ~4000 videos and Shorts with the newest uploads of popular (or your) channels, and search, topics and channel pages read YouTube's public web pages. Thumbnails download 4 at a time in the background and the next page is preloaded.",
        "",
        "DATA",
        "Subscriptions, history and settings are stored in .kobotools/youtube on the Kobo. Thumbnails are cached in /tmp.",
    }, "\n"))
end

---------------------------------------------------------------------------------------------------
-- Account (Google sign-in, OAuth device flow)
---------------------------------------------------------------------------------------------------
function App.openAccount()
    local v = { kind = "account", title = "Google account", page = 1 }
    App.browser:push(v)
end

function App.paintAccount(br, bb, v, x, y, w, h)
    local u, L = br.u, br.L
    local s = App.store
    local px = math.floor(28 * u)
    local yy = y + math.floor(24 * u)
    local bx, bw, bh = L.side, br.W - 2 * L.side, math.floor(96 * u)
    local function btn(text, fn, bg, fg)
        button(bb, bx, yy, bw, bh, text, math.floor(30 * u), { bg = bg, fg = fg, border = bg })
        br:addHit(bx, yy, bw, bh, fn)
        yy = yy + bh + math.floor(18 * u)
    end
    local function para(text, color)
        for l in tostring(text):gmatch("[^\n]+") do
            yy = yy + drawLines(bb, wrap(l, px, bw, 12), px, bx, yy, color or BLACK, false, 1.3)
        end
        yy = yy + math.floor(14 * u)
    end
    if v.flow then
        -- device flow in progress: show the code big, plus a QR code of the URL
        local f = v.flow
        para("On your phone or computer, open:")
        K.drawText(bb, f.verification_url or "google.com/device", math.floor(44 * u), 0, yy, br.W, math.floor(70 * u), K.C.blue, true)
        yy = yy + math.floor(84 * u)
        para("and enter this code:")
        K.rrect(bb, bx, yy, bw, math.floor(140 * u), LIGHT, 20)
        K.drawText(bb, f.user_code or "", math.floor(82 * u), bx, yy, bw, math.floor(140 * u), BLACK, true)
        yy = yy + math.floor(164 * u)
        local ok, made, qr = pcall(function() return require("ffi/qrencode").qrcode(f.verification_url or "https://www.google.com/device") end) -- returns true, matrix
        if ok and made and type(qr) == "table" then
            local n = #qr
            local size = math.floor(300 * u)
            local m = math.floor(size / n)
            local qx = math.floor((br.W - m * n) / 2)
            K.fill(bb, qx - 16, yy - 16, m * n + 32, m * n + 32, WHITE)
            for cx, col in ipairs(qr) do
                for cy, val in ipairs(col) do
                    if val > 0 then bb:paintRect(qx + (cx - 1) * m, yy + (cy - 1) * m, m, m, BLACK) end
                end
            end
            yy = yy + m * n + math.floor(30 * u)
        end
        para(f.msg or "Waiting for you to approve… (this page updates by itself)", GREY)
        btn("Cancel", function() v.flow = nil; br:refresh("ui") end)
        return
    end
    if s:signedIn() then
        local me = s:get("me")
        para("Signed in" .. (me and me.name and (" as " .. me.name) or "") .. ".")
        para("Home shows the newest uploads of your subscriptions. Liked videos and playlists are in the Library. Like and Subscribe in the player go to your account.", GREY)
        btn("Import my subscriptions", function() App.importSubs() end, RED, WHITE)
        btn("Sign out", function()
            K.confirm("Sign out of Google on this Kobo?", function()
                K.work("Signing out…", function() A.signOut(s) end, function() br:refresh("ui") end)
            end, "Sign out")
        end)
    else
        local cid = s:oauthClient()
        para("Sign in with Google to get your subscriptions, likes and playlists, and to like and subscribe from the Kobo.")
        if cid then
            btn("Sign in with Google", function() App.startSignIn(v) end, RED, WHITE)
        else
            para("One-time setup (about 3 minutes, free, on a computer):", BLACK)
            para("1. console.cloud.google.com → create a project.\n2. APIs & Services → Library → enable “YouTube Data API v3”.\n3. OAuth consent screen → External, add your Google address as a test user.\n4. Credentials → Create credentials → OAuth client ID → type “TVs and Limited Input devices”.\n5. Download the JSON and copy it into the .kobotools/youtube folder on the Kobo over USB (any name starting with client_secret), or type the ID and secret below.", GREY)
            btn("Type client ID and secret", function()
                K.input("OAuth client ID", "….apps.googleusercontent.com", function(id)
                    id = (id or ""):gsub("%s", "")
                    if id == "" then return end
                    K.input("OAuth client secret", "GOCSPX-…", function(sec)
                        s:set("client_id", id); s:set("client_secret", (sec or ""):gsub("%s", "")); s:flush()
                        br:refresh("ui")
                    end)
                end)
            end, RED, WHITE)
        end
        local key = s:apiKey()
        btn(key and "API key set — change" or "Use an API key (optional fallback)", function()
            K.input("YouTube Data API key", "AIza…", function(k)
                k = (k or ""):gsub("%s", "")
                s:set("api_key", k ~= "" and k or nil); s:flush(); br:refresh("ui")
            end, key)
        end)
        para("Everything else (Home, Shorts, channels, playback) works without an account.", GREY)
    end
end

function App.startSignIn(v)
    K.work("Contacting Google…", function() return A.deviceCode(App.store) end, function(d, err)
        if not d then K.info("Google sign-in failed: " .. tostring(err), 8) return end
        v.flow = d
        d.deadline = os.time() + (tonumber(d.expires_in) or 1800)
        local interval = tonumber(d.interval) or 5
        App.browser:refresh("ui")
        local function poll()
            if v.flow ~= d or App.closing then return end
            if os.time() > d.deadline then
                d.msg = "The code expired. Tap Cancel and try again."; App.browser:refresh("ui") return
            end
            local r, e = A.pollToken(App.store, d.device_code)
            if r == "ok" then
                local me = A.me(App.store)
                if me then App.store:set("me", me); App.store:flush() end
                v.flow = nil
                App.browser:refresh("ui")
                K.confirm("Signed in" .. (me and (" as " .. me.name) or "") .. ".\n\nImport your YouTube subscriptions now?", function() App.importSubs() end, "Import")
                return
            elseif r == "slow_down" then interval = interval + 5
            elseif not r then d.msg = "Error: " .. tostring(e); App.browser:refresh("ui") return end
            UIManager:scheduleIn(interval, poll)
        end
        UIManager:scheduleIn(interval, poll)
    end)
end

---------------------------------------------------------------------------------------------------
-- Player view
---------------------------------------------------------------------------------------------------
local PlayerView = InputContainer:extend{ name = "kt_youtube_player", covers_fullscreen = true }

function PlayerView:init()
    local W, H = Screen:getWidth(), Screen:getHeight()
    self.W, self.H, self.u = W, H, W / 1072
    self.dimen = Geom:new{ x = 0, y = 0, w = W, h = H }
    self.ges_events = {
        Tap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        Swipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
        Hold = { GestureRange:new{ ges = "hold", range = self.dimen } },
    }
    self.key_events = { Back = { { "Back" } } }
    self.hits = {}
    self.visible = false
    self.engine = E.new()
    self.decoder = E.newDecoder()
    self.upscaler = E.newDecoder() -- its own buffer pool (see E.upscale)
    self.since_hq = 0
end
function PlayerView:getSize() return Geom:new{ w = self.W, h = self.H } end

-- forget the last shown frame (decoder-owned buffers are recycled, not freed)
function PlayerView:dropFrame()
    -- pool buffers (decoder's, or the upscaler's in Turbo colour) are recycled: freeing one here left
    -- the pool pointing at freed memory -> segfault at the next decode after a Chromium restart
    if self.frame_bb and not self.decoder:owns(self.frame_bb) and not self.upscaler:owns(self.frame_bb) then
        self.frame_bb:free()
    end
    self.frame_bb = nil
    self.pending, self.info_due = nil, nil
end

function PlayerView:mode() return E.BY_KEY[App.store:get("mode", "hybrid")] or E.MODES[1] end

function PlayerView:geometry()
    local kind = self.item.short and "short" or (self.full and "full" or "normal")
    local g = PL.geometry(kind, self.W, self.H)
    if kind == "full" then
        g.rot = App.store:get("rot", 90)
    end
    local mode = self:mode()
    local st = App.awbStrength(mode)
    if not self.awb or self.awb.strength ~= st then self.awb = AWB.new(st) end
    local kobo = App.colorOnKobo()
    g.filter, g.cal, g.calsig = App.calibFilter(mode, self.awb:gains(), kobo)
    self.fx = nil
    if kobo then
        local sat, A, D, rest = E.parseCSS(g.filter)
        self.fx_css = { sat = sat, A = A, D = D }
        g.filter, g.cal = (rest ~= "" and rest or "none"), nil -- Chromium keeps only what we can't fold (hue)
        self:buildFX(mode, self.awb:gains())
    end
    g.cap = App.captureScale()
    return g
end

-- (re)build the Kobo-side colour tables: calibration gains x auto colour balance gains, exact gamma,
-- then the mode's boost and the person's saturation / brightness / contrast
function PlayerView:buildFX(mode, gains)
    if not self.fx_css then return end
    local t = App.calTable(mode, gains)
    local c = self.fx_css
    self.fx = E.makeFX{ gains = { t[1][1], t[2][1], t[3][1] }, ex = t[1][2], sat = c.sat, A = c.A, D = c.D }
end

-- Playback report: what each video actually got on this Kobo (fps, timings, stream breaks), kept for
-- the last 12 videos and shown in Settings -> Playback report. Lets you compare settings on the device.
function PlayerView:endDiag()
    local d = self.diag
    self.diag = nil
    if not d or (d.n == 0 and #d.breaks == 0) then return end
    local log = App.store:get("playlog", {})
    table.insert(log, 1, {
        t = d.t0, secs = os.time() - d.t0, title = d.title, mode = d.mode, size = d.size, fx = d.fx,
        fps = d.fps_n > 0 and d.fps_s / d.fps_n or 0, dec = d.n > 0 and d.dec / d.n * 1000 or 0,
        pres = d.n > 0 and d.pres / d.n * 1000 or 0, wait = d.n > 0 and d.wait / d.n * 1000 or 0,
        frames = d.n, breaks = d.breaks, ended = d.ended,
        ack = d.ack, cap = d.cap and d.cap * 1000 or nil,
        opts = E.activeOptions and E.activeOptions() or nil,
        lat = self.engine and self.engine.latText and self.engine:latText() or nil,
    })
    if self.engine and self.engine.latCSV then pcall(self.engine.latCSV, self.engine, K.dataDir("youtube") .. "/latency.csv") end
    while #log > 12 do table.remove(log) end
    App.store:set("playlog", log); App.store:flush()
end

function PlayerView:open(it, list, idx)
    self:endDiag()
    if self.engine and self.engine.latReset then self.engine:latReset() end
    self.diag = { t0 = os.time(), title = tostring(it.title or it.id or "?"), n = 0, dec = 0, pres = 0, wait = 0,
        fps_s = 0, fps_n = 0, breaks = {} }
    self.item, self.list, self.idx = it, list or { it }, idx or 1
    self.status = {}
    self.paused_hq = false
    self.error_shown = nil
    self.recover_n, self.good_t, self.stall_t, self.recover_at = 0, nil, nil, nil
    self.liked = nil
    self:dropFrame()
    self.awb = nil -- new video: new colour balance
    self.geo = self:geometry()
    self.engine:resetStats()
    self.since_hq = 0
    self.first_frame = true
    App.store:addHistory(it)
    local S = App.session
    -- memory for the video: no thumbnail downloads while playing, keep only recent thumbnails
    N.setMode("playing")
    Thumbs.trim(36)
    local mem = PL.memAvailableMB()
    if mem and mem < 150 then pcall(N.stopDownloads) end
    -- (S:load starts Chromium when it is needed: not for a Native fast start from the PC or saved addresses)
    if App.store:get("cpu_boost", true) then App.cpuBoost(true) end
    S:setQuality(App.store:get("quality", "small"))
    self:natLook()
    S:applyGeometry(self.geo)
    local start = (not it.short) and App.store:resumePos(it.id) or 0
    S.cc = App.store:get("cc", true) -- (known before the load: a PC bridge start asks for the caption track)
    S:load(it.id, start)
    S:cmd("cc", App.store:get("cc", true))
    S:cmd("vol", App.volume())
    self.cc_sent = false
    S:startScreencast(self:mode().jpeg, true)
    if not self.visible then
        self.visible = true
        UIManager:show(self)
    end
    -- nobody taps during a video: without this AutoSuspend sleeps the Kobo (and its Wi-Fi) mid-video
    self:setAwake(true)
    UIManager:setDirty(self, "full")
    App.schedule(0.05)
end

-- the Native engine's picture format for the mode (and Settings > Dither on the Kobo's CPU)
function PlayerView:natLook()
    local mode = self:mode()
    App.session:setNativeLook(mode.grey, App.natPre(mode))
end
function PlayerView:applyCapture()
    self.geo = self:geometry()
    self:natLook()
    App.session:applyGeometry(self.geo, true)
    App.session:startScreencast(self:mode().jpeg, true)
end

function PlayerView:videoRect() local g = self.geo; return g.x, g.y, g.vw, g.vh end

function PlayerView:close()
    self:endDiag()
    local S = App.session
    if self.item and self.status and self.status.t then App.store:setResume(self.item.id, self.status.t, self.status.d); App.store:flush() end
    S:cmd("pause")
    S:stopScreencast()
    S:natClose() -- ktvdec stops, and the PC bridge's work on it (a new open() loads the video again)
    App.cpuBoost(false)
    self.visible = false
    self:setAwake(false)
    UIManager:close(self)
    self:dropFrame()
    self.engine:dropShown()
    self.upscaler:free()
    self.decoder:free() -- give the frame buffers back while browsing (Chromium needs the RAM)
    App.browser:refresh("full")
end

function PlayerView:wantsFast()
    local S = App.session
    if S.nat then return true end
    return S.screencasting and (S.state == "ready" or S.frame ~= nil)
end

-- native engine: how long before the panel is free to take ktvdec's newest picture (processing
-- time + a margin for the tick's lateness), so the frame is ready the moment the panel is
local NATLEAD_OLD = os.getenv("KT_YOUTUBE_NATLEAD") == "old" -- tests: the old "panel free" timing
function PlayerView:natLead()
    if NATLEAD_OLD then return 0.012 end
    local d = self.nat_dec or 0.04
    return math.min(0.15, math.max(0.012, d * 1.15 + 0.008))
end

-- the screencast flow control (see PL.newFlow); Settings > "Frame requests" picks its mode
function PlayerView:scFlow()
    local m = App.store:get("sc_ack", "classic")
    if not self.flow then self.flow = PL.newFlow(m) else self.flow:setMode(m) end
    return self.flow
end
-- early frame requests: seconds until the poll loop should run again for the screencast (an ack falls
-- due, or the asked-for frame should be arriving), or nil
function PlayerView:scWakeIn()
    local S, flow = App.session, self.flow
    if not flow or not flow.depth or S.nat then return nil end
    local mode = self:mode()
    local now = E.now()
    local ri = self.engine:readyIn(mode)
    local a = flow:ackIn(S, now, ri, ri + (now - self.engine.last_present), S.frame ~= nil or self.pending ~= nil, self.engine.frames)
    local b = flow:arrivalIn(now)
    -- once the frame is due, look every 8 ms (the 20 ms grid cost ~10 ms of every frame)
    if b then b = math.max(b, 0.008) end
    if a and b then return math.min(a, b) end
    return a or b
end

-- Called by the poll loop: show the newest screencast frame when the panel can take it.
function PlayerView:frameTick()
    local S = App.session
    if S.state == "ready" and not self.cc_sent then self.cc_sent = true; S:cmd("cc", App.store:get("cc", true)); S:cmd("vol", App.volume()) end
    local f = S.frame
    local mode = self:mode()
    local st = self.status or {}
    -- Screencast flow control (PL.newFlow, ktyt_player.lua): Chromium captures a new frame only when
    -- we ack one, so the held frame (S.held) is acked about one capture latency before the panel can
    -- show the frame that ack asks for (as soon as a frame arrives when Chromium is the bottleneck), and
    -- a fixed number of frames is parked so Chromium works 1 or 2 frames ahead (Settings > Frame requests).
    local flow = self:scFlow()
    flow:observe(S, f, self.engine:readyIn(mode), self.pending ~= nil)
    local function maybeAck()
        if S.nat then return end
        local ri = self.engine:readyIn(mode)
        flow:maybeAck(S, E.now(), ri, ri + (E.now() - self.engine.last_present), S.frame ~= nil or self.pending ~= nil,
            self.engine.frames, st.s == 1 and S.screencasting)
    end
    maybeAck()
    -- Decode a frame as soon as it arrives, while the panel is still busy with the previous one, and
    -- present it the moment the panel is ready: decode / colour / sharpen / upscale then cost nothing
    -- in the frame period (they used to sit between "panel ready" and "frame sent", every frame).
    -- A newer frame that arrives first simply replaces the decoded one.
    -- Native engine: the picture comes straight from ktvdec (shared memory), already at capture size
    local nat = S.nat
    local nat_img, nat_pts
    if nat then
        if f then S.frame = nil; f = nil end -- a last screencast frame from before the switch
    end
    -- take the newest picture one processing time before the panel is free: colour / sharpen / upscale
    -- then overlap the running refresh (as with the screencast) instead of sitting between "panel
    -- ready" and "frame sent", yet still run once per shown frame, not on all of ktvdec's pictures
    -- (look first, then get a buffer: while waiting for ktvdec's next picture this runs every few ms)
    self.nat_wait = nil
    if nat and not self.pending and self.engine:readyIn(mode) <= self:natLead() then
        local t = E.now()
        local ok, why = nat:fresh(t)
        if ok then
            local buf = self.decoder:buffer(nat.w, nat.h, nat.bpp == 1 and Blitbuffer.TYPE_BB8 or Blitbuffer.TYPE_BBRGB32, self.frame_bb)
            nat_pts, why = nat:take(buf, t)
            if nat_pts then nat_img = buf end
        end
        if not nat_pts then self.nat_wait = why or "same" end -- App.tick: when to look again
    end
    if f or nat_img then
        local x, y, w, h = self:videoRect()
        local t_dec = E.now()
        local bgr = Screen.isBGRFrameBuffer and Screen:isBGRFrameBuffer()
        local ok, img
        -- frames ktvdec already dithered (Settings > Dither on the Kobo's CPU): at full size, curve applied,
        -- so no colour pass, no sharpening (it would break the pattern) and no upscale here
        local pre = nat_img and S.natPredithered and S:natPredithered()
        if nat_img then
            ok, img = true, nat_img
        else
            S.frame = nil
            local data = require("mime").unb64(f.data)
            ok, img = pcall(self.decoder.decode, self.decoder, data, not mode.grey, self.frame_bb)
        end
        if ok and img and self.fx and not pre then
            local okfx, e = pcall(E.applyFX, img, self.fx, bgr)
            if not okfx then logger.warn("kt_youtube colour:", e); self.fx = nil end
        end
        local sharp = ok and img and not pre and App.sharpener()
        if sharp then
            local oks, e = pcall(E.sharpen, img, sharp, bgr)
            if not oks then logger.warn("kt_youtube sharpen:", e); App.sharp_off = true end
        end
        if ok and img and not pre and (img:getWidth() < w - 8 or img:getHeight() < h - 8) then
            -- reduced-size capture: back up to the video rectangle
            local ok2, up = pcall(E.upscale, img, w, h, self.upscaler, self.frame_bb)
            if ok2 then img = up else ok, img = false, up end
        end
        -- native engine: captions are ours to draw (Chromium drew them into its frames)
        if ok and img and nat_pts and App.store:get("cc", true) then
            local cue = S:cueAt(nat_pts)
            if cue then pcall(self.drawCue, self, img, cue) end
        end
        self.pending = (ok and img) and { img = img, dec = E.now() - t_dec, pre = pre } or nil
        if nat_img and self.pending then
            -- running average of the processing time: how early natLead() takes the next picture
            local d = self.pending.dec
            self.nat_dec = self.nat_dec and (self.nat_dec * 0.8 + d * 0.2) or d
        end
    end
    local pend = self.pending
    if pend and self.engine:ready(mode) then
        self.pending = nil
        local img = pend.img
        local x, y, w, h = self:videoRect()
        do
            -- timing stats (logged every 60 frames; shown in the player's status line)
            local st2 = self.perf or { n = 0, dec = 0, pres = 0 }
            self.perf = st2
            st2.dec = st2.dec + pend.dec
            st2.t_pres = E.now()
        end
        do
            local iw, ih = img:getWidth(), img:getHeight()
            local ox, oy = x + math.max(0, math.floor((w - iw) / 2)), y + math.max(0, math.floor((h - ih) / 2))
            local hq_every = App.store:get("hq_every", 40)
            self.since_hq = self.since_hq + 1
            local fast = mode.wfm ~= E.W.GLRC16 and mode.wfm ~= E.W.GLR16
            local hq = self.first_frame or (hq_every > 0 and fast and mode.strat ~= "tiles" and mode.strat ~= "flow" and self.since_hq >= hq_every)
            if hq then self.since_hq = 0 end
            self.first_frame = false
            local prev = self.frame_bb
            if prev and (prev:getType() ~= img:getType()) then prev = nil end
            -- (pre-dithered frames: the same mode with the panel's dither off)
            self.engine:present(img, prev, ox, oy, x, y, w, h, pend.pre and E.preDithered(mode) or mode, { hq = hq })
            -- the progress / info line rides along with the frame (same waveform, sent right after it)
            -- instead of a separate refresh at a random moment that held up the next frame
            local ir = self.info_due
            if ir then
                self.info_due = nil
                if self.info_draw and UIManager:getTopmostVisibleWidget() == self then
                    K.fill(Screen.bb, ir.x, ir.y, ir.w, ir.h, WHITE)
                    self.info_draw(Screen.bb)
                    self.engine.markers.info = self.engine:rawSubmit(ir.x, ir.y, ir.w, ir.h, mode.wfm, mode.full, mode.cfa, mode.dither)
                end
            end
            local pf = self.perf
            pf.pres = pf.pres + (E.now() - pf.t_pres)
            pf.n = pf.n + 1
            if pf.n >= 60 then
                local d = self.diag
                if d then
                    d.n, d.dec, d.pres, d.wait = d.n + pf.n, d.dec + pf.dec, d.pres + pf.pres, d.wait + (self.engine.sub_wait or 0)
                    local f = self.engine:fps()
                    if f > 0 then d.fps_s, d.fps_n = d.fps_s + f, d.fps_n + 1 end
                    d.mode, d.size, d.fx = mode.key, iw .. "×" .. ih, self.fx and "Kobo" or "Chromium"
                    if not S.nat and flow.cap_lat then d.ack, d.cap = flow.mode .. (flow:ahead() and (", " .. flow:ahead() .. " ahead") or ""), flow.cap_lat end
                end
                logger.info(string.format("kt_youtube perf: %s %dx%d decode %.1f ms, present %.1f ms (driver wait %.1f), %.2f fps",
                    mode.key, iw, ih, pf.dec / pf.n * 1000, pf.pres / pf.n * 1000, (self.engine.sub_wait or 0) / pf.n * 1000, self.engine:fps()) .. string.format(", capture %.0f ms, requests %s/%s ahead | ", (flow.cap_lat or 0) * 1000, flow.mode, tostring(flow:ahead() or "?")) .. App.sysInfo())
                self.perf = nil
                self.engine.sub_wait = 0
            end
            -- Kaleido drift: non-flashing updates leave residual charge, so colours skew more and more
            -- as frames pass. A periodic flashing colour refresh (GCC16) resets the panel.
            -- counted in "whole frames' worth of change": a talking head that only moves a few tiles
            -- flashes far less often than a fast pan, which needs it sooner
            local flash_every = App.store:get("flash_every", 0)
            self.since_flash = (self.since_flash or 0) + (self.engine.changed or 1)
            if self.flash_now or (flash_every > 0 and self.since_flash >= flash_every) then
                self:flashReset(mode)
            end
            -- auto colour balance: sample this frame, nudge Chromium's per-channel gains
            if self.awb and img:getType() == Blitbuffer.TYPE_BBRGB32
                and self.awb:update(img, Screen.isBGRFrameBuffer and Screen:isBGRFrameBuffer(), E.now()) then
                local gn = self.awb:gains()
                local lm = self.awb.last or { 0, 0, 0 }
                logger.info(string.format("kt_youtube awb: gains %.3f %.3f %.3f (frame %.0f %.0f %.0f)", gn[1], gn[2], gn[3], lm[1], lm[2], lm[3]))
                if self.fx then self:buildFX(mode, gn) else S:setCal(App.calTable(mode, gn)) end
            end
            if self.frame_bb and not self.decoder:owns(self.frame_bb) and not self.upscaler:owns(self.frame_bb) then self.frame_bb:free() end
            self.frame_bb = img
            self.frame_off = { ox, oy }
            self.paused_hq = false
            self.last_frame_t = os.time()
        end
        -- Chromium-bound: the ack can be due the moment a frame is shown, not one poll tick later
        if flow.depth then maybeAck() end
    elseif st.s == 2 and not self.paused_hq and self.frame_bb and self.last_frame_t and os.time() - self.last_frame_t >= 1 then
        -- paused: redraw the still frame in full quality once
        self.paused_hq = true
        if App.store:get("flash_every", 0) > 0 then
            self:flashReset(mode) -- a clean, drift-free still
        else
            self.engine:waitIdle()
            local x, y, w, h = self:videoRect()
            self.engine:submit(x, y, w, h, mode, { hq = true })
        end
    end
end

-- one caption cue, white on a black band at the bottom of the picture (native engine)
function PlayerView:drawCue(img, text)
    local iw, ih = img:getWidth(), img:getHeight()
    local RenderText = require("ui/rendertext")
    local c = self.cue_w
    if not c or c.text ~= text or c.iw ~= iw or c.ih ~= ih then
        local Font = require("ui/font")
        -- large bold text (~1/13 of the frame height; e-ink needs it), wrapped into at most 3 lines
        local size = math.max(6, math.floor(ih / 13 / Screen:scaleBySize(1) + 0.5))
        local face = Font:getFace("cfont", size)
        local maxw = math.floor(iw * 0.92)
        local lines, cur = {}, nil
        local function width(t) return RenderText:sizeUtf8Text(0, iw, face, t, true, true).x end
        for para in (text .. "\n"):gmatch("(.-)\n") do
            cur = nil
            for word in para:gmatch("%S+") do
                local try = cur and (cur .. " " .. word) or word
                if cur and width(try) > maxw then lines[#lines + 1] = cur; cur = word else cur = try end
            end
            if cur then lines[#lines + 1] = cur end
        end
        while #lines > 3 do table.remove(lines, 1) end
        local L = {}
        for i, t in ipairs(lines) do
            if width(t) > maxw then t = RenderText:truncateTextByWidth(t, face, maxw, true, true) end
            L[i] = { t = t, w = width(t) }
        end
        c = { text = text, iw = iw, ih = ih, face = face, lines = L,
              lh = math.floor(face.ftsize:getHeightAndAscender() + 0.5),
              asc = select(2, face.ftsize:getHeightAndAscender()) }
        self.cue_w = c
    end
    local n = #c.lines
    if n == 0 then return end
    local padx, pady = math.max(2, math.floor(c.lh * 0.3)), math.max(1, math.floor(c.lh * 0.08))
    local step = c.lh + 2 * pady
    local y0 = ih - math.floor(ih / 30) - n * step
    for i, l in ipairs(c.lines) do
        local by = y0 + (i - 1) * step
        local bw = math.min(iw, l.w + 2 * padx)
        local bx = math.floor((iw - bw) / 2)
        -- see-through backing: darken the picture under the line instead of covering it
        img:darkenRect(bx, by, bw, step, 0.6)
        RenderText:renderUtf8Text(img, bx + padx, by + pady + math.floor(c.asc + 0.5), c.face, l.t, true, true, Blitbuffer.COLOR_WHITE)
    end
end

function PlayerView:flashReset(mode)
    self.since_flash, self.flash_now = 0, false
    self.engine:waitIdle()
    local x, y, w, h = self:videoRect()
    local wfm = mode.grey and E.W.GC16 or E.W.GCC16
    local m = self.engine:rawSubmit(x, y, w, h, wfm, true, not mode.grey, nil)
    self.engine:waitMarker(m)
end

-- keep the Kobo awake while a video plays; paused or finished, AutoSuspend may have it again
function PlayerView:setAwake(on)
    if on and not self.awake then self.awake = true; K.keepAwake(true, true)
    elseif not on and self.awake then self.awake = false; K.keepAwake(false) end
end

function PlayerView:onStatus(st)
    local prev = self.status or {}
    self.status = st
    if not self.visible or not self.item then return end
    self:setAwake(st.s ~= 2 and st.s ~= 0)
    if st.id and st.id ~= self.item.id then return end -- still the previous video
    if st.title and st.title ~= "" and (self.item.title == "" or not self.item.title) then self.item.title = st.title end
    if st.author and st.author ~= "" and (self.item.channel == "" or not self.item.channel) then self.item.channel = st.author end
    -- Stream recovery. Since late 2026 YouTube stops an embed stream after ~45-90 s with a generic error 5
    -- (or an endless buffering spinner) when its attestation is still pending/failed; the codec is not
    -- the cause. A fresh player at the same position (2nd try: fresh cookies too) gets a new one.
    -- Direct streams recover inside the page (new addresses at the same place); a stall still lands
    -- here and kt.reload fetches new addresses.
    if st.s == 1 and st.t then
        -- 45 s of clean playback since the last recovery: a later break gets the full 3 tries again
        if self.recover_at and st.t - self.recover_at > 45 then self.recover_n, self.recover_at = 0, nil end
        if not self.good_t or st.t > self.good_t then self.good_t = st.t end
        self.stall_t = nil
        local b = self.diag and self.diag.breaks[#self.diag.breaks]
        if b and b.ok == nil and st.t > b.at + 5 then b.ok = true end
    end
    local stalled = false
    if st.s == 3 then
        self.stall_t = self.stall_t or os.time()
        stalled = os.time() - self.stall_t >= 20
    else
        self.stall_t = nil -- only 20 s of *continuous* buffering counts (paused / ended / cued reset it)
    end
    -- YouTube also cuts a stream by reporting "ended" (state 0) long before the end: that is not the
    -- end of the video, it is the same cutoff (seen on the device: "stream ended" at ~90 s)
    local premature = st.s == 0 and st.d and st.d > 15 and (self.good_t or 0) < st.d - 8
    local recoverable = (st.e == 5) or stalled or premature
    if recoverable and (self.recover_n or 0) < 3 and not self.recovering then
        self.recover_n = (self.recover_n or 0) + 1
        self.recovering = true
        self.stall_t = nil
        local at = math.max(0, math.floor((self.good_t or st.t or 0) - 1))
        self.recover_at = at
        if self.diag then
            local br = self.diag.breaks
            if #br < 20 then br[#br + 1] = { at = at, why = st.e == 5 and "error 5" or (stalled and "stalled" or "ended early") } end
        end
        logger.warn("kt_youtube: stream broke (e=" .. tostring(st.e) .. ", stalled=" .. tostring(stalled)
            .. ", premature_end=" .. tostring(premature) .. ") at", at, "of", st.d, "try", self.recover_n)
        K.info("Stream interrupted, reconnecting… (" .. self.recover_n .. "/3)", 2)
        local id, n = self.item.id, self.recover_n
        UIManager:scheduleIn(1, function()
            self.recovering = false
            if not self.visible or not self.item or self.item.id ~= id then return end
            if n >= 3 then -- last resort: a whole new Chromium (new renderer, new everything)
                if not self.item.short then App.store:setResume(id, at, st.d) end
                App.session:stop(function()
                    if not self.visible or not self.item or self.item.id ~= id then return end
                    self:open(self.item, self.list, self.idx)
                    self.recover_n = n -- open() resets it; keep counting so the next failure skips
                end)
            else
                App.session:reload(id, at, n >= 2)
            end
        end)
        return
    end
    if st.e and st.e ~= 0 and self.error_shown ~= st.e and not self.recovering then
        self.error_shown = st.e
        local hint = st.e == 5 and "\n\nReconnecting didn't help (YouTube keeps cutting this stream)." or ""
        K.info((PL.ERRORS[st.e] or ("Player error " .. tostring(st.e))) .. hint .. (self.list[self.idx + 1] and "\n\nSkipping to the next video." or ""), 5)
        if self.list[self.idx + 1] then UIManager:scheduleIn(3, function() if self.visible then self:next(1) end end) end
    end
    if st.s == 0 and prev.s ~= 0 and premature then
        -- out of retries: keep the place (so the video can be resumed later) and say what happened
        if self.diag then self.diag.ended = "cut at " .. A.clock(self.good_t or 0) .. " (gave up)" end
        if not self.item.short and self.good_t then App.store:setResume(self.item.id, math.floor(self.good_t), st.d) end
        -- the person decides: another round of retries (fresh Chromium, from the saved place) or move on
        local id = self.item.id
        local hasNext = self.list[self.idx + 1] ~= nil
        K.confirm("YouTube keeps cutting this video at " .. A.clock(self.good_t or 0) .. ". Your place is saved.\n\n"
            .. "Try again with a fresh connection" .. (hasNext and ", or play the next video?" or "?"),
            function()
                if not self.visible or not self.item or self.item.id ~= id then return end
                K.info("Starting a fresh connection…", 2)
                App.session:stop(function()
                    if not self.visible or not self.item or self.item.id ~= id then return end
                    self:open(self.item, self.list, self.idx) -- resumes at the saved place, retries reset
                end)
            end, "Try again",
            function() if hasNext and self.visible then self:next(1) end end, hasNext and "Next video" or "Close")
        return
    end
    if st.s == 0 and prev.s ~= 0 then
        if self.diag then self.diag.ended = "played to the end" end
        App.store:setResume(self.item.id, nil)
        if App.store:get("autoplay", true) and self.list[self.idx + 1] then self:next(1)
        elseif self.item.short then App.session:cmd("seekto", 0); App.session:cmd("play") end
        return
    end
    -- periodic resume save
    if st.t and (st.t - (self.saved_t or 0) > 15 or st.t < (self.saved_t or 0)) then
        self.saved_t = st.t
        App.store:setResume(self.item.id, st.t, st.d)
    end
    -- progress / info line: refresh at most every 2 s (keeps the panel for video frames)
    local now = os.time()
    if now - (self.info_t or 0) >= 2 or (prev.s ~= st.s) then
        self.info_t = now
        local r = (prev.s ~= st.s and self.ctrl_rect) or self.info_rect
        if r then
            -- playing: drawn with the next video frame (frameTick). Still pending from 2 s ago means no
            -- frame came (a still picture): then it gets its own refresh as before.
            local ride = prev.s == st.s and st.s == 1 and self.frame_bb and self:wantsFast() and not self.info_due
            self.info_due = ride and r or nil
            if ride then
                -- nothing to do now
            elseif prev.s == st.s and self.info_draw and UIManager:getTopmostVisibleWidget() == self then
                -- periodic progress/fps update: draw just that strip straight into the screen buffer and
                -- refresh it (a full repaint of the player every 2 s cost a visible frame on the Kobo)
                local bb = Screen.bb
                K.fill(bb, r.x, r.y, r.w, r.h, WHITE)
                self.info_draw(bb)
                UIManager:setDirty(nil, function() return "fast", r end)
            else
                UIManager:setDirty(self, function() return prev.s ~= st.s and "ui" or "fast", r end)
            end
        end
    end
end

function PlayerView:next(d)
    local ni = self.idx + d
    local it = self.list[ni]
    if not it then
        K.info(d > 0 and "End of the list." or "This is the first one.", 2)
        return
    end
    if self.item and self.status and self.status.t then App.store:setResume(self.item.id, self.status.t, self.status.d) end
    local was_full = self.full
    self.full = was_full and not it.short
    self:open(it, self.list, ni)
end

function PlayerView:addHit(x, y, w, h, fn) self.hits[#self.hits + 1] = { x = x, y = y, w = w, h = h, fn = fn } end

local function stateLabel(st)
    if not st or st.s == nil then return "" end
    return ({ [-1] = "starting…", [0] = "ended", [1] = "", [2] = "paused", [3] = "buffering…", [5] = "ready" })[st.s] or ""
end

function PlayerView:paintTo(bb, x0, y0)
    self.hits = {}
    local W, H, u = self.W, self.H, self.u
    local S = App.session
    K.fill(bb, 0, 0, W, H, WHITE)
    local vx, vy, vw, vh = self:videoRect()
    K.fill(bb, vx, vy, vw, vh, BLACK)
    if self.frame_bb then
        bb:blitFrom(self.frame_bb, self.frame_off[1], self.frame_off[2], 0, 0,
            math.min(self.frame_bb:getWidth(), vw), math.min(self.frame_bb:getHeight(), vh))
    else
        local msg
        if S.fast then msg = S.fast.via == "bridge" and "Loading video from the PC…" or "Loading video…"
        elseif S.state == "ready" then msg = "Loading video…"
        elseif S.state == "missing" and S.fast_why then
            msg = "Couldn't play it from the PC (" .. tostring(S.fast_why) .. ") and the Chromium bundle is not installed.\nCheck cc-bridge.py on the PC, or install kobotools with ./install.sh."
        elseif S.state == "missing" then msg = "The Chromium bundle is not installed.\nInstall kobotools with ./install.sh (it copies .adds/chromium)."
        elseif (S.state == "dead" or S.state == "failed") and self.restarting then msg = S.stage .. "\nRestarting the player…"
        elseif S.state == "dead" or S.state == "failed" then
            msg = S.stage .. "\nTap the video to restart the player."
            if S.stage:find("memory", 1, true) then msg = msg .. "\nTip: Settings → lower quality, or restart the Kobo to free memory." end
        else msg = string.format("Starting the player… %ds\n%s\n(the first start can take a minute)", os.time() - (S.start_t or os.time()), S.stage or "") end
        local lines = {}
        for l in msg:gmatch("[^\n]+") do for _, w in ipairs(wrap(l, math.floor(28 * u), vw - 60, 3)) do lines[#lines + 1] = w end end
        local lh = math.floor(28 * u * 1.35)
        local ty = vy + math.floor((vh - #lines * lh) / 2)
        for i, l in ipairs(lines) do K.drawText(bb, l, math.floor(28 * u), vx, ty + (i - 1) * lh, vw, lh, WHITE, i == 1) end
    end
    self:addHit(vx, vy, vw, vh, function() self:tapVideo() end)
    if self.geo.kind == "normal" then self:paintNormal(bb, vy + vh)
    else self:paintSide(bb) end
end

function PlayerView:progressLine()
    local st = self.status or {}
    local mode = self:mode()
    local q = ({ tiny = "144p", small = "240p", medium = "360p", large = "480p", hd720 = "720p" })[st.q or ""] or (st.q or "")
    local fps = self.engine:fps()
    local parts = {}
    if st.t and st.d and st.d > 0 then parts[#parts + 1] = A.clock(st.t) .. " / " .. A.clock(st.d) end
    local sl = stateLabel(st)
    if sl ~= "" then parts[#parts + 1] = sl end
    parts[#parts + 1] = mode.short
    if fps > 0 and st.s == 1 then
        parts[#parts + 1] = mode.strat == "bands" and string.format("%.1f band upd/s", fps) or string.format("%.1f fps", fps)
    end
    if q ~= "" then parts[#parts + 1] = q end
    local ci = App.session.codec_info
    if ci and ci ~= "" then parts[#parts + 1] = ci:match("^(%w%w%w%w)") end
    return table.concat(parts, " · ")
end

function PlayerView:drawInfoNormal(bb, top)
    local W, u = self.W, self.u
    local st = self.status or {}
    local side = math.floor(22 * u)
    local ph = math.floor(10 * u)
    K.fill(bb, 0, top, W, ph, MID)
    if st.d and st.d > 0 and st.t then K.fill(bb, 0, top, math.floor(W * math.min(1, st.t / st.d)), ph, RED) end
    K.drawTextL(bb, fitText(self:progressLine(), math.floor(24 * u), W - 2 * side), math.floor(24 * u), side, top + ph + math.floor(12 * u), GREY)
end

function PlayerView:paintNormal(bb, top)
    local W, u = self.W, self.u
    local S = App.session
    local st = self.status or {}
    local side = math.floor(22 * u)
    -- progress bar + status line (this rectangle is refreshed every 2 s, on its own: see paintInfo)
    self.info_rect = Geom:new{ x = 0, y = top, w = W, h = math.floor(66 * u) }
    self.info_draw = function(b) self:drawInfoNormal(b, top) end
    self.info_draw(bb)
    self:addHit(0, top - math.floor(10 * u), W, math.floor(40 * u), nil) -- placeholder (seek bar tap handled below)
    self.seek_rect = { y = top - math.floor(14 * u), h = math.floor(44 * u) }
    -- transport row
    local y = top + math.floor(72 * u)
    local bh = math.floor(100 * u)
    local labels = {
        { "✕", function() self:close() end },
        { "« 10", function() S:cmd("seek", -10) end },
        { (st.s == 1 or st.s == 3) and "❚❚" or "▶", function() self:togglePlay() end },
        { "10 »", function() S:cmd("seek", 10) end },
        { "⏭", function() self:next(1) end },
        { "⛶", function() self:toggleFull() end },
    }
    local n = #labels
    local gap = math.floor(12 * u)
    local bw = math.floor((W - 2 * side - (n - 1) * gap) / n)
    for i, b in ipairs(labels) do
        local bx = side + (i - 1) * (bw + gap)
        button(bb, bx, y, bw, bh, b[1], math.floor(36 * u), { bg = (i == 3) and RED or nil, fg = (i == 3) and WHITE or nil, border = (i == 3) and RED or nil })
        self:addHit(bx, y, bw, bh, b[2])
    end
    self.ctrl_rect = Geom:new{ x = 0, y = top, w = W, h = y + bh - top + 4 }
    y = y + bh + math.floor(20 * u)
    -- title / channel
    local it = self.item
    local tpx = math.floor(34 * u)
    y = y + drawLines(bb, wrap(it.title ~= "" and it.title or (st.title or ""), tpx, W - 2 * side, 3, true), tpx, side, y, BLACK, true, 1.2)
    local meta = {}
    if it.channel and it.channel ~= "" then meta[#meta + 1] = it.channel end
    if it.views then meta[#meta + 1] = A.views(it.views) end
    if it.published then meta[#meta + 1] = A.ago(it.published) end
    K.drawTextL(bb, fitText(table.concat(meta, " · "), math.floor(25 * u), W - 2 * side), math.floor(25 * u), side, y + math.floor(6 * u), GREY)
    if it.channel_id then self:addHit(side, y, W - 2 * side, math.floor(44 * u), function() self:close(); App.openChannel(it.channel_id, it.channel) end) end
    y = y + math.floor(54 * u)
    -- actions
    local acts = self:actions()
    local ah = math.floor(84 * u)
    local aw = math.floor((W - 2 * side - (#acts - 1) * gap) / #acts)
    for i, a in ipairs(acts) do
        local ax = side + (i - 1) * (aw + gap)
        K.rrect(bb, ax, y, aw, ah, a.on and BLACK or LIGHT, math.floor(ah / 2))
        K.drawText(bb, fitText(a.text, math.floor(25 * u), aw - 12, true), math.floor(25 * u), ax, y, aw, ah, a.on and WHITE or BLACK, true)
        self:addHit(ax, y, aw, ah, a.fn)
    end
    y = y + ah + math.floor(22 * u)
    -- description (short) and up next
    local remaining = self.H - y
    local nxt = {}
    for i = self.idx + 1, math.min(#self.list, self.idx + 2) do nxt[#nxt + 1] = { it = self.list[i], i = i } end
    local card_h = math.floor(150 * u)
    local desc_h = remaining - (#nxt > 0 and (#nxt * card_h + math.floor(56 * u)) or 0)
    if it.desc and it.desc ~= "" and desc_h > 60 then
        local dpx = math.floor(23 * u)
        local maxl = math.max(1, math.floor((desc_h - 20) / (dpx * 1.3)))
        local d = it.desc:gsub("\n+", " · ")
        drawLines(bb, wrap(d, dpx, W - 2 * side, maxl), dpx, side, y, GREY, false, 1.3)
    end
    if #nxt > 0 then
        local ny = self.H - #nxt * card_h - math.floor(50 * u)
        K.fill(bb, side, ny - 6, W - 2 * side, 1, LIGHT)
        K.drawTextL(bb, "Up next", math.floor(26 * u), side, ny + 6, BLACK, true)
        ny = ny + math.floor(46 * u)
        local tw, th = math.floor(224 * u), math.floor(126 * u)
        for _, e in ipairs(nxt) do
            local t = Thumbs.get(e.it.id, "video", tw, th)
            if t == nil then t = Thumbs.load(e.it, "video", tw, th, true) end -- small, blocking once
            Thumbs.draw(bb, t, side, ny + math.floor((card_h - th) / 2), tw, th)
            local mx = side + tw + math.floor(16 * u)
            drawLines(bb, wrap(e.it.title, math.floor(25 * u), W - mx - side, 2, true), math.floor(25 * u), mx, ny + math.floor(14 * u), BLACK, true, 1.2)
            K.drawTextL(bb, fitText(e.it.channel or "", math.floor(22 * u), W - mx - side), math.floor(22 * u), mx, ny + math.floor(84 * u), GREY)
            local ei = e.i
            self:addHit(0, ny, W, card_h, function() self:next(ei - self.idx) end)
            ny = ny + card_h
        end
    end
end

function PlayerView:actions()
    local it = self.item
    local S = App.session
    local cc = App.store:get("cc", true)
    local acts = {
        { text = (self.liked and "♥ Liked" or "♡ Like"), on = self.liked, fn = function() self:like() end },
        { text = App.store:isSub(it.channel_id or "") and "✓ Subbed" or "＋ Sub", on = App.store:isSub(it.channel_id or ""), fn = function()
            if not it.channel_id then K.info("Unknown channel for this video.", 3) return end
            if App.store:isSub(it.channel_id) then App.store:removeSub(it.channel_id) else App.subscribe(it.channel_id, it.channel) end
            UIManager:setDirty(self, "ui")
        end },
        { text = App.store:isSaved(it.id) and "★ Saved" or "☆ Save", on = App.store:isSaved(it.id), fn = function()
            App.store:toggleSaved(it); UIManager:setDirty(self, "ui") end },
        { text = "CC", on = cc, fn = function()
            App.store:set("cc", not cc); App.store:flush(); S:cmd("cc", not cc); UIManager:setDirty(self, "ui") end },
        { text = self:mode().short, fn = function() self:pickMode() end },
        { text = "Tune", fn = function() App.tune(self) end },
        { text = ({ tiny = "144p", small = "240p", medium = "360p", large = "480p" })[App.store:get("quality", "small")] or "Q", fn = function()
            App.chooseQuality(function(q) S:setQuality(q); UIManager:setDirty(self, "ui") end) end },
    }
    -- volume (only when sound goes to Bluetooth headphones), before Tune
    if App.sound_dev then
        table.insert(acts, #acts - 1, { text = "♪ " .. App.volume() .. "%", fn = function() App.volumeDialog(self) end })
    end
    return acts
end

function PlayerView:pickMode()
    App.chooseMode(function()
        self.geo = self:geometry()
        App.session:applyGeometry(self.geo)
        App.session:startScreencast(self:mode().jpeg, true)
        self.engine:resetStats()
        self.first_frame = true
        UIManager:setDirty(self, "full")
    end)
end

-- Side column (Shorts: right of the 9:16 video; full screen: left of the rotated video)
function PlayerView:paintSide(bb)
    local W, H, u = self.W, self.H, self.u
    local S = App.session
    local st = self.status or {}
    local vx, vy, vw, vh = self:videoRect()
    local cx = (vx > 0) and 0 or (vx + vw)
    local cw = W - vw
    local pad = math.floor(14 * u)
    local short = self.item.short
    local items
    if short then
        items = {
            { "✕", function() self:close() end },
            { "▲", function() self:next(-1) end },
            { "▼", function() self:next(1) end },
            { (st.s == 1 or st.s == 3) and "❚❚" or "▶", function() self:togglePlay() end },
            { self.liked and "♥" or "♡", function() self:like() end },
            { App.store:isSub(self.item.channel_id or "") and "✓" or "＋", function()
                if self.item.channel_id and not App.store:isSub(self.item.channel_id) then App.subscribe(self.item.channel_id, self.item.channel) end
                UIManager:setDirty(self, "ui") end },
            { "CC", function() local cc = not App.store:get("cc", true); App.store:set("cc", cc); App.store:flush(); S:cmd("cc", cc); UIManager:setDirty(self, "ui") end },
            { "◐", function() self:pickMode() end },
        }
        if App.sound_dev then table.insert(items, #items, { "♪", function() App.volumeDialog(self) end }) end
    else
        items = {
            { "✕", function() self:close() end },
            { "⛶", function() self:toggleFull() end },
            { (st.s == 1 or st.s == 3) and "❚❚" or "▶", function() self:togglePlay() end },
            { "«10", function() S:cmd("seek", -10) end },
            { "10»", function() S:cmd("seek", 10) end },
            { "⏭", function() self:next(1) end },
            { "CC", function() local cc = not App.store:get("cc", true); App.store:set("cc", cc); App.store:flush(); S:cmd("cc", cc); UIManager:setDirty(self, "ui") end },
            { "◐", function() self:pickMode() end },
        }
        if App.sound_dev then table.insert(items, #items, { "♪", function() App.volumeDialog(self) end }) end
    end
    local info_h = math.floor(230 * u)
    local bh = math.floor((H - info_h - pad) / #items) - pad
    local bw = cw - 2 * pad
    for i, b in ipairs(items) do
        local by = pad + (i - 1) * (bh + pad)
        button(bb, cx + pad, by, bw, bh, b[1], math.floor(40 * u))
        self:addHit(cx, by, cw, bh + pad, b[2])
    end
    -- info at the bottom of the column
    local iy = H - info_h
    self.info_rect = Geom:new{ x = cx, y = iy, w = cw, h = info_h }
    self.ctrl_rect = Geom:new{ x = cx, y = 0, w = cw, h = H }
    self.info_draw = function(b) self:drawInfoSide(b, cx, iy, bw, pad) end
    self.info_draw(bb)
end

function PlayerView:drawInfoSide(bb, cx, iy, bw, pad)
    local u = self.u
    local st = self.status or {}
    local px = math.floor(20 * u)
    local lines = wrap(self.item.title or "", px, bw, 4, true)
    local used = drawLines(bb, lines, px, cx + pad, iy, BLACK, true, 1.2)
    K.drawTextL(bb, fitText(self.item.channel or "", px, bw), px, cx + pad, iy + used + 4, GREY)
    local pl = {}
    if st.t and st.d and st.d > 0 then pl[#pl + 1] = A.clock(st.t) .. "/" .. A.clock(st.d) end
    local fps = self.engine:fps()
    if fps > 0 and st.s == 1 then pl[#pl + 1] = string.format("%.1f fps", fps) end
    K.drawTextL(bb, fitText(table.concat(pl, " "), px, bw), px, cx + pad, iy + used + math.floor(34 * u), GREY)
    local sl = stateLabel(st)
    if sl ~= "" then K.drawTextL(bb, sl, px, cx + pad, iy + used + math.floor(64 * u), RED, true) end
end

function PlayerView:togglePlay()
    local S = App.session
    if not S.nat and (S.state == "dead" or S.state == "failed" or S.state == "off") then return self:open(self.item, self.list, self.idx) end
    S:cmd("toggle")
    UIManager:scheduleIn(0.6, function() if self.visible then UIManager:setDirty(self, "ui") end end)
end
function PlayerView:tapVideo() self:togglePlay() end

function PlayerView:toggleFull()
    if self.item.short then return end
    self.full = not self.full
    self.geo = self:geometry()
    self:dropFrame()
    App.session:applyGeometry(self.geo)
    App.session:startScreencast(self:mode().jpeg, true)
    self.first_frame = true
    UIManager:setDirty(self, "full")
end

function PlayerView:like()
    local it = self.item
    if not App.store:signedIn() then
        K.info("Likes go to your Google account: sign in first (Library → Google account).\nUse ☆ Save to keep it on this Kobo.", 6)
        return
    end
    local want = self.liked and "none" or "like"
    local ok, err = A.rate(App.store, it.id, want)
    if ok then self.liked = want == "like" else K.info(tostring(err), 5) end
    UIManager:setDirty(self, "ui")
end

function PlayerView:onTap(_, ges)
    local x, y = ges.pos.x, ges.pos.y
    -- seek bar (normal layout): tap position = time
    local st = self.status or {}
    if self.geo.kind == "normal" and self.seek_rect and y >= self.seek_rect.y + math.floor(14 * self.u) and y < self.seek_rect.y + self.seek_rect.h
        and st.d and st.d > 0 then
        App.session:cmd("seekto", math.floor(st.d * x / self.W))
        return true
    end
    for i = #self.hits, 1, -1 do
        local h = self.hits[i]
        if h.fn and inside(h, x, y) then
            local ok, err = pcall(h.fn)
            if not ok then logger.err("kt_youtube player tap:", err); K.info("Error: " .. tostring(err), 5) end
            return true
        end
    end
    return true
end
function PlayerView:onHold() return true end
function PlayerView:onSwipe(_, ges)
    local d = ges.direction
    local S = App.session
    local vx, vy, vw, vh = self:videoRect()
    local onvideo = inside({ x = vx, y = vy, w = vw, h = vh }, ges.pos.x, ges.pos.y)
    if self.item.short then
        if d == "north" then self:next(1) elseif d == "south" then self:next(-1)
        elseif d == "east" then self:close() end
    elseif self.full then
        -- rotated: the video's horizontal axis is the screen's vertical one
        local fwd = (App.store:get("rot", 90) == 90) and "south" or "north"
        if d == fwd then S:cmd("seek", 10) elseif d == "north" or d == "south" then S:cmd("seek", -10) end
    elseif onvideo then
        if d == "west" then S:cmd("seek", 10) elseif d == "east" then S:cmd("seek", -10) end
    elseif d == "east" then self:close()
    end
    return true
end
function PlayerView:onBack() self:close(); return true end

function App.play(it, list, idx)
    if not it or not it.id then return end
    if App.session.state == "missing" then
        -- no Chromium: the Native engine can still play from the PC bridge (PC transcode) or saved addresses
        local ok, why = App.session:canPlayWithoutChromium(it.id)
        if not ok then
            K.info("Can't play: the Chromium bundle (.adds/chromium) is not installed, and the PC can't play it instead ("
                .. tostring(why) .. ").\nInstall kobotools with ./install.sh, or turn on Settings > PC transcode (Native) with tools/cc-bridge.py running on the PC.", 10)
            return
        end
    end
    if not App.player then App.player = PlayerView:new{} end
    local mem = PL.memAvailableMB()
    if mem and mem < 45 and App.session.state ~= "ready" then
        K.info("Very little free memory (" .. mem .. " MB). Close other apps / restart the Kobo if the player fails.", 5)
    end
    App.player:open(it, list, idx)
end

---------------------------------------------------------------------------------------------------
-- App lifecycle
---------------------------------------------------------------------------------------------------
function App.exit()
    if App.closing then return end
    App.closing = true
    if App.player and App.player.visible then pcall(function() App.player:close() end) end
    UIManager:unschedule(App.tick_fn)
    pcall(N.stopAll)
    Thumbs.freeAll()
    App.store:flush()
    local done = false
    local function finish()
        if done then return end
        done = true
        UIManager:close(App.browser)
        if App.on_close then App.on_close() end
    end
    App.session:stop(finish)
    pcall(function() require("ktyt_audio").stop() end)
    UIManager:scheduleIn(3, finish)
end

-- Sound through Bluetooth headphones: decided when the player (Chromium) starts, since Chromium's audio
-- output is fixed at launch. Returns true if sound is on.
function App.setupSound()
    local AU = require("ktyt_audio")
    AU.stop()
    App.sound_dev, App.sound_why = nil, nil
    if App.store:get("sound", "auto") ~= "off" then
        local ok, dev, why = pcall(AU.connectedAudio)
        if ok then App.sound_dev, App.sound_why = dev, why end
    else
        App.sound_why = "turned off in Settings"
    end
    local started = App.sound_dev ~= nil and AU.start()
    if started then AU.setDelay(App.store:get("av_delay_ms", 200) / 1000) end
    if not started then App.sound_dev = nil end
    pcall(function() -- for remote debugging over kt_link
        local f = io.open(K.dataDir("youtube") .. "/sound.txt", "w")
        if f then
            f:write(os.date("%Y-%m-%d %H:%M:%S"), " sound=", tostring(started), " dev=", tostring(App.sound_dev),
                " why=", tostring(App.sound_why), "\ndevices: ", tostring(AU.last_scan), "\n")
            f:close()
        end
    end)
    return started
end

-- re-check headphones and restart the player with/without sound
function App.restartForSound()
    local S = App.session
    local function go()
        S.opts.audio = App.setupSound()
        S:start()
        K.info(S.opts.audio and ("♫ Sound on: " .. App.sound_dev) or ("Sound off: " .. tostring(App.sound_why)), 3)
    end
    if S:isUp() then S:stop(go) else go() end
end

function App.open(on_close)
    K = require("ktkit")
    A = require("ktyt_api")
    E = require("ktyt_eink")
    PL = require("ktyt_player")
    AWB = require("ktyt_awb")
    N = require("ktyt_net")
    WB = require("ktyt_web")
    App.on_close = on_close
    App.closing = false
    App.feed_items, App.feed_loading = nil, false
    App.store = A.Store.open(K.dataDir("youtube"))
    E.dither_algo = App.store:get("dither2", "auto")
    E.wait_complete = App.store:get("wait_panel", true)
    E.configure(function(k, d) return App.store:get(k, d) end)
    local force_mode = os.getenv("KT_YOUTUBE_MODE") -- testing
    if force_mode and E.BY_KEY[force_mode] then App.store:set("mode", force_mode) end
    local audio = App.setupSound()
    App.session = PL.new{ W = Screen:getWidth(), H = Screen:getHeight(), codec = App.store:get("codec", "auto"), audio = audio,
        direct = App.store:get("direct", true), native = App.engine() == "native", store = App.store,
        crash_log = K.dataDir("youtube") .. "/crash-log.txt", addr_cache = K.dataDir("youtube") .. "/addr-cache.json" }
    App.restarts = {}
    App.session:on("tick", function(st) if App.player and App.player.visible then App.player:onStatus(st) end end)
    App.session:on("status", function()
        if App.player and App.player.visible and not App.player.frame_bb then UIManager:setDirty(App.player, "ui")
        elseif App.browser and not (App.player and App.player.visible) then
            local L = App.browser.L
            App.browser:refreshRect(0, App.browser.H - L.footer, App.browser.W, L.footer)
        end
    end)
    App.session:on("died", function(why)
        local P = App.player
        if not (P and P.visible) or App.closing then return end
        -- drop the frozen last frame so the reason / "restarting" message shows
        P:dropFrame()
        if P.item and P.status and P.status.t and not P.item.short then
            App.store:setResume(P.item.id, P.status.t, P.status.d)
        end
        -- restart by itself (resuming where it stopped), at most 3 times in 3 minutes
        local now, recent = os.time(), {}
        for _, t in ipairs(App.restarts) do if now - t < 180 then recent[#recent + 1] = t end end
        App.restarts = recent
        if #recent < 3 then
            recent[#recent + 1] = now
            P.restarting = true
            pcall(N.stopDownloads) -- free memory first
            UIManager:scheduleIn(1.5, function()
                P.restarting = false
                if App.closing or not P.visible or App.session.state ~= "dead" then return end
                P:open(P.item, P.list, P.idx)
            end)
        else
            P.restarting = false
        end
        UIManager:setDirty(P, "ui")
    end)
    App.tick_fn = function() App.tick() end
    Thumbs.on_flush = function(x, y, w, h, owner)
        local br = App.browser
        if not br or App.closing or (App.player and App.player.visible) then return end
        if owner and (br:view() ~= owner.v or owner.v.page ~= owner.page) then return end
        br:refreshRect(x, y, w, h)
    end
    -- failed thumbnail downloads from an earlier session (e.g. offline) are retried
    pcall(function()
        local lfs = require("libs/libkoreader-lfs")
        if lfs.attributes(A.THUMB_DIR, "mode") ~= "directory" then lfs.mkdir(A.THUMB_DIR) end
        for f in lfs.dir(A.THUMB_DIR) do
            if f:find("%.fail$") or f:find("%.part$") then os.remove(A.THUMB_DIR .. "/" .. f) end
        end
    end)
    App.player = nil
    App.browser = Browser:new{}
    UIManager:show(App.browser)
    App.browser:setTab(1)
    UIManager:setDirty(App.browser, "full")
    if App.store:get("prewarm", true) then App.session:start() end
    App.schedule(0.3)
    -- keep the "warming up" counter alive while Chromium starts
    local function warm()
        if App.closing then return end
        local st = App.session.state
        if st == "starting" or st == "loading" then
            App.session:emit("status")
            UIManager:scheduleIn(2, warm)
        end
    end
    UIManager:scheduleIn(2, warm)
end

-- scripted UI tests under ktmock (KT_MOCK_SCRIPT, see uitest.lua) reach the app's tables
if os.getenv("KT_MOCK_SCRIPT") then rawset(_G, "KT_YOUTUBE_APP", App) end
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.youtube = function(on_close) App.open(on_close) end

return WidgetContainer:extend{ name = "kt_youtube", is_doc_only = false }
