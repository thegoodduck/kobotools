-- kt_youtube scripted UI test (ktmock, KT_MOCK_SCRIPT): the Native engine's frame path in the real
-- main.lua, with a stand-in ktvdec (no process) and the PC bridge answered here:
--  * no Chromium bundle + PC transcode on: App.play plays from the PC (and says why when it can't);
--  * Settings > "Dither on the Kobo's CPU (Native, B&W modes)": off by default; on, in Black & white the
--    player asks ktvdec for y8d at the video rectangle's size with the mode's curve, and every panel update
--    of the video goes out with the panel's dither off; off again, y8 at the capture size and the panel's
--    ordered dither, as before.
-- Run: d=$(mktemp -d); HOME=$d KT_MOCK_DATA=$d KT_MOCK_SCRIPT=apps/kt_youtube.koplugin/uitest.lua \
--      luajit tools/ktmock/ktmock.lua youtube
local ui = ...
local App = rawget(_G, "KT_YOUTUBE_APP")
ui.check(App ~= nil, "the app's table is reachable under ktmock")
if not App then return end

-- (ktmock's ffi/util has no getTimestamp; KOReader's has. The player's clock needs it.)
local fu = require("ffi/util")
if rawget(fu, "getTimestamp") == nil then
    local ffi = require("ffi")
    pcall(ffi.cdef, "typedef struct { long tv_sec; long tv_usec; } kt_ui_tv; int gettimeofday(kt_ui_tv *, void *);")
    local tv = ffi.new("kt_ui_tv")
    rawset(fu, "getTimestamp", function() ffi.C.gettimeofday(tv, nil); return tonumber(tv.tv_sec) + tonumber(tv.tv_usec) / 1e6 end)
end
local function sleep(s) local t = fu.getTimestamp() + s; while fu.getTimestamp() < t do end end

-- stand-in ktvdec: records each start; a new picture at every look
local starts, handles = {}, {}
local function handle(o)
    local bpp = (o.fmt == "bgrx" or o.fmt == "rgbx") and 4 or 1
    local h = { o = o, w = o.w, h = o.h, bpp = bpp, n = 0, stopped = false }
    function h:fresh() return not self.stopped end
    function h:take(buf) -- (ktmock's buffers hold no pixels: only the picture count changes)
        self.n = self.n + 1
        self.got = buf
        return self.n / 10
    end
    function h:waitDelay() return 0.01 end
    function h:status() return { state = "playing", pos = self.n / 10, dur = 60, shown = self.n } end
    function h:stop() self.stopped = true end
    function h:seek() end
    function h:pause() end
    function h:resume() end
    function h:volume() end
    function h:cmd() return true end
    handles[#handles + 1] = h
    return h
end
package.loaded["ktvideo"] = { available = function() return true end, caFile = function() return nil end,
    start = function(o) starts[#starts + 1] = o; return handle(o) end }
package.loaded["ktyt_cache"] = { forNative = function() return nil end, bridge_down_until = 0, bridgeConfig = function() return nil end }

local S = App.session
-- no Chromium bundle (whatever the PC has): what the Kobo is without .adds/chromium
pcall(function() S:stop() end)
S.state = "missing"
S.start = function(self) self.state = "missing"; return false, "missing" end
S.opts.native = false -- Engine: Chromium (the default)
local bridge_calls = 0
S.opts.bridge = { host = "192.168.1.5", port = 8765, token = "tok" }
S.opts.http = function(url)
    bridge_calls = bridge_calls + 1
    if url:find("/api/yt/status", 1, true) then return 200, '{"state":"transcoding","duration":60}' end
    return 200, '{"sid":"AbCdEfGhIjKlMnOpQrSt","video":"/api/yt/s/AbCdEfGhIjKlMnOpQrSt/v.mp4","audio":null,"state":"transcoding","start":0}'
end
local VID = { id = "dQw4w9WgXcQ", title = "Test video", duration = 60 }

-- 1. PC transcode off: refused with the reason, nothing started
local infos = {}
local K = require("ktkit")
local info0 = K.info
K.info = function(t, ...) infos[#infos + 1] = tostring(t); return info0(t, ...) end
App.store:set("yt_pc_transcode", false)
App.play(VID, { VID }, 1)
ui.check(#starts == 0 and infos[#infos] and infos[#infos]:find("PC transcode (Native) is off", 1, true),
    "no Chromium, PC transcode off: not played, says why (" .. tostring(infos[#infos]) .. ")")
ui.press("infomessage")
ui.settle(5)

-- 2. PC transcode on: plays from the PC
App.store:set("yt_pc_transcode", true)
App.store:set("mode", "bw")
ui.check(App.store:get("nat_cpu_dither", false) == false, "CPU dither is off by default")
App.play(VID, { VID }, 1)
ui.check(#starts == 1 and S.fast and S.fast.via == "bridge" and bridge_calls >= 1, "no Chromium, PC transcode on: plays from the PC")
local P = App.player
ui.check(P and P.visible, "the player is open")
local o = starts[1] or {}
local g = P and P.geo or {}
ui.check(o.fmt == "y8" and o.curve == nil and o.w < g.vw, string.format("default: y8 at the capture size (%s %sx%s, rect %sx%s)", tostring(o.fmt), tostring(o.w), tostring(o.h), tostring(g.vw), tostring(g.vh)))

-- record the panel updates the player sends
local subs = {}
local function hook()
    local eng = P.engine
    local raw = eng.rawSubmit
    eng.rawSubmit = function(self, x, y, w, h, wfm, full, cfa, dmode)
        subs[#subs + 1] = { x = x, y = y, w = w, h = h, wfm = wfm, dmode = dmode }
        return raw(self, x, y, w, h, wfm, full, cfa, dmode)
    end
end
hook()
-- (ktmock has no JPEG library, so E.upscale can't run here: the default path is watched at full capture
-- size, where nothing needs upscaling)
App.store:set("capture", "full")
P:applyCapture()
ui.check(#starts == 2 and starts[2].fmt == "y8" and starts[2].w == g.vw, "default, full capture: y8 at the rectangle")
local function play(n)
    for _ = 1, n do sleep(0.13); App.tick() end
end
local function videoSubs()
    local out = {}
    local vx, vy, vw, vh = P:videoRect()
    for _, s in ipairs(subs) do if s.x == vx and s.y == vy and s.w == vw and s.h == vh then out[#out + 1] = s end end
    return out
end
play(8)
local v = videoSubs()
local dok = #v >= 3
for i = 2, #v do if v[i].dmode ~= 0x302 then dok = false end end
ui.check(dok, "default: B&W frames sent with the panel's dither (" .. #v .. " updates)")
App.store:set("capture", "auto")
P:applyCapture()
ui.check(#starts == 3 and starts[3].w == o.w, "default, automatic capture again: capture size")

-- 3. the setting on (from Settings while the player is open): ktvdec restarts with y8d, full size, curve
App.store:set("nat_cpu_dither", true)
P:natLook()
local o2 = starts[#starts]
ui.check(#starts == 4 and o2.fmt == "y8d" and o2.w == g.vw and o2.h == g.vh, string.format("on: y8d at the rectangle (%s %sx%s)", tostring(o2.fmt), tostring(o2.w), tostring(o2.h)))
ui.check(o2.curve and math.abs(o2.curve[1] - 1.4175) < 1e-6 and math.abs(o2.curve[2] + 0.18375) < 1e-6,
    "on: Black & white's curve A 1.4175, D -0.18375 (got " .. tostring(o2.curve and o2.curve[1]) .. ", " .. tostring(o2.curve and o2.curve[2]) .. ")")
subs = {}
-- sharpening would break ktvdec's pattern: it must not run on these frames
local E = package.loaded["ktyt_eink"]
local sharp0, sharp_n = E.sharpen, 0
App.sharp_off = nil -- (it may have switched itself off on ktmock's pixel-less buffers)
E.sharpen = function(...) sharp_n = sharp_n + 1; return sharp0(...) end
play(8)
E.sharpen = sharp0
v = videoSubs()
local pok = #v >= 3
for _, s in ipairs(v) do if s.dmode ~= nil then pok = false end end
ui.check(pok, "on: every update of the video goes out with the panel's dither off (" .. #v .. " updates)")
ui.check(sharp_n == 0, "on: no sharpening of pre-dithered frames")
ui.check(P.frame_bb and P.frame_bb:getWidth() == g.vw and P.frame_bb:getHeight() == g.vh, "on: ktvdec's picture shown as it is, no upscale")

-- 4. a colour mode with the setting on: unchanged (bgrx at the capture size)
App.store:set("mode", "hybrid")
P:natLook()
local o3 = starts[#starts]
ui.check(o3.fmt == "bgrx" and o3.curve == nil and o3.w < g.vw, "colour mode: bgrx at the capture size, setting not used")

-- 5. off again: back to y8, capture size, the panel's dither
App.store:set("mode", "bw")
App.store:set("nat_cpu_dither", false)
P:natLook()
local o4 = starts[#starts]
ui.check(o4.fmt == "y8" and o4.w == o.w and o4.curve == nil, "off again: y8 at the capture size")
App.store:set("capture", "full")
P:applyCapture()
subs = {}
play(6)
v = videoSubs()
dok = #v >= 2
for _, s in ipairs(v) do if s.dmode ~= 0x302 then dok = false end end
ui.check(dok, "off again: the panel's dither as before")

-- the Settings row is there and toggles the key
P:close()
ui.settle(5)
App.openSettings()
local function row(pat)
    local view = App.browser:view()
    if view and view.onShow then view.onShow(view) end
    for _, r in ipairs(view and view.rows or {}) do if tostring(r.text):find(pat) then return r end end
    return nil
end
local r = row("^Dither on the Kobo's CPU %(Native, B&W modes%): off$")
ui.check(r ~= nil, "Settings row shows the setting off")
if r then r.fn() end
ui.check(App.store:get("nat_cpu_dither", false) == true, "Settings row turns it on")
r = row("^Dither on the Kobo's CPU %(Native, B&W modes%): on$")
ui.check(r ~= nil, "and then reads on")
if r then r.fn() end
ui.check(App.store:get("nat_cpu_dither", false) == false, "and off again")
-- Flow rectangles: cost model (default) / legacy, applied to the engine at once
local EI = require("ktyt_eink")
r = row("^Flow rectangles: cost model$")
ui.check(r ~= nil and EI.flow_merge == "cost", "Flow rectangles row: cost model by default")
if r then r.fn() end
ui.check(App.store:get("flow_merge", "cost") == "legacy" and EI.flow_merge == "legacy", "Flow rectangles row: legacy, engine configured")
r = row("^Flow rectangles: legacy$")
if r then r.fn() end
ui.check(r ~= nil and App.store:get("flow_merge") == "cost" and EI.flow_merge == "cost", "and back to the cost model")
App.store:set("yt_pc_transcode", false)
App.store:set("mode", "hybrid")
App.store:set("capture", "auto")
K.info = info0
