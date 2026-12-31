-- Settings > "Dither on the Kobo's CPU (Native, B&W modes)" (nat_cpu_dither) and playing without the
-- Chromium bundle. Checks, with stand-ins for KOReader, ktvdec, the PC bridge and the Kobo's MTK hwtcon
-- driver (no process is started):
--  * the mode -> ktvdec format choice (y8d for A2/DU black & white, y8d16 for GLR16 grey, none otherwise)
--    and the grey curve folded from the mode's CSS (GREY_CSS -> A 1.4175, D -0.18375);
--  * S:natStart asks ktvdec for that format, the curve and the full video rectangle (no upscale), while the
--    PC still transcodes at the capture size; with the setting off nothing changes (y8 / bgrx, capture size);
--  * restarts: curve or format change restarts ktvdec, a capture-size change doesn't (pre-dithered);
--  * the panel: pre-dithered frames go out with the panel's dither off (flags 0, dither_mode 0) and the
--    framebuffer holds exactly ktvdec's levels; the default modes still send 0x301 / 0x101 + F_DITHER;
--  * without Chromium (state "missing"): S:canPlayWithoutChromium and a bridge start with the Chromium
--    engine selected, and the reasons when neither works.
-- Run from the repo root: luajit apps/kt_youtube.koplugin/sctest/predither_test.lua
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
local plugin = here .. "/.."
package.path = plugin .. "/?.lua;" .. here .. "/?.lua;" .. package.path
local K = dofile(here .. "/kostubs.lua")
local json = K.json
local ffi = require("ffi")
local bit = require("bit")

local checks, failed = 0, 0
local function check(ok, what)
    checks = checks + 1
    if not ok then failed = failed + 1; print("FAIL: " .. tostring(what)) end
    return ok
end
local function near(a, b) return type(a) == "number" and math.abs(a - b) < 1e-6 end

---------------------------------------------------------------------------------------------------
-- stand-ins: blitbuffer, an MTK Kobo (hwtcon SEND_UPDATE recorded), ktvdec
---------------------------------------------------------------------------------------------------
local BB = { TYPE_BB8 = 1, TYPE_BBRGB24 = 4, TYPE_BBRGB32 = 5 }
local BM = {}
BM.__index = BM
function BB.new(w, h, t)
    t = t or BB.TYPE_BB8
    local bpp = t == BB.TYPE_BBRGB32 and 4 or 1
    return setmetatable({ w = w, h = h, t = t, bpp = bpp, stride = w * bpp, data = ffi.new("uint8_t[?]", w * bpp * h) }, BM)
end
function BM:getWidth() return self.w end
function BM:getHeight() return self.h end
function BM:getType() return self.t end
function BM:free() end
function BM:blitFrom(src, dx, dy, sx, sy, w, h)
    w, h = math.min(w, src.w - sx, self.w - dx), math.min(h, src.h - sy, self.h - dy)
    if w <= 0 or h <= 0 then return end
    for j = 0, h - 1 do
        local d, s = self.data + (dy + j) * self.stride + dx * self.bpp, src.data + (sy + j) * src.stride + sx * src.bpp
        if src.bpp == self.bpp then ffi.copy(d, s, w * self.bpp)
        else for i = 0, w - 1 do for k = 0, self.bpp - 1 do d[i * self.bpp + k] = s[i * src.bpp] end end end
    end
end
function BM:getBoundedRect(x, y, w, h, a)
    local x1, y1 = math.min(self.w, x + w), math.min(self.h, y + h)
    x, y = math.max(0, x), math.max(0, y)
    if a then
        x, y = x - x % a, y - y % a
        x1, y1 = math.min(self.w, x1 + (a - x1 % a) % a), math.min(self.h, y1 + (a - y1 % a) % a)
    end
    return x, y, x1 - x, y1 - y
end
function BM:getPhysicalRect(x, y, w, h) return x, y, w, h end
pcall(ffi.cdef, [[
struct hwtcon_rect { uint32_t top; uint32_t left; uint32_t width; uint32_t height; };
struct hwtcon_update_data { struct hwtcon_rect update_region; uint32_t waveform_mode; uint32_t update_mode;
  uint32_t update_marker; unsigned flags; int dither_mode; };
]])
local clock = 100
K.clock = function() return clock end
local sends = {}
local Screen = { bb = BB.new(320, 240, BB.TYPE_BBRGB32), fd = 3 }
function Screen:isBGRFrameBuffer() return true end
function Screen:isColorEnabled() return true end
local marker_n = 0
function Screen:_get_next_marker() marker_n = marker_n + 1; return marker_n end
Screen.mech_wait_update_submission = function() end
Screen.mech_wait_update_complete = function() end
for _, k in ipairs({ "refreshA2", "refreshFast", "refreshFull", "refreshPartial" }) do Screen[k] = function() end end
-- what the driver gets: the update's fields and the levels found in its region of the framebuffer
_G.KT_SEND = function(_, d)
    local r = d.update_region
    local lv, n = {}, 0
    for j = 0, r.height - 1 do
        local row = Screen.bb.data + (r.top + j) * Screen.bb.stride + r.left * 4
        for i = 0, r.width - 1 do local v = row[i * 4]; if not lv[v] then lv[v] = true; n = n + 1 end end
    end
    sends[#sends + 1] = { x = r.left, y = r.top, w = r.width, h = r.height, wfm = d.waveform_mode, full = d.update_mode,
        flags = d.flags, dmode = d.dither_mode, levels = lv, nlevels = n }
    return 0
end
local Device = { screen = Screen, mtk = true }
function Device:isMTK() return self.mtk end
package.loaded["ffi/blitbuffer"] = BB
package.loaded["device"] = Device

-- ktvdec stand-in: every start is recorded
local V = { starts = {}, state = "playing", pos = 0, avail = true }
local function handle(o)
    local h = { o = o, stopped = false }
    function h:status() return { state = V.state, pos = V.pos, dur = 60 } end
    function h:stop() self.stopped = true end
    function h:seek() end
    function h:pause() end
    function h:resume() end
    function h:volume() end
    return h
end
package.loaded["ktvideo"] = { available = function() return V.avail end, caFile = function() return nil end,
    start = function(o) V.starts[#V.starts + 1] = o; return handle(o) end }
package.loaded["ktyt_cache"] = { forNative = function() return nil end, bridge_down_until = 0 }

local P = dofile(plugin .. "/ktyt_player.lua")
local function readFile(p) local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return s end
local esrc, nsub = readFile(plugin .. "/ktyt_eink.lua"):gsub("C%.ioctl%(fb%.fd, C%.HWTCON_SEND_UPDATE, d%)", "KT_SEND(fb.fd, d)")
assert(nsub == 1, "ktyt_eink: SEND_UPDATE call not found")
local E = assert(loadstring(esrc, "=ktyt_eink"))()

---------------------------------------------------------------------------------------------------
-- 1. which modes, which format, which curve
---------------------------------------------------------------------------------------------------
local want = { bw = "y8d", bwstream = "y8d", grey = "y8d16", greystream = "y8d16" }
for _, m in ipairs(E.MODES) do
    check(E.preDitherFmt(m) == want[m.key], "format for mode " .. m.key .. ": " .. tostring(E.preDitherFmt(m)) .. ", want " .. tostring(want[m.key]))
end
check(E.preDitherFmt(nil) == nil and E.preDitherFmt({ grey = true, wfm = E.W.GC16 }) == nil, "no format for odd input")
do
    local _, A, D = E.parseCSS(E.BY_KEY.bw.css)
    check(near(A, 1.4175) and near(D, -0.18375), string.format("GREY_CSS folds to A 1.4175, D -0.18375 (got %.5f, %.5f)", A, D))
    local _, A2, D2 = E.parseCSS(E.BY_KEY.grey.css)
    check(near(A2, 1.1) and near(D2, -0.05), "grey mode's CSS folds to A 1.1, D -0.05")
    -- ktvdec's --curve: v' = A v + D on 0..1, as Chromium's CSS would do it: mid grey 0.5 -> 0.52
    check(near(A * 0.5 + D, 0.525), "the curve keeps CSS's meaning (0.5 -> 0.525)")
end
do
    local m = E.BY_KEY.bw
    local pm = E.preDithered(m)
    check(pm ~= m and pm.dither == nil and pm.predithered and pm.key == m.key and pm.wfm == m.wfm and pm.interval == m.interval
        and pm.strat == m.strat and pm.full == m.full, "preDithered: same mode, panel dither off")
    check(E.preDithered(m) == pm, "preDithered: one table per mode")
    check(m.dither == 0x302 and not m.predithered, "the mode itself is unchanged")
end

---------------------------------------------------------------------------------------------------
-- 2. S:natStart's request to ktvdec
---------------------------------------------------------------------------------------------------
local function store(t)
    t = t or {}
    return { get = function(_, k, d) local v = t[k]; if v == nil then return d end return v end, t = t }
end
local function session(o)
    o = o or {}
    local s = P.new({ native = o.native ~= false, direct = true, codec = "auto", audio = false, store = store(o.settings),
        bridge = o.bridge or false, http = o.http })
    s.geo = { vw = 1072, vh = 604, rot = o.rot or 0, cap = o.cap or 0.5 }
    s.quality = "small"
    s.starts_n, s.evals = 0, {}
    s.start = function(self) self.starts_n = self.starts_n + 1; self.state = "starting"; return true end
    s.eval = function(self, e, cb) self.evals[#self.evals + 1] = e; if cb then cb(nil) end end
    s:on("tick", function() end)
    if o.state then s.state = o.state end
    return s
end
local NN = { id = "dQw4w9WgXcQ", u = "https://rr1---sn-x.googlevideo.com/videoplayback?expire=9999999999&itag=18&id=x", a = "", itag = 18 }
local BWPRE = { fmt = "y8d", curve = { 1.4175, -0.18375 } }
do
    -- default (setting off): unchanged
    V.starts = {}
    local s = session()
    s:setNativeLook(true, nil)
    check(s.nat_fmt == "y8" and not s:natPredithered(), "off: grey modes still get y8")
    s:natStart(NN, 5)
    local o = V.starts[1]
    check(o and o.fmt == "y8" and o.w == 536 and o.h == 302 and o.curve == nil, "off: y8 at the capture size (536x302), no curve")
    s:setNativeLook(false, nil)
    check(s.nat_fmt == "bgrx" and #V.starts == 2 and V.starts[2].fmt == "bgrx" and V.starts[2].curve == nil, "off: colour -> bgrx (restarted)")
    -- a pre table for a colour mode can't happen (App.natPre gives nil), but a bad one is ignored
    s:setNativeLook(false, { fmt = "rgb565" })
    check(s.nat_fmt == "bgrx" and #V.starts == 2, "unknown pre format ignored, no restart")
end
do
    V.starts = {}
    local s = session()
    s:setNativeLook(true, BWPRE)
    check(s.nat_fmt == "y8d" and s:natPredithered(), "on: y8d chosen")
    s:natStart(NN, 5)
    local o = V.starts[1]
    check(o and o.fmt == "y8d" and o.w == 1072 and o.h == 604, "on: y8d at the full video rectangle (1072x604)")
    check(o and o.curve and near(o.curve[1], 1.4175) and near(o.curve[2], -0.18375), "on: the mode's curve reaches ktvdec")
    check(s.nat_size == "1072x604:0", "on: size key " .. tostring(s.nat_size))
    -- same look again: no restart; new curve (Tune) or format: restart
    s:setNativeLook(true, { fmt = "y8d", curve = { 1.4175, -0.18375 } })
    check(#V.starts == 1, "same format + curve: no restart")
    s:setNativeLook(true, { fmt = "y8d", curve = { 1.5, -0.2 } })
    check(#V.starts == 2 and near(V.starts[2].curve[1], 1.5) and V.starts[2].start == 5, "new curve: ktvdec restarted where it was")
    s:setNativeLook(true, { fmt = "y8d16", curve = { 1.1, -0.05 } })
    check(#V.starts == 3 and V.starts[3].fmt == "y8d16" and V.starts[3].w == 1072, "grey mode: y8d16 at full size")
    -- a capture size change doesn't touch the pre-dithered size
    s.session = {}
    s.cdp = { send = function() end }
    s:applyGeometry({ vw = 1072, vh = 604, rot = 0, cap = 1 / 3, cw = 1072, ch = 604 })
    check(#V.starts == 3, "capture size change: no restart for pre-dithered frames")
    s:applyGeometry({ vw = 1448, vh = 816, rot = 90, cap = 1 / 3, cw = 816, ch = 1448 })
    check(#V.starts == 4 and V.starts[4].w == 1448 and V.starts[4].h == 816 and V.starts[4].rot == 90, "full screen: restarted at the new rectangle, rotated")
    -- back to the default: y8, capture size again
    s:setNativeLook(true, nil)
    check(#V.starts == 5 and V.starts[5].fmt == "y8" and V.starts[5].w == 483 and V.starts[5].curve == nil, "setting off again: y8 at the capture size")
    s:applyGeometry({ vw = 1448, vh = 816, rot = 90, cap = 0.5, cw = 816, ch = 1448 })
    check(#V.starts == 6 and V.starts[6].w == 724, "default: a capture size change restarts as before")
end
-- the PC bridge transcodes at the capture size, ktvdec scales it to full size before dithering
local calls = {}
local function http(url, method, headers, body)
    calls[#calls + 1] = { url = url, body = body }
    if url:find("/api/yt/status", 1, true) then return 200, '{"state":"transcoding","duration":60}' end
    return 200, '{"sid":"AbCdEfGhIjKlMnOpQrSt","video":"/api/yt/s/AbCdEfGhIjKlMnOpQrSt/v.mp4","audio":null,"state":"transcoding","start":0}'
end
local BR = { host = "192.168.1.5", port = 8765, token = "tok" }
do
    V.starts, calls = {}, {}
    local s = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http })
    s:setNativeLook(true, BWPRE)
    s:load(NN.id, 0)
    local b = calls[1] and json.decode(calls[1].body) or {}
    check(b.w == 536 and b.h == 302, "bridge: PC transcodes at the capture size (" .. tostring(b.w) .. "x" .. tostring(b.h) .. ")")
    check(V.starts[1] and V.starts[1].fmt == "y8d" and V.starts[1].w == 1072 and V.starts[1].url:find("192.168.1.5", 1, true), "bridge: ktvdec makes y8d at full size")
end

do
    -- no Chromium page at all (a fast start from the PC): a new size still restarts ktvdec (it was ignored)
    V.starts, calls = {}, {}
    local s = session({ settings = { yt_pc_transcode = true }, bridge = BR, http = http })
    s:setNativeLook(true, nil)
    s:load(NN.id, 0)
    check(#V.starts == 1 and s.session == nil and V.starts[1].w == 536, "fast start without a Chromium page")
    s:applyGeometry({ vw = 1448, vh = 816, rot = 90, cap = 0.5, cw = 816, ch = 1448 })
    check(#V.starts == 2 and V.starts[2].w == 724 and V.starts[2].h == 408 and V.starts[2].rot == 90, "no page: full screen restarts ktvdec at the new size")
    s:applyGeometry({ vw = 1448, vh = 816, rot = 90, cap = 0.5, cw = 816, ch = 1448 })
    check(#V.starts == 2, "no page: same size, no restart")
end

---------------------------------------------------------------------------------------------------
-- 3. the panel: what main.lua's frameTick sends (engine:present with the mode, or E.preDithered(mode))
---------------------------------------------------------------------------------------------------
local VX, VY, VW, VH = 16, 32, 288, 160
-- a ktvdec-like y8d frame: ordered 2-level pattern of a moving gradient
local function y8dFrame(i, levels)
    local b = BB.new(VW, VH, BB.TYPE_BB8)
    local bayer = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 }
    for y = 0, VH - 1 do
        for x = 0, VW - 1 do
            local g = ((x + i * 7) % VW) / VW * 255
            local t = (bayer[(y % 4) * 4 + (x % 4) + 1] + 0.5) / 16
            local v
            if levels == 2 then v = g / 255 > t and 255 or 0
            else local q = g / 17; v = math.min(15, math.floor(q) + ((q - math.floor(q)) > t and 1 or 0)) * 17 end
            b.data[y * b.stride + x] = v
        end
    end
    return b
end
local function run(mode, pre, levels, steps)
    Device.mtk = true
    Screen.bb = BB.new(320, 240, BB.TYPE_BBRGB32)
    sends, marker_n, clock = {}, 0, 100
    local eng = E.new()
    local prev
    for i = 1, steps or 6 do
        clock = clock + 0.5
        local img = y8dFrame(i, levels)
        eng:present(img, prev, VX, VY, VX, VY, VW, VH, pre and E.preDithered(mode) or mode, { hq = i == 1 })
        prev = img
    end
    eng:waitIdle()
    return sends
end
E.dither_algo = "auto"
for _, key in ipairs({ "bw", "bwstream", "grey", "greystream" }) do
    local mode = E.BY_KEY[key]
    local lv = E.preDitherFmt(mode) == "y8d" and 2 or 16
    local s = run(mode, true, lv)
    local fast, ok, lvok = 0, true, true
    for i, u in ipairs(s) do
        if i > 1 then -- (the first frame is the full-quality GLR16 one, never dithered by the panel)
            fast = fast + 1
            if u.flags ~= 0 or u.dmode ~= 0 or u.wfm ~= mode.wfm then ok = false end
        elseif u.dmode ~= 0 or u.flags ~= 0 then ok = false end
        for v in pairs(u.levels) do if v ~= 0 and v ~= 255 and (lv == 2 or v % 17 ~= 0) then lvok = false end end
    end
    check(#s >= 4 and fast >= 3 and ok, key .. " pre-dithered: every update has the panel's dither off (flags 0, dither_mode 0), waveform kept")
    check(lvok, key .. " pre-dithered: the panel gets ktvdec's " .. lv .. " levels unchanged")
    -- default path unchanged: the panel dithers (ordered for B&W) with F_DITHER
    local d = run(mode, false, lv)
    local dok = true
    for i, u in ipairs(d) do
        if i > 1 and (u.flags ~= 1 or u.dmode ~= bit.bor(bit.band(mode.dither, 0xFF00), 1)) then dok = false end
    end
    check(#d == #s and dok, key .. " default: the panel's ordered dither as before (0x" .. string.format("%x", bit.bor(bit.band(mode.dither, 0xFF00), 1)) .. ", flags 1)")
end
do
    -- software dither experiment on "all" modes must not re-dither pre-dithered frames either
    E.sw_dither, E.sw_dither_scope = "bayer", "all"
    local s = run(E.BY_KEY.bw, true, 2, 4)
    local ok = true
    for _, u in ipairs(s) do if u.dmode ~= 0 or u.flags ~= 0 then ok = false end end
    check(ok, "pre-dithered + software dither experiment: still no panel or software dither")
    E.sw_dither, E.sw_dither_scope = "off", "color"
end

---------------------------------------------------------------------------------------------------
-- 4. without the Chromium bundle
---------------------------------------------------------------------------------------------------
do
    V.starts, calls = {}, {}
    P.bridge_down_until = 0
    -- Chromium engine selected, bundle missing, PC transcode on: the bridge plays it
    local s = session({ native = false, state = "missing", settings = { yt_pc_transcode = true }, bridge = BR, http = http })
    s.nat_fmt = "bgrx"
    local ok, how = s:canPlayWithoutChromium(NN.id)
    check(ok and how == "bridge", "missing + PC transcode: can play via the bridge")
    s:load(NN.id, 0)
    check(#V.starts == 1 and s.fast and s.fast.via == "bridge" and s.starts_n == 0, "missing: the bridge plays even with the Chromium engine selected")
    -- PC transcode off: a clear reason
    local s2 = session({ native = false, state = "missing", settings = {}, bridge = BR, http = http })
    local ok2, why2 = s2:canPlayWithoutChromium(NN.id)
    check(not ok2 and tostring(why2):find("PC transcode", 1, true), "missing, PC transcode off: reason " .. tostring(why2))
    local s3 = session({ state = "missing", settings = { yt_pc_transcode = true }, bridge = false, http = http })
    local ok3, why3 = s3:canPlayWithoutChromium(NN.id)
    check(not ok3 and tostring(why3):find("not set up", 1, true), "missing, no bridge config: reason " .. tostring(why3))
    V.avail = false
    local ok4, why4 = s:canPlayWithoutChromium(NN.id)
    check(not ok4 and tostring(why4):find("kt_video", 1, true), "no Native engine: reason " .. tostring(why4))
    V.avail = true
    P.bridge_down_until = os.time() + 60
    local ok5, why5 = s:canPlayWithoutChromium(NN.id)
    check(not ok5 and tostring(why5):find("did not answer", 1, true), "PC down a moment ago: reason " .. tostring(why5))
    P.bridge_down_until = 0
    -- the bridge refuses: no Chromium to fall back to, the reason is kept for the player's message
    V.starts = {}
    local refuse = function(url) if url:find("/api/yt/start", 1, true) then return 500, '{"state":"error","error":"yt-dlp failed"}' end return http(url) end
    local s6 = session({ native = false, state = "missing", settings = { yt_pc_transcode = true }, bridge = BR, http = refuse })
    s6:load("otherVideo1", 0)
    check(#V.starts == 0 and not s6.fast and s6.starts_n == 0 and s6.fast_why and s6.fast_why:find("yt-dlp failed", 1, true),
        "bridge refused, no Chromium: nothing started, reason kept (" .. tostring(s6.fast_why) .. ")")
    -- with Chromium installed (state off) the Engine setting still decides as before
    local s7 = session({ native = false, state = "off", settings = { yt_pc_transcode = true }, bridge = BR, http = http })
    V.starts = {}
    s7:load(NN.id, 0)
    check(#V.starts == 0 and s7.starts_n == 1, "Chromium engine with the bundle installed: Chromium as before")
end

---------------------------------------------------------------------------------------------------
-- 5. main.lua: the setting, its default, and the frame path
---------------------------------------------------------------------------------------------------
do
    local m = readFile(plugin .. "/main.lua")
    check(m:find('s:set("nat_cpu_dither", not s:get("nat_cpu_dither", false))', 1, true) and m:find("Dither on the Kobo's CPU (Native, B&W modes)", 1, true),
        "menu row toggles nat_cpu_dither")
    check(m:find('App.store:get("nat_cpu_dither", false)', 1, true), "default off")
    check(m:find("pend.pre and E.preDithered(mode) or mode", 1, true), "frameTick presents pre-dithered frames with the dither-off mode")
end

print(checks .. " checks, " .. failed .. " failed")
os.exit(failed == 0 and 0 or 1)
