-- kt_youtube e-ink video refresh engine.
--
-- Kobo Clara Colour = MediaTek "hwtcon" EPDC with a Kaleido 3 CFA panel (KOReader: Device:isMTK(),
-- hasKaleidoWfm). Waveform timings (FBInk docs / KOReader framebuffer_mxcfb.lua):
--   A2      ~120 ms  B&W only, ghosts; we feed it HW-dithered 1-bit frames (Y8 -> Y1).
--   DU      ~260 ms  any -> B&W. With HW dithering and the CFA post-process on, each colour sub-pixel is
--                    driven black/white independently = coarse dithered colour.
--   GLRC16  ~450 ms  Kaleido colour, REAGL (non-flashing), sent as UPDATE_MODE_FULL, CFA_EINK_G2 saturation.
--   GLR16   ~450 ms  16 greys, REAGL.   GCC16/GC16: flashing clears (manual only).
--
-- Three presentation strategies:
--   whole  : one update for the whole video rectangle, paced by waiting for the previous one.
--   bands  : "streaming" — the rectangle is cut into horizontal bands refreshed round-robin. The EPDC runs
--            updates of non-overlapping regions in parallel, so a new band starts every interval/N seconds:
--            the picture rolls continuously instead of changing all at once.
--   tiles  : the rectangle is a grid. Each new frame is compared with the previous one per tile; only tiles
--            that changed are refreshed (with the mode's fast waveform), and a tile that has stopped moving
--            is redrawn once with a high-quality colour waveform ("hybrid": fast motion, colour stills).
-- Region edges are aligned to 16 px (the driver's alignment), so regions never overlap.
--
-- Reliability rules (KOReader framebuffer_mxcfb.lua MTK path, FBInk fbink.h, E Ink docs):
--   * GLRC16/GCC16/GLR16 must be sent as UPDATE_MODE_FULL; DU/A2 as PARTIAL.
--   * After SEND_UPDATE, WAIT_FOR_UPDATE_SUBMISSION (cheap) before touching the framebuffer again.
--   * Never send an update over a region whose previous update hasn't completed (we wait per region);
--     the EPDC runs *non-overlapping* regions concurrently, overlapping ones collide and stall.
--   * A2 only drives black/white: feed it 1-bit (HW Y8->Y1 dithering) and clean up with a REAGL/GLRC16
--     pass now and then, or grey ghosts build up. Don't use CFA_SKIP (breaks at 32bpp, per KOReader).
--   * Kaleido 3 tops out around 8-9 full updates/s (E Ink); colour needs the slow CFA waveforms.
local Device = require("device")
local ffi = require("ffi")
local ffiutil = require("ffi/util")
local logger = require("logger")
local C = ffi.C
local Screen = Device.screen

local E = {}

local W = { DU = 1, GC16 = 2, GL16 = 3, GLR16 = 4, A2 = 6, GCC16 = 10, GLRC16 = 11, AUTO = 257 }
E.W = W
local F_DITHER = 0x1
local CFA_G2 = 0x600
-- dither_mode: 0x100/0x200/0x300 = Y8 -> Y4/Y2/Y1; low byte = algorithm (0 quantise, 1 ordered/Bayer,
-- 2 error diffusion). Done by the MDP hardware block, free for the CPU.
-- Motion uses ORDERED by default: error diffusion makes dots crawl over areas that didn't change, and every
-- flipped pixel adds ghosting; an ordered pattern is fixed to the screen, so a static area stays identical
-- from frame to frame (also lets the tile diff skip it). Settings > Dithering switches back to diffusion.
local DITHER_Y1 = 0x302 -- HWTCON_FLAG_USE_DITHERING_Y8_Y1_S
local DITHER_Y4 = 0x102 -- HWTCON_FLAG_USE_DITHERING_Y8_Y4_S
-- On the colour modes (CFA on) the regular Bayer grid beats against the Kaleido colour-filter grid and
-- shows as a dot screen over the picture, so "auto" uses ordered only for the black & white / grey modes.
E.dither_algo = "auto" -- "auto" | "ordered" | "diffusion" (set by the app from its settings)
local function ditherFor(dmode, cfa)
    if not dmode then return nil end
    local algo = E.dither_algo
    if algo == "auto" then algo = cfa and "diffusion" or "ordered" end
    if algo == "ordered" then return bit.bor(bit.band(dmode, 0xFF00), 0x01) end
    return bit.bor(bit.band(dmode, 0xFF00), 0x02)
end
E.ditherFor = ditherFor

-- The CFA_EINK_G2 flag we send with colour updates already boosts saturation by ~50% in the driver;
-- stacking a big CSS boost on top clips colours and kills contrast (KOReader #11756: >75% total
-- "murders content"). Keep the CSS boost moderate; the fast (dithered DU) modes get a little more,
-- since dithering to 8 primaries washes colour out.
-- brightness first: e-ink (and dithering especially) renders darker than a backlit screen
local COLOR_CSS = "brightness(1.1) saturate(1.2) contrast(1.06)"
local FAST_CSS = "brightness(1.15) saturate(1.4) contrast(1.08)"
local GREY_CSS = "grayscale(1) contrast(1.35) brightness(1.05)"

-- interval: whole = min seconds between frames; bands = seconds for one full sweep of all bands;
-- tiles = min seconds between frames. still: waveform for settled tiles (nil = none).
E.MODES = {
    { key = "color", name = "Colour", short = "Colour", group = "Classic",
      strat = "whole", wfm = W.GLRC16, full = true, cfa = true, interval = 0.42, css = COLOR_CSS, jpeg = 72, color = true,
      about = "Whole picture in full Kaleido colour (GLRC16). ~2 fps, changes all at once." },
    { key = "colorstream", name = "Colour stream", short = "Col strm", group = "Streaming",
      strat = "bands", bands = 4, wfm = W.GLRC16, full = true, cfa = true, interval = 0.46, css = COLOR_CSS, jpeg = 70, color = true,
      about = "Full colour, 4 rolling bands: something updates every ~0.12 s, no whole-frame jumps." },
    { key = "hybrid", name = "Hybrid colour (recommended)", short = "Hybrid", group = "Hybrid",
      strat = "tiles", cols = 4, rows = 4, wfm = W.DU, dither = DITHER_Y1, cfa = true, still = W.GLRC16,
      interval = 0.27, css = FAST_CSS, jpeg = 68, color = true, thresh = 10,
      about = "Moving parts on fast dithered colour (DU), parts that stop moving are redrawn in full colour." },
    { key = "smart", name = "Smart colour", short = "Smart", group = "Hybrid",
      strat = "tiles", cols = 4, rows = 4, wfm = W.GLRC16, full = true, cfa = true, still = nil,
      interval = 0.42, css = COLOR_CSS, jpeg = 70, color = true, thresh = 7,
      about = "Full colour, but only the parts of the picture that changed are refreshed (static areas stay calm)." },
    { key = "hybridturbo", name = "Hybrid turbo (B&W motion)", short = "Turbo", group = "Hybrid",
      strat = "tiles", cols = 4, rows = 4, wfm = W.A2, dither = DITHER_Y1, cfa = false, still = W.GLRC16,
      interval = 0.14, css = FAST_CSS, jpeg = 64, color = true, thresh = 12,
      about = "Motion in 1-bit black & white (A2, fastest), settled parts come back in colour. Experimental." },
    { key = "fastcolor", name = "Fast colour", short = "Fast col", group = "Classic",
      strat = "whole", wfm = W.DU, dither = DITHER_Y1, cfa = true, interval = 0.25, css = FAST_CSS, jpeg = 68, color = true,
      about = "Whole picture, dithered colour on DU. ~3-4 fps." },
    { key = "faststream", name = "Fast colour stream", short = "Fast strm", group = "Streaming",
      strat = "bands", bands = 3, wfm = W.DU, dither = DITHER_Y1, cfa = true, interval = 0.27, css = FAST_CSS, jpeg = 66, color = true,
      about = "Dithered colour in 3 rolling bands: an update every ~0.09 s." },
    { key = "bw", name = "Black & white", short = "B&W", group = "Classic",
      strat = "whole", wfm = W.A2, dither = DITHER_Y1, cfa = false, interval = 0.12, css = GREY_CSS, jpeg = 60, grey = true,
      about = "Whole picture, dithered 1-bit on A2. ~6-8 fps." },
    { key = "bwstream", name = "Black & white stream", short = "B&W strm", group = "Streaming",
      strat = "bands", bands = 2, wfm = W.A2, dither = DITHER_Y1, cfa = false, interval = 0.13, css = GREY_CSS, jpeg = 58, grey = true,
      about = "1-bit A2 in 2 rolling bands: the most fluid motion (~15 band updates/s)." },
    { key = "grey", name = "Greyscale", short = "Grey", group = "Classic",
      strat = "whole", wfm = W.GLR16, full = true, cfa = false, dither = DITHER_Y4, interval = 0.42, css = "grayscale(1) contrast(1.1)", jpeg = 66, grey = true,
      about = "16 grey levels (REAGL). ~2 fps, least ghosting." },
    { key = "greystream", name = "Greyscale stream", short = "Grey strm", group = "Streaming",
      strat = "bands", bands = 4, wfm = W.GLR16, full = true, cfa = false, dither = DITHER_Y4, interval = 0.46, css = "grayscale(1) contrast(1.1)", jpeg = 64, grey = true,
      about = "16 greys in 4 rolling bands." },
}
E.BY_KEY = {}
for i, m in ipairs(E.MODES) do m.index = i; E.BY_KEY[m.key] = m end

local function isMTK()
    return Device.isMTK and Device:isMTK() and Screen.fd and Screen.mech_wait_update_complete ~= nil and true or false
end
E.isMTK = isMTK
function E.hasColor()
    return Screen.isColorEnabled and Screen:isColorEnabled() or false
end
local function now() return ffiutil.getTimestamp() end
E.now = now

local Engine = {}
Engine.__index = Engine

function E.new()
    local e = setmetatable({ markers = {}, last_marker = nil, last_submit = 0, last_present = 0, times = {},
        frames = 0, mtk = isMTK(), band_i = 0, tiles = nil, layout_key = nil }, Engine)
    if e.mtk then
        local ok, data = pcall(ffi.new, "struct hwtcon_update_data")
        if ok then e.data = data else e.mtk = false end
    end
    return e
end

---------------------------------------------------------------------------------------------------
-- low level
---------------------------------------------------------------------------------------------------
-- wfm, full, flags, dither_mode -> one update of (x, y, w, h); returns the marker (MTK) or nil.
function Engine:rawSubmit(x, y, w, h, wfm, full, cfa, dmode)
    if self.mtk then
        local fb = Screen
        local d = self.data
        if fb.mech_poweron then pcall(fb.mech_poweron, fb) end
        local bb = fb.full_bb or fb.bb
        local px, py, pw, ph = bb:getBoundedRect(x, y, w, h, 16)
        px, py, pw, ph = bb:getPhysicalRect(px, py, pw, ph)
        if pw <= 1 or ph <= 1 then return nil end
        local color = E.hasColor()
        if (wfm == W.GLRC16 or wfm == W.GCC16) and not color then wfm = (wfm == W.GCC16) and W.GC16 or W.GLR16 end
        dmode = ditherFor(dmode, cfa)
        local flags = 0
        if dmode then flags = F_DITHER end
        if cfa and color then flags = bit.bor(flags, fb.CFA_PROCESSING_FLAG or CFA_G2) end
        d.update_region.left, d.update_region.top = px, py
        d.update_region.width, d.update_region.height = pw, ph
        d.waveform_mode = wfm
        d.update_mode = full and 1 or 0
        local marker = fb:_get_next_marker()
        d.update_marker = marker
        d.flags = flags
        d.dither_mode = dmode or 0
        if C.ioctl(fb.fd, C.HWTCON_SEND_UPDATE, d) == -1 then
            self.errors = (self.errors or 0) + 1
            if self.errors <= 5 then logger.warn("kt_youtube: HWTCON_SEND_UPDATE failed errno", ffi.errno()) end
            return nil
        end
        -- Like KOReader/Nickel on MTK: wait until the driver has *taken* this update (fast, ~ms) before we
        -- draw the next frame into the framebuffer, so a band can't pick up half of the following frame.
        if fb.mech_wait_update_submission then pcall(fb.mech_wait_update_submission, fb, marker) end
        return marker
    end
    -- Generic KOReader path (other e-readers, desktop emulator)
    if wfm == W.A2 then Screen:refreshA2(x, y, w, h)
    elseif wfm == W.DU then Screen:refreshFast(x, y, w, h, true)
    elseif wfm == W.GCC16 or wfm == W.GC16 then Screen:refreshFull(x, y, w, h, true)
    else Screen:refreshPartial(x, y, w, h, true) end
    return nil
end

-- rough waveform durations (s): used to skip a tile whose previous update is surely still running,
-- instead of blocking the whole frame on it
local WFM_TIME = { [W.A2] = 0.13, [W.DU] = 0.27 }
local function wfmTime(wfm) return WFM_TIME[wfm] or 0.47 end

function Engine:waitMarker(m)
    if self.mtk and m then pcall(Screen.mech_wait_update_complete, Screen, m) end
end

-- wait for every outstanding update (pause / layout changes)
function Engine:waitIdle()
    local t0 = now()
    for k, m in pairs(self.markers) do self:waitMarker(m); self.markers[k] = nil end
    for _, r in ipairs(self.regions or {}) do r.busy_until = 0 end
    return now() - t0
end

---------------------------------------------------------------------------------------------------
-- fast frame decoder
--   * one TurboJPEG handle for the whole session (ffi/jpeg creates + destroys one per image)
--   * TJPARAM_FASTDCT + TJPARAM_FASTUPSAMPLE: the integer IDCT and nearest chroma upsampling are the
--     cheapest paths on the A53 NEON code; the difference is invisible after e-ink dithering
--   * colour frames decode straight into a 32-bit buffer in the framebuffer's own byte order
--     (BGRX on Kobo's 32bpp BGR framebuffer), so presenting a region is a plain row copy instead of a
--     per-pixel RGB24 -> RGB32 conversion; grey frames decode to 8-bit luma (no chroma work at all)
--   * frame buffers are recycled (two per size: current + previous) instead of malloc/free per frame
---------------------------------------------------------------------------------------------------
local BB = require("ffi/blitbuffer")
local tj, tjInit
do
    local ok = pcall(function()
        require("ffi/jpeg") -- cdefs (ffi/turbojpeg_h)
        tj = ffi.loadlib("turbojpeg", "0.5.0", "turbojpeg", "0.4.0", "turbojpeg", "0.3.0", "turbojpeg")
        tjInit = (pcall(function() return tj.tj3Init ~= nil end) and tj.tj3Init)
            or function(t) return tj.tj3InitVersion(t, tj.TURBOJPEG_VERSION_NUMBER) end
    end)
    if not ok then tj = nil end
end

local Dec = {}
Dec.__index = Dec
function E.newDecoder()
    return setmetatable({ pool = {} }, Dec)
end

function Dec:handle()
    if self.h == nil and tj then
        local h = tjInit(tj.TJINIT_DECOMPRESS)
        if h ~= nil then
            pcall(function()
                tj.tj3Set(h, tj.TJPARAM_FASTDCT, 1)
                tj.tj3Set(h, tj.TJPARAM_FASTUPSAMPLE, 1)
            end)
            self.h = h
        else
            self.h = false
        end
    end
    return self.h or nil
end

-- a recycled buffer of this size/type that isn't `keep` (the previous frame, still needed for diffs)
function Dec:buffer(w, h, bbtype, keep)
    local key = w .. "x" .. h .. ":" .. bbtype
    local list = self.pool[key]
    if not list then
        -- size changed: free everything else that isn't the kept frame
        for k, l in pairs(self.pool) do
            for _, b in ipairs(l) do if b ~= keep then b:free() end end
            self.pool[k] = nil
        end
        list = {}
        self.pool[key] = list
    end
    for _, b in ipairs(list) do
        if b ~= keep then return b end
    end
    local b = BB.new(w, h, bbtype)
    list[#list + 1] = b
    return b
end

-- Is `b` owned by the pool? (then callers must not free it)
function Dec:owns(b)
    for _, l in pairs(self.pool) do for _, x in ipairs(l) do if x == b then return true end end end
    return false
end

-- data: JPEG bytes. Returns a BlitBuffer (owned by the decoder; valid until the frame after next).
function Dec:decode(data, color, keep)
    local h = self:handle()
    if not h then
        return require("ffi/jpeg").openDocumentFromMem(data, color), false
    end
    local src = ffi.cast("unsigned char*", data)
    if tj.tj3DecompressHeader(h, src, #data) < 0 then error("JPEG header") end
    local w = tj.tj3Get(h, tj.TJPARAM_JPEGWIDTH)
    local ht = tj.tj3Get(h, tj.TJPARAM_JPEGHEIGHT)
    local bb, fmt
    if color then
        bb = self:buffer(w, ht, BB.TYPE_BBRGB32, keep)
        fmt = Screen.isBGRFrameBuffer and Screen:isBGRFrameBuffer() and tj.TJPF_BGRX or tj.TJPF_RGBX
    else
        bb = self:buffer(w, ht, BB.TYPE_BB8, keep)
        fmt = tj.TJPF_GRAY
    end
    if tj.tj3Decompress8(h, src, #data, ffi.cast("unsigned char*", bb.data), bb.stride, fmt) < 0 then
        error("JPEG decode")
    end
    return bb, true
end

function Dec:free()
    for k, l in pairs(self.pool) do
        for _, b in ipairs(l) do b:free() end
        self.pool[k] = nil
    end
    if self.h then tj.tj3Destroy(self.h) end
    self.h = nil
end

---------------------------------------------------------------------------------------------------
-- layout (16-px aligned bands / tiles)
---------------------------------------------------------------------------------------------------
local function edges(a, len, n)
    local e = { a }
    for i = 1, n - 1 do
        local v = a + math.floor(len * i / n / 16 + 0.5) * 16
        if v <= e[#e] then v = e[#e] + 16 end
        e[#e + 1] = v
    end
    e[#e + 1] = a + len
    return e
end

function Engine:layout(x, y, w, h, mode)
    local key = table.concat({ x, y, w, h, mode.key }, ",")
    if self.layout_key == key then return end
    self:waitIdle()
    self.layout_key = key
    self.regions = {}
    if mode.strat == "bands" then
        local ys = edges(y, h, mode.bands or 4)
        for i = 1, #ys - 1 do self.regions[i] = { x = x, y = ys[i], w = w, h = ys[i + 1] - ys[i] } end
    elseif mode.strat == "tiles" then
        local xs = edges(x, w, mode.cols or 4)
        local ys = edges(y, h, mode.rows or 4)
        for r = 1, #ys - 1 do
            for c = 1, #xs - 1 do
                self.regions[#self.regions + 1] = { x = xs[c], y = ys[r], w = xs[c + 1] - xs[c], h = ys[r + 1] - ys[r],
                    still = 0, need_hq = false }
            end
        end
    else
        self.regions[1] = { x = x, y = y, w = w, h = h }
    end
    self.band_i = 0
end

---------------------------------------------------------------------------------------------------
-- frame difference (sampled mean absolute luma difference, 0..255) between two decoded frames
---------------------------------------------------------------------------------------------------
local function lumaAt(p, off, bpp)
    if bpp == 1 then return p[off] end
    return (p[off] * 3 + p[off + 1] * 6 + p[off + 2]) / 10
end
local function bppOf(bb)
    local t = bb:getType()
    if t == 4 then return 3 end   -- TYPE_BBRGB24
    if t == 5 then return 4 end   -- TYPE_BBRGB32
    if t == 1 then return 1 end   -- TYPE_BB8
    return nil
end
local function tileDiff(a, b, ox, oy, rx, ry, rw, rh)
    -- (rx, ry) in screen coords; images start at (ox, oy)
    if not a or not b then return 255 end
    local bpp = bppOf(a)
    if not bpp or bppOf(b) ~= bpp or a:getWidth() ~= b:getWidth() or a:getHeight() ~= b:getHeight() then return 255 end
    local pa = ffi.cast("uint8_t *", a.data)
    local pb = ffi.cast("uint8_t *", b.data)
    local sa, sb = a.stride, b.stride
    local x0, y0 = math.max(0, rx - ox), math.max(0, ry - oy)
    local x1, y1 = math.min(a:getWidth(), rx - ox + rw) - 1, math.min(a:getHeight(), ry - oy + rh) - 1
    if x1 < x0 or y1 < y0 then return 0 end
    local sum, n = 0, 0
    for yy = y0, y1, 8 do
        local ra, rb = yy * sa, yy * sb
        for xx = x0, x1, 8 do
            local d = lumaAt(pa, ra + xx * bpp, bpp) - lumaAt(pb, rb + xx * bpp, bpp)
            sum = sum + (d < 0 and -d or d)
            n = n + 1
        end
    end
    return n > 0 and sum / n or 0
end

---------------------------------------------------------------------------------------------------
-- presenting a decoded frame
---------------------------------------------------------------------------------------------------
-- Is the panel ready for another frame in this mode?
function Engine:ready(mode)
    local iv = mode.interval or 0.3
    if mode.strat == "bands" then iv = iv / (mode.bands or 4) end
    return now() - self.last_present >= iv
end

local function blitRegion(img, ox, oy, r)
    local sx, sy = r.x - ox, r.y - oy
    local w = math.min(r.w, img:getWidth() - sx)
    local h = math.min(r.h, img:getHeight() - sy)
    if sx < 0 or sy < 0 or w <= 0 or h <= 0 then return false end
    Screen.bb:blitFrom(img, r.x, r.y, sx, sy, w, h)
    return true
end

-- img: decoded frame placed at (ox, oy); prev: the previously presented frame (or nil);
-- rect = video rectangle; opts.hq: force one full-quality update of everything.
function Engine:present(img, prev, ox, oy, x, y, w, h, mode, opts)
    opts = opts or {}
    self:layout(x, y, w, h, mode)
    local t = now()
    local hqw = (mode.color and E.hasColor()) and W.GLRC16 or W.GLR16
    -- fraction of the video rectangle driven with the fast waveform this time (ghosting accumulates
    -- with it; the app schedules its cleanup flash from the running total, like Modos Glider's auto-clear)
    self.changed = 0
    if opts.hq then
        -- a clean frame: nothing accumulates
        self:waitIdle()
        Screen.bb:blitFrom(img, ox, oy, 0, 0, math.min(img:getWidth(), x + w - ox), math.min(img:getHeight(), y + h - oy))
        self.markers.all = self:rawSubmit(x, y, w, h, hqw, true, mode.color, nil)
        for _, r in ipairs(self.regions) do r.still, r.need_hq = 0, false end
    elseif mode.strat == "whole" then
        self.changed = 1
        self:waitMarker(self.markers[1]); self.markers[1] = nil
        self:waitMarker(self.markers.all); self.markers.all = nil
        blitRegion(img, ox, oy, self.regions[1])
        self.markers[1] = self:rawSubmit(x, y, w, h, mode.wfm, mode.full, mode.cfa, mode.dither)
    elseif mode.strat == "bands" then
        self:waitMarker(self.markers.all); self.markers.all = nil
        self.band_i = self.band_i % #self.regions + 1
        local i = self.band_i
        local r = self.regions[i]
        self:waitMarker(self.markers[i]); self.markers[i] = nil
        blitRegion(img, ox, oy, r)
        self.markers[i] = self:rawSubmit(r.x, r.y, r.w, r.h, mode.wfm, mode.full, mode.cfa, mode.dither)
        self.changed = 1 / #self.regions
    else -- tiles
        self:waitMarker(self.markers.all); self.markers.all = nil
        local thresh = mode.thresh or 10
        local sent = 0
        local tnow = now()
        for i, r in ipairs(self.regions) do
            local d = tileDiff(img, prev, ox, oy, r.x, r.y, r.w, r.h)
            local busy = tnow < (r.busy_until or 0)
            if d > thresh or r.dirty then
                if busy then
                    -- previous update of this tile still running: don't stall every other tile on it;
                    -- remember it changed and send it on the next frame
                    r.dirty = true
                else
                    self:waitMarker(self.markers[i]); self.markers[i] = nil
                    blitRegion(img, ox, oy, r)
                    self.markers[i] = self:rawSubmit(r.x, r.y, r.w, r.h, mode.wfm, mode.full, mode.cfa, mode.dither)
                    r.busy_until = tnow + wfmTime(mode.wfm)
                    r.still, r.need_hq, r.dirty = 0, mode.still ~= nil, false
                    sent = sent + 1
                    if w > 0 and h > 0 then self.changed = self.changed + (r.w * r.h) / (w * h) end
                end
            else
                r.still = r.still + 1
                if r.need_hq and r.still >= 2 and not busy then
                    -- settled: one full-quality colour redraw of this tile with the current picture
                    self:waitMarker(self.markers[i]); self.markers[i] = nil
                    blitRegion(img, ox, oy, r)
                    local sw = mode.still
                    if (sw == W.GLRC16) and not E.hasColor() then sw = W.GLR16 end
                    self.markers[i] = self:rawSubmit(r.x, r.y, r.w, r.h, sw, true, true, nil)
                    r.busy_until = tnow + wfmTime(sw)
                    r.need_hq = false
                    sent = sent + 1
                end
            end
        end
        self.tiles_sent = sent
    end
    if self.last_present > 0 then
        local dt = t - self.last_present
        if dt < 5 then
            table.insert(self.times, dt)
            if #self.times > 16 then table.remove(self.times, 1) end
        end
    end
    self.last_present = t
    self.last_submit = t
    self.frames = self.frames + 1
end

-- updates per second (bands: band updates; whole/tiles: frames)
function Engine:fps()
    if #self.times == 0 then return 0 end
    local s = 0
    for _, v in ipairs(self.times) do s = s + v end
    return #self.times / s
end
function Engine:resetStats() self.times = {}; self.last_present = 0; self.last_submit = 0; self.layout_key = nil end

-- compatibility helper: one update of a rectangle in this mode (used for the paused still)
function Engine:submit(x, y, w, h, mode, opts)
    opts = opts or {}
    self:waitIdle()
    local hqw = (mode.color and E.hasColor()) and W.GLRC16 or W.GLR16
    if opts.hq then self.markers.all = self:rawSubmit(x, y, w, h, hqw, true, mode.color, nil)
    else self.markers.all = self:rawSubmit(x, y, w, h, mode.wfm, mode.full, mode.cfa, mode.dither) end
    self.last_present = now()
end

return E
