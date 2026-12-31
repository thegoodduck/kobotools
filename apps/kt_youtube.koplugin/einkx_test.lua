-- kt_youtube: the opt-in e-ink experiments of ktyt_eink.lua (latency log, DU before A2, software ordered
-- dither + hardware quantise, one bounding rectangle for whole-frame motion), on a stand-in for the Kobo's
-- MTK hwtcon driver: SEND_UPDATE, the submission and completion waits and a fake clock are mocked, so the
-- MTK code path runs here. Also proves that with every setting at its default every non-Flow mode sends
-- exactly the same updates (region, waveform, flags, dither mode, waits) and leaves exactly the same
-- framebuffer bytes as before these experiments, and every mode does with flow_merge = "legacy"
-- (baseline: commit 5a5a1f5, read with git; plus recorded digests). The Flow modes' round-39 merge is
-- tested in flowfix_test.lua.
-- Run from the repo root:  luajit apps/kt_youtube.koplugin/einkx_test.lua
local ffi = require("ffi")
local bit = require("bit")

local n, bad = 0, 0
local function check(ok, what) n = n + 1; if not ok then bad = bad + 1; print("FAIL " .. what) end end

---------------------------------------------------------------------------------------------------
-- stand-ins: blitbuffer, device (MTK), logger, ffi/util, the hwtcon ioctl
---------------------------------------------------------------------------------------------------
local BB = { TYPE_BB8 = 1, TYPE_BBRGB24 = 4, TYPE_BBRGB32 = 5 }
local M = {}
M.__index = M
function BB.new(w, h, t)
    t = t or BB.TYPE_BB8
    local bpp = t == BB.TYPE_BBRGB32 and 4 or 1
    return setmetatable({ w = w, h = h, t = t, bpp = bpp, stride = w * bpp, data = ffi.new("uint8_t[?]", w * bpp * h) }, M)
end
function M:getWidth() return self.w end
function M:getHeight() return self.h end
function M:getType() return self.t end
function M:free() end
function M:blitFrom(src, dx, dy, sx, sy, w, h)
    w, h = math.min(w, src.w - sx, self.w - dx), math.min(h, src.h - sy, self.h - dy)
    if w <= 0 or h <= 0 or sx < 0 or sy < 0 or dx < 0 or dy < 0 then return end
    for j = 0, h - 1 do
        local d, s = self.data + (dy + j) * self.stride + dx * self.bpp, src.data + (sy + j) * src.stride + sx * src.bpp
        if src.bpp == self.bpp then ffi.copy(d, s, w * self.bpp)
        else for i = 0, w - 1 do for k = 0, self.bpp - 1 do d[i * self.bpp + k] = s[i * src.bpp] end end end
    end
end
-- KOReader: clip to the buffer, align x/y down and the far edge up to `a`
function M:getBoundedRect(x, y, w, h, a)
    local x1, y1 = math.min(self.w, x + w), math.min(self.h, y + h)
    x, y = math.max(0, x), math.max(0, y)
    if a then
        x, y = x - x % a, y - y % a
        x1, y1 = math.min(self.w, x1 + (a - x1 % a) % a), math.min(self.h, y1 + (a - y1 % a) % a)
    end
    return x, y, x1 - x, y1 - y
end
function M:getPhysicalRect(x, y, w, h) return x, y, w, h end

pcall(ffi.cdef, [[
struct hwtcon_rect { uint32_t top; uint32_t left; uint32_t width; uint32_t height; };
struct hwtcon_update_data { struct hwtcon_rect update_region; uint32_t waveform_mode; uint32_t update_mode;
  uint32_t update_marker; unsigned flags; int dither_mode; };
]])

local clock = 100
local log            -- every driver call, as text
local drv = {}       -- marker -> { taken = t, done = t }
local fail_next = false
local DUR = { [1] = 0.27, [6] = 0.13 }
local function fnv(p, len, h)
    h = h or 2166136261
    for i = 0, len - 1 do h = bit.bxor(h, p[i]); h = bit.tobit(h * 16777619) end
    return h
end
local Screen = { bb = BB.new(320, 240, BB.TYPE_BBRGB32), fd = 3 }
function Screen:isBGRFrameBuffer() return true end
function Screen:isColorEnabled() return true end
local marker_n = 0
function Screen:_get_next_marker() marker_n = marker_n + 1; return marker_n end
local function waitSub(_, m)
    log[#log + 1] = "S" .. m
    local d = drv[m]
    if d and clock < d.taken then clock = d.taken end
end
local function waitDone(_, m)
    log[#log + 1] = "D" .. m
    local d = drv[m]
    if d and clock < d.done then clock = d.done end
end
Screen.mech_wait_update_submission = waitSub
Screen.mech_wait_update_complete = waitDone
for _, k in ipairs({ "refreshA2", "refreshFast", "refreshFull", "refreshPartial" }) do
    Screen[k] = function(_, x, y, w, h) log[#log + 1] = table.concat({ k, x, y, w, h }, ",") .. string.format(",%08x", fnv(Screen.bb.data, Screen.bb.stride * Screen.bb.h)) end
end
local sends = {} -- structured copy of each SEND_UPDATE
_G.KT_SEND = function(fd, d)
    local r = d.update_region
    local bb = Screen.bb
    -- what the driver reads: the update's region of the framebuffer
    local h = 2166136261
    for j = 0, r.height - 1 do h = fnv(bb.data + (r.top + j) * bb.stride + r.left * 4, r.width * 4, h) end
    local s = { x = r.left, y = r.top, w = r.width, h = r.height, wfm = d.waveform_mode, full = d.update_mode,
        m = d.update_marker, flags = d.flags, dmode = d.dither_mode, hash = h }
    sends[#sends + 1] = s
    log[#log + 1] = string.format("U%d,%d,%d,%d,%d,%d,%d,%d,0x%x,0x%x,%08x", fd, s.x, s.y, s.w, s.h, s.wfm, s.full, s.m, s.flags, s.dmode, h)
    if fail_next then fail_next = false; return -1 end
    drv[d.update_marker] = { taken = clock + 0.003, done = clock + (DUR[d.waveform_mode] or 0.45) }
    return 0
end
local Device = { screen = Screen, mtk = true }
function Device:isMTK() return self.mtk end
package.loaded["ffi/blitbuffer"] = BB
package.loaded["device"] = Device
package.loaded["logger"] = { warn = function() end, info = function() end, dbg = function() end }
package.loaded["ffi/util"] = { getTimestamp = function() return clock end }

local function here()
    local d = (arg and arg[0] or ""):match("^(.*/)")
    if d then return d end
    local f = io.open("ktyt_eink.lua")
    if f then f:close(); return "" end
    return "apps/kt_youtube.koplugin/"
end
-- load a version of ktyt_eink.lua with its one hwtcon ioctl routed to KT_SEND
local function load(src, name)
    local s, k = src:gsub("C%.ioctl%(fb%.fd, C%.HWTCON_SEND_UPDATE, d%)", "KT_SEND(fb.fd, d)")
    assert(k == 1, name .. ": SEND_UPDATE call not found")
    return assert(loadstring(s, "=" .. name))()
end
local function readFile(p) local f = assert(io.open(p, "rb")); local s = f:read("*a"); f:close(); return s end
local NEW_SRC = readFile(here() .. "ktyt_eink.lua")
local E = load(NEW_SRC, "ktyt_eink")

---------------------------------------------------------------------------------------------------
-- synthetic video: a gradient background with grain, a static logo and a moving bar
---------------------------------------------------------------------------------------------------
local VX, VY, VW, VH = 16, 32, 288, 160
local function videoFrame(i, t, bigmove)
    local b = BB.new(VW, VH, t)
    local p = b.data
    local seed = 99
    for y = 0, VH - 1 do
        for x = 0, VW - 1 do
            seed = (seed * 1103515245 + 12345) % 2147483648
            local v = (x + y * 2) % 256
            if bigmove then v = (v + i * 37) % 256 end
            if x >= 200 and x < 240 and y < 40 then v = 255 - v end            -- static logo
            local bx = (i * 23) % VW
            if x >= bx and x < bx + 30 then v = 255 - v end                   -- moving bar
            for k = 0, b.bpp - 1 do p[y * b.stride + x * b.bpp + k] = (v + k * 50 + math.floor(seed / 65536) % 7) % 256 end
        end
    end
    return b
end
local frames = { c = {}, g = {}, cb = {} }
for i = 1, 8 do
    frames.c[i] = videoFrame(i, BB.TYPE_BBRGB32)
    frames.g[i] = videoFrame(i, BB.TYPE_BB8)
    frames.cb[i] = videoFrame(i, BB.TYPE_BBRGB32, true)
end

-- the app's calls, as main.lua makes them: frames (hq on the 1st and every 10th), the info line, a flash
-- reset, a paused hq still; returns the driver log
local function scenario(Emod, key, mtk, opts)
    opts = opts or {}
    Device.mtk = mtk
    Screen.bb = BB.new(320, 240, BB.TYPE_BBRGB32)
    log, drv, sends, marker_n, clock = {}, {}, {}, 0, 100
    local eng = Emod.new()
    local mode = Emod.BY_KEY[key]
    local fr = opts.frames or (mode.grey and frames.g or frames.c)
    local prev
    for i = 1, opts.steps or 24 do
        clock = clock + (opts.dt or 0.06)
        local img = fr[(i - 1) % #fr + 1]
        eng:present(img, prev, VX, VY, VX, VY, VW, VH, mode, { hq = i == 1 or i % 10 == 0 })
        prev = img
        if i % 7 == 0 then
            eng.markers.info = eng:rawSubmit(VX, VY + VH + 8, VW, 16, mode.wfm, mode.full, mode.cfa, mode.dither)
        end
        if i == 15 then -- flashReset()
            eng:waitIdle()
            local m = eng:rawSubmit(VX, VY, VW, VH, mode.grey and Emod.W.GC16 or Emod.W.GCC16, true, not mode.grey, nil)
            eng:waitMarker(m)
        end
    end
    eng:waitIdle()
    eng:submit(VX, VY, VW, VH, mode, { hq = true })
    eng:waitIdle()
    log[#log + 1] = string.format("fb %08x", fnv(Screen.bb.data, Screen.bb.stride * Screen.bb.h))
    -- waitIdle() waits on its markers in pairs() order, and LuaJIT randomises string hashes per process:
    -- sort each run of completion waits so the digest is the same in every process
    local out, run = {}, {}
    local function flush() table.sort(run); for _, x in ipairs(run) do out[#out + 1] = x end; run = {} end
    for _, x in ipairs(log) do if x:sub(1, 1) == "D" then run[#run + 1] = x else flush(); out[#out + 1] = x end end
    flush()
    return table.concat(out, "\n"), eng
end
local function allModes(Emod, mtk, filter)
    local out = {}
    for _, m in ipairs(Emod.MODES) do
        if not filter or filter(m) then for _, algo in ipairs({ "auto", "ordered" }) do
            for _, wc in ipairs({ true, false }) do
                Emod.dither_algo, Emod.wait_complete = algo, wc
                out[#out + 1] = "## " .. m.key .. " " .. algo .. " " .. tostring(wc) .. "\n" .. scenario(Emod, m.key, mtk)
            end
        end end
    end
    Emod.dither_algo, Emod.wait_complete = "auto", true
    return table.concat(out, "\n")
end

---------------------------------------------------------------------------------------------------
-- 1. defaults = exactly the old behaviour for every non-Flow mode; the Flow modes' round-39 merge
--    (flow_merge "cost", the default) changes their rectangles on purpose (flowfix_test.lua checks it),
--    and flow_merge = "legacy" still gives the old output for every mode, Flow included
---------------------------------------------------------------------------------------------------
do
    local function notFlow(m) return m.strat ~= "flow" end
    local newMTK, newGen = allModes(E, true, notFlow), allModes(E, false, notFlow)
    E.flow_merge = "legacy"
    local legMTK, legGen = allModes(E, true), allModes(E, false)
    E.flow_merge = "cost"
    local function digest(s) return string.format("%08x:%d", fnv(ffi.cast("const uint8_t *", s), #s), #s) end
    local p = io.popen("git show 5a5a1f5:apps/kt_youtube.koplugin/ktyt_eink.lua 2>/dev/null")
    local old_src = p and p:read("*a") or ""
    if p then p:close() end
    if #old_src > 1000 then
        local OLD = load(old_src, "ktyt_eink_5a5a1f5")
        local oldMTK, oldGen = allModes(OLD, true, notFlow), allModes(OLD, false, notFlow)
        check(newMTK == oldMTK, "defaults, non-Flow modes: MTK driver calls and framebuffer identical to 5a5a1f5")
        check(newGen == oldGen, "defaults, non-Flow modes: generic refresh calls and framebuffer identical to 5a5a1f5")
        local allMTK, allGen = allModes(OLD, true), allModes(OLD, false)
        check(legMTK == allMTK, "flow_merge legacy, every mode: MTK driver calls and framebuffer identical to 5a5a1f5")
        check(legGen == allGen, "flow_merge legacy, every mode: generic refresh calls and framebuffer identical to 5a5a1f5")
        if os.getenv("EINKX_DIGEST") then print("digest", digest(oldMTK), digest(oldGen), digest(allMTK), digest(allGen)) end
    else
        print("(git baseline 5a5a1f5 not available: checking the recorded digests only)")
    end
    -- recorded from 5a5a1f5 with this scenario (all modes: round 38's digests; non-Flow: this round's)
    check(digest(newMTK) == "ffffffffa0314d40:104775", "defaults, non-Flow modes: MTK log digest " .. digest(newMTK))
    check(digest(newGen) == "47542a09:77047", "defaults, non-Flow modes: generic log digest " .. digest(newGen))
    check(digest(legMTK) == "1c6774ec:122527", "flow_merge legacy: MTK log digest " .. digest(legMTK))
    check(digest(legGen) == "7db41de9:83283", "flow_merge legacy: generic log digest " .. digest(legGen))
    -- the log itself ran with latency logging off: no ring was made
    local _, eng = scenario(E, "flowcolor", true)
    check(eng.lat == nil and eng.sw_buf == nil, "defaults: no latency ring, no dither buffer")
end

---------------------------------------------------------------------------------------------------
-- 2. settings
---------------------------------------------------------------------------------------------------
do
    E.configure(function(_, d) return d end)
    check(E.lat_log == "off" and E.a2_prep == false and E.sw_dither == "off" and E.flow_bbox == 0
        and E.sw_dither_scope == "color" and E.sw_dither_kind == "threshold" and E.sw_dither_amp == 1, "configure: defaults")
    check(E.activeOptions() == "", "configure: nothing active by default")
    local vals = { lat_log = "probe", a2_prep = true, sw_dither = "bluenoise", sw_dither_scope = "all", sw_dither_kind = "offset",
        sw_dither_amp = 0.5, flow_bbox = 0.85 }
    E.configure(function(k, d) local v = vals[k]; if v == nil then return d end return v end)
    check(E.lat_log == "probe" and E.a2_prep and E.sw_dither == "bluenoise" and E.sw_dither_scope == "all"
        and E.sw_dither_kind == "offset" and E.sw_dither_amp == 0.5 and E.flow_bbox == 0.85, "configure: values read")
    check(E.activeOptions():find("bluenoise", 1, true) and E.activeOptions():find("85%", 1, true), "configure: activeOptions " .. E.activeOptions())
    vals = { lat_log = "lots", a2_prep = "yes", sw_dither = "fs", sw_dither_amp = 7, flow_bbox = 3 }
    E.configure(function(k, d) local v = vals[k]; if v == nil then return d end return v end)
    check(E.lat_log == "off" and E.a2_prep == false and E.sw_dither == "off" and E.sw_dither_amp == 1 and E.flow_bbox == 0,
        "configure: bad values fall back to safe ones")
end
local function defaults() E.configure(function(_, d) return d end); E.dither_algo, E.wait_complete = "auto", true end

---------------------------------------------------------------------------------------------------
-- 3. dither masks and the dither loop
---------------------------------------------------------------------------------------------------
-- void-and-cluster, the generator of the embedded blue-noise table (Gaussian sigma 1.5, radius 6,
-- 10 % random initial points from a fixed LCG; ties -> lowest index)
local function blueNoise(nn)
    local N = nn * nn
    local K = {}
    for dy = -6, 6 do for dx = -6, 6 do K[#K + 1] = { dx, dy, math.exp(-(dx * dx + dy * dy) / (2 * 1.5 * 1.5)) } end end
    local en, on = ffi.new("double[?]", N), ffi.new("uint8_t[?]", N)
    local function add(p, s)
        local px, py = p % nn, math.floor(p / nn)
        for _, k in ipairs(K) do local q = ((py + k[2]) % nn) * nn + (px + k[1]) % nn; en[q] = en[q] + s * k[3] end
    end
    local function tight() local b, bv = -1, -1e300; for i = 0, N - 1 do if on[i] == 1 and en[i] > bv then b, bv = i, en[i] end end; return b end
    local function void() local b, bv = -1, 1e300; for i = 0, N - 1 do if on[i] == 0 and en[i] < bv then b, bv = i, en[i] end end; return b end
    local seed, ones = 12345, 0
    while ones < math.floor(N / 10) do
        seed = (seed * 1103515245 + 12345) % 2147483648
        local p = math.floor(seed / 65536) % N
        if on[p] == 0 then on[p] = 1; add(p, 1); ones = ones + 1 end
    end
    while true do
        local t = tight(); on[t] = 0; add(t, -1)
        local v = void()
        if v == t then on[t] = 1; add(t, 1); break end
        on[v] = 1; add(v, 1)
    end
    local rank = {}
    local so, se = ffi.new("uint8_t[?]", N), ffi.new("double[?]", N)
    ffi.copy(so, on, N); ffi.copy(se, en, N * 8)
    local r = ones
    while r > 0 do local t = tight(); on[t] = 0; add(t, -1); r = r - 1; rank[t] = r end
    ffi.copy(on, so, N); ffi.copy(en, se, N * 8)
    r = ones
    while r < N do local v = void(); on[v] = 1; add(v, 1); rank[v] = r; r = r + 1 end
    return rank
end
do
    local rk = blueNoise(64)
    local L = E._maskLevels("bluenoise")
    local same, count = true, {}
    for i = 0, 4095 do
        if L[i] ~= math.floor(rk[i] / 64) then same = false end
        count[L[i]] = (count[L[i]] or 0) + 1
    end
    check(same, "blue noise: the embedded table is the void-and-cluster output")
    local even = true
    for l = 0, 63 do if count[l] ~= 64 then even = false end end
    check(even, "blue noise: every level 0..63 covers exactly 64 pixels")
    -- blue noise = little low-frequency energy: the 8x8 block means vary far less than for white noise
    local function blockVar(get)
        local s, s2, nb = 0, 0, 0
        for by = 0, 7 do for bx = 0, 7 do
            local m = 0
            for y = 0, 7 do for x = 0, 7 do m = m + get(by * 8 + y, bx * 8 + x) end end
            m = m / 64; s, s2, nb = s + m, s2 + m * m, nb + 1
        end end
        return s2 / nb - (s / nb) ^ 2
    end
    local seed = 7
    local wn = {}
    for i = 0, 4095 do seed = (seed * 1103515245 + 12345) % 2147483648; wn[i] = math.floor(seed / 65536) % 64 end
    local vb, vw = blockVar(function(y, x) return L[y * 64 + x] end), blockVar(function(y, x) return wn[y * 64 + x] end)
    check(vb < vw / 4, string.format("blue noise: 8x8 block-mean variance %.2f vs white noise %.2f", vb, vw))
    local B = E._maskLevels("bayer")
    local perm = true
    for by = 0, 7 do for bx = 0, 7 do
        local seen = {}
        for y = 0, 7 do for x = 0, 7 do seen[B[(by * 8 + y) * 64 + bx * 8 + x]] = true end end
        for l = 0, 63 do if not seen[l] then perm = false end end
    end end
    check(perm and B[0] == 0 and B[1] == 32 and B[64] == 48 and B[65] == 16, "bayer: every 8x8 tile is the standard 8x8 matrix")
end

-- reference: the straightforward per-pixel version of E.ditherRect
local function refDither(buf, stride, x0, y0, w, h, mask, kind, amp, luma, rs, bs)
    local L = E._maskLevels(mask)
    for y = y0, y0 + h - 1 do
        for x = x0, x0 + w - 1 do
            local p = buf + y * stride + x * 4
            local lv = L[(y % 64) * 64 + x % 64]
            local thr = (2 * lv + 1) * 2 -- on the 0..255 scale: on when c >= thr (c even part)
            if kind == "offset" then
                local o = math.floor(amp * (128 - thr) + 0.5)
                for k = 0, 2 do local v = p[k] + o; p[k] = v < 0 and 0 or (v > 255 and 255 or v) end
            elseif luma then
                local l = math.floor((54 * p[rs / 8] + 183 * p[1] + 19 * p[bs / 8]) / 256)
                local v = math.floor(l / 2) >= 2 * lv + 1 and 255 or 0
                p[0], p[1], p[2] = v, v, v
            else
                for k = 0, 2 do p[k] = math.floor(p[k] / 2) >= 2 * lv + 1 and 255 or 0 end
            end
        end
    end
end
do
    local W_, H_ = 150, 90
    local function img()
        local b = ffi.new("uint8_t[?]", W_ * H_ * 4)
        local s = 5
        for i = 0, W_ * H_ * 4 - 1 do s = (s * 1103515245 + 12345) % 2147483648; b[i] = math.floor(s / 65536) % 256 end
        return b
    end
    local src = img()
    local ok = true
    for _, c in ipairs({ { "bluenoise", "threshold", 1, false }, { "bayer", "threshold", 1, false }, { "bluenoise", "threshold", 1, true },
        { "bluenoise", "offset", 1, false }, { "bayer", "offset", 0.5, false } }) do
        local a, b = ffi.new("uint8_t[?]", W_ * H_ * 4), ffi.new("uint8_t[?]", W_ * H_ * 4)
        ffi.copy(a, src, W_ * H_ * 4); ffi.copy(b, src, W_ * H_ * 4)
        E.ditherRect(a, W_ * 4, 13, 7, 101, 61, c[1], c[2], c[3], c[4], 16, 0)
        refDither(b, W_ * 4, 13, 7, 101, 61, c[1], c[2], c[3], c[4], 16, 0)
        local same = ffi.string(a, W_ * H_ * 4) == ffi.string(b, W_ * H_ * 4)
        if not same then print("  differs:", c[1], c[2], c[3], tostring(c[4])) end
        ok = ok and same
        -- outside the rectangle nothing moved, and the 4th byte is kept everywhere
        local keep = true
        for y = 0, H_ - 1 do for x = 0, W_ - 1 do
            local o = (y * W_ + x) * 4
            local inside = x >= 13 and x < 114 and y >= 7 and y < 68
            if a[o + 3] ~= src[o + 3] then keep = false end
            if not inside and (a[o] ~= src[o] or a[o + 1] ~= src[o + 1] or a[o + 2] ~= src[o + 2]) then keep = false end
        end end
        ok = ok and keep
    end
    check(ok, "ditherRect = the per-pixel reference (5 variants), only inside the rectangle, 4th byte kept")
    -- tone: a flat value v dithers to v/255 on (+- 1/64), 0 and 255 stay 0 and 255
    local tone = true
    for _, v in ipairs({ 0, 1, 37, 128, 200, 254, 255 }) do
        local b = ffi.new("uint8_t[?]", 64 * 64 * 4)
        for i = 0, 64 * 64 - 1 do b[i * 4], b[i * 4 + 1], b[i * 4 + 2] = v, v, v end
        E.ditherRect(b, 256, 0, 0, 64, 64, "bluenoise", "threshold", 1, false)
        local on = 0
        for i = 0, 64 * 64 - 1 do if b[i * 4] == 255 then on = on + 1 end end
        local want = v / 255
        if math.abs(on / 4096 - want) > 1 / 64 + 1e-9 then tone = false; print("  tone", v, on / 4096) end
        if (v == 0 and on ~= 0) or (v == 255 and on ~= 4096) then tone = false end
    end
    check(tone, "threshold dither keeps the tone; black stays black, white stays white")
    -- fixed to the glass: the same picture dithered as one rectangle or as two gives the same bits
    local a, b = ffi.new("uint8_t[?]", W_ * H_ * 4), ffi.new("uint8_t[?]", W_ * H_ * 4)
    ffi.copy(a, src, W_ * H_ * 4); ffi.copy(b, src, W_ * H_ * 4)
    E.ditherRect(a, W_ * 4, 0, 0, W_, H_, "bluenoise", "threshold", 1, false)
    E.ditherRect(b, W_ * 4, 0, 0, 77, H_, "bluenoise", "threshold", 1, false)
    E.ditherRect(b, W_ * 4, 77, 0, W_ - 77, H_, "bluenoise", "threshold", 1, false)
    check(ffi.string(a, W_ * H_ * 4) == ffi.string(b, W_ * H_ * 4), "dither pattern is fixed to the screen, not to the rectangle")
    -- a block copied out of the screen and dithered with its screen coordinates (mx, my) gets the same bits
    local blk = ffi.new("uint8_t[?]", 40 * 30 * 4)
    for j = 0, 29 do ffi.copy(blk + j * 160, src + ((20 + j) * W_ + 50) * 4, 160) end
    E.ditherRect(blk, 160, 0, 0, 40, 30, "bluenoise", "threshold", 1, false, 16, 0, 50, 20)
    local same = true
    for j = 0, 29 do if ffi.string(blk + j * 160, 160) ~= ffi.string(a + ((20 + j) * W_ + 50) * 4, 160) then same = false end end
    check(same, "ditherRect: mask coordinates of a copied-out block")
end

---------------------------------------------------------------------------------------------------
-- 4. software dither on the (mock) MTK path
---------------------------------------------------------------------------------------------------
do
    defaults()
    -- reference framebuffer bytes at every send and at the end, without software dither
    local base = scenario(E, "flowcolor", true)
    local base_sends = sends
    E.sw_dither = "bluenoise"
    local withsw = scenario(E, "flowcolor", true)
    local fast, q, binary, restored = 0, true, true, true
    for k, s in ipairs(sends) do
        if s.wfm == E.W.DU then -- (the info line too: it is a colour DU update)
            fast = fast + 1
            if s.dmode ~= 0x300 or bit.band(s.flags, 1) == 0 or bit.band(s.flags, 0x600) ~= 0x600 then q = false end
        elseif s.dmode ~= base_sends[k].dmode then q = false end
    end
    check(fast > 5 and q, "sw dither: colour DU updates go out as quantise-only (0x300) with CFA G2; others unchanged (" .. fast .. " DU)")
    -- the final framebuffer (after flash, paused still, waitIdle) is the clean picture
    check(withsw:match("fb %x+$") == base:match("fb %x+$"), "sw dither: framebuffer restored once the driver took the update")
    check(#sends == #base_sends, "sw dither: same number of updates")
    -- at send time the driver saw 0/255 channels inside the video area
    E.sw_dither = "off"
    -- direct check of one update: dithered while sent, restored after flushSub
    Device.mtk = true
    Screen.bb = BB.new(320, 240, BB.TYPE_BBRGB32)
    log, drv, sends, marker_n, clock = {}, {}, {}, 0, 100
    local eng = E.new()
    local img = frames.c[3]
    Screen.bb:blitFrom(img, VX, VY, 0, 0, VW, VH)
    local before = ffi.string(Screen.bb.data, Screen.bb.stride * Screen.bb.h)
    E.sw_dither = "bluenoise"
    local seen
    local orig = _G.KT_SEND
    _G.KT_SEND = function(fd, d)
        seen = true
        local fb = Screen.bb
        for y = VY, VY + VH - 1, 5 do for x = VX, VX + VW - 1, 3 do
            for k = 0, 2 do local v = fb.data[y * fb.stride + x * 4 + k]; if v ~= 0 and v ~= 255 then binary = false end end
        end end
        return orig(fd, d)
    end
    eng:rawSubmit(VX, VY, VW, VH, E.W.DU, false, true, 0x302)
    _G.KT_SEND = orig
    check(seen and binary, "sw dither: the driver reads 0/255 channels")
    check(ffi.string(Screen.bb.data, Screen.bb.stride * Screen.bb.h) ~= before, "sw dither: framebuffer dithered until taken")
    eng:flushSub()
    check(ffi.string(Screen.bb.data, Screen.bb.stride * Screen.bb.h) == before, "sw dither: flushSub restores the framebuffer")
    -- scope: B&W modes keep the hardware dither unless scope = all; Y4 (grey GLR16) never changes
    sends = {}
    eng:rawSubmit(VX, VY, VW, VH, E.W.A2, false, false, 0x302); eng:flushSub()
    eng:rawSubmit(VX, VY, VW, VH, E.W.GLR16, true, false, 0x102); eng:flushSub()
    check(sends[1].dmode == 0x301 and sends[2].dmode == 0x101, "sw dither: scope colour leaves B&W (0x301) and Y4 (0x101) alone")
    E.sw_dither_scope = "all"
    sends = {}
    eng:rawSubmit(VX, VY, VW, VH, E.W.A2, false, false, 0x302)
    local s = sends[1]
    local grey = true
    for y = VY, VY + VH - 1, 7 do for x = VX, VX + VW - 1, 5 do
        local p = Screen.bb.data + y * Screen.bb.stride + x * 4
        if p[0] ~= p[1] or p[1] ~= p[2] or (p[0] ~= 0 and p[0] ~= 255) then grey = false end
    end end
    eng:flushSub()
    check(s.dmode == 0x300 and grey, "sw dither: scope all dithers B&W updates on luma (equal channels)")
    check(ffi.string(Screen.bb.data, Screen.bb.stride * Screen.bb.h) == before, "sw dither: restored (scope all)")
    -- a failed ioctl restores at once; no submission wait = no software dither
    fail_next = true
    eng:rawSubmit(VX, VY, VW, VH, E.W.DU, false, true, 0x302)
    check(ffi.string(Screen.bb.data, Screen.bb.stride * Screen.bb.h) == before, "sw dither: failed SEND_UPDATE restores at once")
    Screen.mech_wait_update_submission = nil
    sends = {}
    eng:rawSubmit(VX, VY, VW, VH, E.W.DU, false, true, 0x302)
    check(sends[1].dmode == 0x302 and ffi.string(Screen.bb.data, Screen.bb.stride * Screen.bb.h) == before,
        "sw dither: off without a submission wait (nothing could restore the framebuffer)")
    Screen.mech_wait_update_submission = waitSub
    eng:waitIdle()
    -- the other variants run end to end too, and restore
    E.sw_dither = "off"
    local base_fc = scenario(E, "fastcolor", true)
    for _, v in ipairs({ { "bayer", "threshold" }, { "bluenoise", "offset" } }) do
        E.sw_dither, E.sw_dither_kind, E.sw_dither_scope = v[1], v[2], "color"
        local out = scenario(E, "fastcolor", true)
        local q2 = true
        for _, x in ipairs(sends) do if x.wfm == E.W.DU and x.y < VY + VH and x.dmode ~= 0x300 then q2 = false end end
        check(q2 and out:match("fb %x+$") == base_fc:match("fb %x+$") or false, "sw dither " .. v[1] .. "/" .. v[2] .. ": quantise-only, restored")
    end
    -- dropShown with an update still untaken restores first
    E.sw_dither, E.sw_dither_kind = "bluenoise", "threshold"
    Screen.bb = BB.new(320, 240, BB.TYPE_BBRGB32)
    Screen.bb:blitFrom(img, VX, VY, 0, 0, VW, VH)
    eng = E.new()
    eng:rawSubmit(VX, VY, VW, VH, E.W.DU, false, true, 0x302)
    eng:dropShown()
    check(ffi.string(Screen.bb.data, Screen.bb.stride * Screen.bb.h) == before and eng.sw_buf == nil, "sw dither: dropShown restores, frees the buffer")
    defaults()
end

---------------------------------------------------------------------------------------------------
-- 5. DU before A2 (a2_prep)
---------------------------------------------------------------------------------------------------
do
    defaults()
    local function wfms(list) local t = {}; for _, s in ipairs(list) do t[#t + 1] = s.wfm end return t end
    -- whole (B&W): the frame after an hq frame goes out on DU, then A2 again
    E.a2_prep = true
    scenario(E, "bw", true, { steps = 4 })
    local w = wfms(sends)
    check(w[1] == E.W.GLR16 and w[2] == E.W.DU and w[3] == E.W.A2 and w[4] == E.W.A2, "a2_prep whole: GLR16, DU, A2, A2 (" .. table.concat(w, " ") .. ")")
    -- after the flash reset (frame 15) the next frame is DU again
    scenario(E, "bw", true, { steps = 17 })
    local afterflash
    for k, s in ipairs(sends) do if s.wfm == E.W.GC16 then afterflash = sends[k + 1] end end
    check(afterflash and afterflash.wfm == E.W.DU, "a2_prep whole: DU after a flash reset")
    E.a2_prep = false
    scenario(E, "bw", true, { steps = 4 })
    w = wfms(sends)
    check(w[2] == E.W.A2, "a2_prep off: A2 straight after the hq frame (as before)")
    -- flow: blocks that settled into GLR16/GLRC16 are driven on DU first, then A2
    E.a2_prep = true
    scenario(E, "flow", true, { steps = 6, dt = 0.2 })
    local seq = {}
    for _, s in ipairs(sends) do if s.y < VY + VH then seq[#seq + 1] = s.wfm end end
    check(seq[1] == E.W.GLRC16 and seq[2] == E.W.DU, "a2_prep flow: first fast update after the hq frame is DU")
    local a2 = false
    for k = 3, #seq do if seq[k] == E.W.A2 then a2 = true end end
    check(a2, "a2_prep flow: later updates of moving blocks are A2")
    -- bridging: a settled block between two moving ones is not swept into the fast rectangle
    local eng = E.new()
    local mode = E.BY_KEY.flow
    Screen.bb = BB.new(320, 240, BB.TYPE_BBRGB32)
    clock = 200
    local a = frames.c[1]
    eng:present(a, nil, VX, VY, VX, VY, VW, VH, mode, { hq = true })
    clock = clock + 1
    local b = BB.new(VW, VH, BB.TYPE_BBRGB32); ffi.copy(b.data, a.data, VW * VH * 4)
    for y = 0, 31 do for x = 0, 31 do
        for k = 0, 2 do b.data[y * b.stride + x * 4 + k] = 255 - b.data[y * b.stride + x * 4 + k]
            b.data[y * b.stride + (x + 64) * 4 + k] = 255 - b.data[y * b.stride + (x + 64) * 4 + k] end
    end end
    -- block 1 (x 32..63) shows a fast picture: drive it once on A2, so it is not settled
    eng.grid.settled[2] = false
    eng.grid.hq[2], eng.grid.still[2] = true, clock -- (waits for its settle redraw, as after a real A2 update)
    sends = {}
    eng:present(b, a, VX, VY, VX, VY, VW, VH, mode, {})
    check(#sends == 1 and sends[1].w == 96, "a2_prep flow: an unsettled idle block is still bridged (one 96-px rectangle)")
    eng = E.new()
    eng:present(a, nil, VX, VY, VX, VY, VW, VH, mode, { hq = true })
    clock = clock + 1
    sends = {}
    eng:present(b, a, VX, VY, VX, VY, VW, VH, mode, {})
    local widths = {}
    for _, s in ipairs(sends) do widths[#widths + 1] = s.w .. "/" .. s.wfm end
    check(#sends == 2 and sends[1].w == 32 and sends[2].w == 32 and sends[1].wfm == E.W.DU,
        "a2_prep flow: a settled block is not bridged (" .. table.concat(widths, " ") .. ")")
    E.a2_prep = false
    eng = E.new()
    eng:present(a, nil, VX, VY, VX, VY, VW, VH, mode, { hq = true })
    clock = clock + 1
    sends = {}
    eng:present(b, a, VX, VY, VX, VY, VW, VH, mode, {})
    local w2 = {}
    for _, s in ipairs(sends) do w2[#w2 + 1] = s.w .. "/" .. s.wfm end
    check(#sends == 2 and sends[1].w == 32 and sends[2].w == 32 and sends[1].wfm == E.W.A2 and sends[2].wfm == E.W.A2,
        "a2_prep off: a settled block is not bridged either (two A2 rectangles: " .. table.concat(w2, " ") .. ")")
    E.flow_merge = "legacy"
    eng = E.new()
    eng:present(a, nil, VX, VY, VX, VY, VW, VH, mode, { hq = true })
    clock = clock + 1
    sends = {}
    eng:present(b, a, VX, VY, VX, VY, VW, VH, mode, {})
    check(#sends == 1 and sends[1].w == 96 and sends[1].wfm == E.W.A2, "flow_merge legacy: bridged as in round 38 (one A2 rectangle)")
    E.flow_merge = "cost"
    -- tiles (hybrid turbo) and bands (B&W stream) use it too
    E.a2_prep = true
    scenario(E, "hybridturbo", true, { steps = 3, dt = 0.5 })
    local du = false
    for _, s in ipairs(sends) do if s.wfm == E.W.DU then du = true end end
    check(du, "a2_prep tiles: DU after the hq frame")
    scenario(E, "bwstream", true, { steps = 4, dt = 0.2 })
    w = wfms(sends)
    check(w[2] == E.W.DU and w[3] == E.W.DU and w[4] == E.W.A2, "a2_prep bands: each band's first fast update is DU (" .. table.concat(w, " ") .. ")")
    defaults()
end

---------------------------------------------------------------------------------------------------
-- 6. one bounding rectangle for whole-frame motion (flow_bbox)
---------------------------------------------------------------------------------------------------
do
    defaults()
    -- everything changes except a few scattered blocks
    local function pair()
        local a = frames.c[1]
        local b = BB.new(VW, VH, BB.TYPE_BBRGB32)
        for y = 0, VH - 1 do for x = 0, VW - 1 do
            local keep = (math.floor(x / 32) * 7 + math.floor(y / 32) * 3) % 11 == 0
            for k = 0, 3 do
                local v = a.data[y * a.stride + x * 4 + k]
                b.data[y * b.stride + x * 4 + k] = keep and v or (255 - v)
            end
        end end
        return a, b
    end
    local a, b = pair()
    local function run(bb_share, busy)
        sends = {}
        E.flow_bbox = bb_share
        Screen.bb = BB.new(320, 240, BB.TYPE_BBRGB32)
        clock = 300
        local eng = E.new()
        local mode = E.BY_KEY.flow
        eng:present(a, nil, VX, VY, VX, VY, VW, VH, mode, { hq = true })
        clock = clock + 0.5 -- after the hq frame (0.47 s), nothing to settle
        if busy then eng.grid.busy[busy] = clock + 1 end
        sends = {}
        eng:present(b, a, VX, VY, VX, VY, VW, VH, mode, {})
        return sends, eng
    end
    local s0 = run(0)
    local s1, e1 = run(0.85)
    check(#s0 > 1, "flow_bbox off: scattered still blocks split the frame (" .. #s0 .. " rectangles)")
    check(#s1 == 1 and s1[1].x == VX and s1[1].w == VW and s1[1].h == VH and e1.flow_bbox_used, "flow_bbox: one rectangle over the whole video")
    local s2 = run(0.85, 5)
    check(#s2 > 1, "flow_bbox: not used while a block inside is still being driven")
    local s3 = run(0.99)
    check(#s3 == #s0, "flow_bbox: not used below the share")
    defaults()
end

---------------------------------------------------------------------------------------------------
-- 7. latency log
---------------------------------------------------------------------------------------------------
do
    defaults()
    E.lat_log = "on"
    local _, eng = scenario(E, "flowcolor", true)
    local st = eng:latStats()
    check(st and st.updates == #sends, "latency: one record per update (" .. (st and st.updates or 0) .. "/" .. #sends .. ")")
    check(st and st.frames == 24, "latency: frames counted")
    local du
    for _, w in ipairs(st.waveforms) do if w.wfm == "DU/S" then du = w end end
    -- taken: exact (3 ms in the mock) when the submission wait blocked, else an upper bound (the next frame)
    local ex, ub = true, true
    for k = 0, eng.lat_n - 1 do
        local r = eng.lat[k]
        local tk = (r.tsub - r.te) * 1000
        if r.tsub == 0 then ub = false end
        if bit.band(r.bits, 1) ~= 0 then ex = ex and math.abs(tk - 3) < 1e-6 else ub = ub and tk >= 3 - 1e-6 end
    end
    check(du and du.n > 0 and du.ioctl == 0 and ex and ub, "latency: DU/S records; exact taken times = the mock's 3 ms, the rest upper bounds")
    local glrc
    for _, w in ipairs(st.waveforms) do if w.wfm == "GLRC16" then glrc = w end end
    check(glrc and glrc.done_n > 0 and math.abs(glrc.done - 450) < 1, "latency: exact completion of waited GLRC16 updates = the mock's 450 ms")
    local txt = eng:latText()
    check(txt and txt:find("DU/S", 1, true) and txt:find("updates", 1, true), "latency: report text")
    local path = os.tmpname()
    check(eng:latCSV(path), "latency: CSV written")
    local f = io.open(path); local lines = 0
    for _ in f:lines() do lines = lines + 1 end
    f:close(); os.remove(path)
    check(lines == st.updates + 1, "latency: CSV has a header and one line per update")
    -- probe: every 25th update is waited for at once (exact), and pixels/updates are unchanged
    E.lat_log = "probe"
    local probes, exact = 0, true
    local pst = select(2, scenario(E, "flow", true, { steps = 60 }))
    for k = 0, math.min(pst.lat_n, 1024) - 1 do
        local r = pst.lat[k]
        if bit.band(r.bits, 4) ~= 0 then
            probes = probes + 1
            if bit.band(r.bits, 2) == 0 or math.abs((r.tdone - r.ts) - (DUR[r.wfm] or 0.45)) > 1e-6 then exact = false end
        end
    end
    check(probes == math.ceil(pst.lat_n / 25) and exact, "latency probe: every 25th update timed exactly (" .. probes .. ")")
    E.lat_log = "off"
    local nolog = scenario(E, "flow", true, { steps = 60 })
    -- "on" changes nothing at all (no extra waits)
    E.lat_log = "on"
    local on = scenario(E, "flow", true, { steps = 60 })
    E.lat_log = "off"
    check(on == nolog, "latency on: driver calls and framebuffer identical to the log off")
    -- the ring wraps and forgets old markers
    E.lat_log = "on"
    Device.mtk = true
    eng = E.new()
    for i = 1, 1500 do eng:rawSubmit(VX, VY, 32, 32, E.W.A2, false, false, nil); eng:flushSub() end
    local slots = 0
    for _ in pairs(eng.lat_slot) do slots = slots + 1 end
    check(eng.lat_n == 1500 and slots <= 1024 and eng:latStats().updates == 1024, "latency: ring of 1024, marker map bounded (" .. slots .. ")")
    -- generic path (desktop) logs too
    Device.mtk = false
    eng = E.new()
    eng:rawSubmit(VX, VY, 32, 32, E.W.A2, false, false, nil)
    check(eng.lat_n == 1, "latency: generic path logs")
    defaults()
end

print(string.format("%d checks, %d failed", n, bad))
os.exit(bad == 0 and 0 or 1)
