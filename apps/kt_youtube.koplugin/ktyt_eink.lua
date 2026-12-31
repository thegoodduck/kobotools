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
      strat = "tiles", cols = 6, rows = 4, wfm = W.A2, dither = DITHER_Y1, cfa = false, still = W.GLRC16,
      interval = 0.10, settle = 0.45, panel = true, css = FAST_CSS, jpeg = 64, color = true, thresh = 12,
      about = "Motion in 1-bit black & white (A2, fastest), settled parts come back in colour." },
    -- "Flow" = Modos Caster ideas on a rectangle-only controller: a fine 32-px block grid (2x the MTK
    -- driver's 16-px alignment unit; won the PC panel simulation), each block an
    -- independent update region diffed against what is ON THE PANEL (not the previous frame), changed
    -- blocks merged into rectangles and sent at once, busy blocks never waited on (re-sent the moment
    -- they are free = poor man's early cancellation), settled blocks redrawn in full colour (per-block
    -- hybrid greyscale).
    { key = "flow", name = "Flow (B&W motion, colour stills)", short = "Flow", group = "Flow",
      strat = "flow", block = 32, wfm = W.A2, dither = DITHER_Y1, cfa = false, still = W.GLRC16, settle = 0.8,
      interval = 0.04, css = FAST_CSS, jpeg = 62, color = true, thresh = 14, maxrects = 40,
      about = "Modos-style: 32-px blocks update independently the moment they change (A2), settle into colour." },
    { key = "flowcolor", name = "Flow colour", short = "Flow col", group = "Flow",
      strat = "flow", block = 32, wfm = W.DU, dither = DITHER_Y1, cfa = true, still = W.GLRC16, settle = 0.8,
      interval = 0.04, css = FAST_CSS, jpeg = 66, color = true, thresh = 12, maxrects = 40,
      about = "Modos-style blocks on dithered colour (DU), settled blocks redrawn in full colour." },
    { key = "flowgrey", name = "Flow greyscale", short = "Flow grey", group = "Flow",
      strat = "flow", block = 32, wfm = W.A2, dither = DITHER_Y1, cfa = false, still = W.GLR16, settle = 0.8,
      interval = 0.04, css = GREY_CSS, jpeg = 60, grey = true, thresh = 14, maxrects = 40,
      about = "Modos-style blocks: binary A2 while moving, 16 greys once still. Least ghosting of the fast modes." },
    { key = "fastcolor", name = "Fast colour", short = "Fast col", group = "Classic",
      strat = "whole", wfm = W.DU, dither = DITHER_Y1, cfa = true, interval = 0.25, css = FAST_CSS, jpeg = 68, color = true,
      about = "Whole picture, dithered colour on DU. ~3-4 fps." },
    -- A2 is a black/white waveform like DU, so with the CFA post-process on, each colour sub-pixel is
    -- still driven black/white independently: the same coarse dithered colour at A2's ~120 ms.
    -- Untested on the panel: if the driver skips CFA for A2 it shows plain B&W (then use Fast colour).
    { key = "turbocolor", name = "Turbo colour (A2, experimental)", short = "Turbo col", group = "Classic",
      strat = "whole", wfm = W.A2, dither = DITHER_Y1, cfa = true, interval = 0.12, css = FAST_CSS, jpeg = 62, color = true,
      about = "Whole picture, dithered colour on the fastest waveform (A2). ~6-8 fps, more ghosting." },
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

-- Native engine, Settings > "Dither on the Kobo's CPU" (nat_cpu_dither): ktvdec dithers the grey picture
-- itself (ordered dither with hysteresis, the mode's brightness / contrast folded in) and the panel gets it
-- with its own dither off. The format for a mode: "y8d" (2 levels) for the black & white modes on A2 / DU,
-- "y8d16" (16 levels) for the grey modes on GLR16; nil for the others (colour, and modes that redraw
-- settled parts with another waveform, which need the undithered grey).
function E.preDitherFmt(mode)
    if type(mode) ~= "table" or not mode.grey or mode.cfa or mode.still then return nil end
    if mode.wfm == W.A2 or mode.wfm == W.DU then return "y8d" end
    if mode.wfm == W.GLR16 then return "y8d16" end
    return nil
end
-- the same mode for frames that are already dithered: every update sent with the panel's dither off
-- (flags 0, dither_mode 0); one table per mode, made once
local PRE_MODES = setmetatable({}, { __mode = "k" })
function E.preDithered(mode)
    local m = PRE_MODES[mode]
    if not m then
        m = {}
        for k, v in pairs(mode) do m[k] = v end
        m.dither, m.predithered = nil, true
        PRE_MODES[mode] = m
    end
    return m
end

local function isMTK()
    return Device.isMTK and Device:isMTK() and Screen.fd and Screen.mech_wait_update_complete ~= nil and true or false
end
E.isMTK = isMTK
function E.hasColor()
    return Screen.isColorEnabled and Screen:isColorEnabled() or false
end
local function now() return ffiutil.getTimestamp() end
E.now = now

---------------------------------------------------------------------------------------------------
-- Opt-in experiments (round 38). Every one is off by default; with the defaults every update, every
-- framebuffer byte and every wait is exactly what it was before (einkx_test.lua proves it). The app sets
-- these from its settings with E.configure(get); each can be A/B-tested on the device with the latency
-- log below.
--   lat_log    "off" | "on" | "probe": per-update latency log (queue -> submit -> taken -> done) in a
--              ring buffer, summarised by Engine:latText(). "probe" also waits for every 25th update to
--              finish, which gives exact waveform durations but stalls that one frame.
--   a2_prep    true: an A2 update of a region whose panel content is a settled 16-level picture (GLRC16,
--              GLR16, GC16, a flash) goes out as DU instead (A2 is defined only from black/white;
--              PineNote's prepare_prev_before_a2). (Since round 39 settled Flow blocks are never bridged
--              into a fast rectangle in any case; that turned them back to 1-bit and re-settled them.)
--   sw_dither  "off" | "bluenoise" | "bayer": for the dithered 1-bit (Y8->Y1) updates, threshold the
--              picture in software against a fixed mask (blue noise or 8x8 Bayer, fixed to the glass) and
--              ask the hardware for quantise-only (0x300) instead of its own Floyd-Steinberg / Bayer.
--              sw_dither_scope "color" (default: only CFA colour updates) | "all" (also the B&W modes,
--              on luma). sw_dither_kind "threshold" (default: each channel becomes 0 or 255, robust to
--              the CFA gain and to what "Q" does exactly) | "offset" (add the mask to the picture and
--              let "Q" threshold, as in the research note; sw_dither_amp scales it).
--              The framebuffer is restored right after the driver has taken the update, so a later
--              flash, paused still or repaint never shows the pattern.
--   flow_bbox  0 (off) or a share of blocks, e.g. 0.85: when at least that share of a Flow frame's
--              blocks changed and none is busy, send their bounding box as one rectangle.
-- Not done here: switching the kernel's global CFA pass off (HWTCON_SET_CFA_MODE 0 / sysfs cfa_mode) during
-- the grey modes. It is a global panel state that outlives this process: a crash, a kill or a suspend
-- between "off" and "restore" would leave Nickel without colour, and nothing in this file runs on those
-- paths. It needs a reset in launcher/claude-apps-kbmenu.sh (after KOReader exits, before Nickel) plus the
-- set/restore in the player's open/close; see the round 38 report.
---------------------------------------------------------------------------------------------------
E.lat_log = "off"
E.a2_prep = false
E.sw_dither = "off"
E.sw_dither_scope = "color"
E.sw_dither_kind = "threshold"
E.sw_dither_amp = 1.0
E.flow_bbox = 0
-- Flow rectangle merge (round 39): "cost" (default) or "legacy" (round 38, for A/B tests); the cost model's
-- fixed overhead of one update, in 32-px blocks (a tunable estimate until the latency log measures it)
E.flow_merge = "cost"
E.FLOW_RECT_COST = 4
E.flow_rect_cost = E.FLOW_RECT_COST
-- opt-in (0 = off): a block idle for flow_settle_early x the settle time may join a neighbour's settle
-- redraw early (fewer, larger settle updates; a little more settle area)
E.flow_settle_early = 0
-- the experiments that are on, for the Playback report ("" when all are off)
function E.activeOptions()
    local t = {}
    if E.sw_dither ~= "off" then
        t[#t + 1] = "dither " .. E.sw_dither .. (E.sw_dither_kind == "offset" and string.format(" offset %.2f", E.sw_dither_amp) or "")
            .. (E.sw_dither_scope == "all" and " (all modes)" or "")
    end
    if E.a2_prep then t[#t + 1] = "DU before A2" end
    if E.flow_bbox > 0 then t[#t + 1] = string.format("one rectangle at %d%%", math.floor(E.flow_bbox * 100 + 0.5)) end
    if E.flow_merge == "legacy" then t[#t + 1] = "round-38 Flow merge" end
    if E.flow_rect_cost ~= E.FLOW_RECT_COST then t[#t + 1] = string.format("Flow update cost %g", E.flow_rect_cost) end
    if E.flow_settle_early > 0 then t[#t + 1] = string.format("early settle %d%%", math.floor(E.flow_settle_early * 100 + 0.5)) end
    if E.lat_log ~= "off" then t[#t + 1] = "latency log" .. (E.lat_log == "probe" and " (probe)" or "") end
    return table.concat(t, ", ")
end
-- get(key, default) -> value, e.g. function(k, d) return store:get(k, d) end. Unknown values fall back
-- to the defaults.
function E.configure(get)
    local function pick(k, d, ok) local v = get(k, d); if ok[v] then return v end return d end
    E.lat_log = pick("lat_log", "off", { off = true, on = true, probe = true })
    E.a2_prep = get("a2_prep", false) == true
    E.sw_dither = pick("sw_dither", "off", { off = true, bluenoise = true, bayer = true })
    E.sw_dither_scope = pick("sw_dither_scope", "color", { color = true, all = true })
    E.sw_dither_kind = pick("sw_dither_kind", "threshold", { threshold = true, offset = true })
    local amp = tonumber(get("sw_dither_amp", 1.0)) or 1.0
    E.sw_dither_amp = math.max(0, math.min(1, amp))
    local fb = tonumber(get("flow_bbox", 0)) or 0
    E.flow_bbox = (fb > 0 and fb <= 1) and fb or 0
    E.flow_merge = pick("flow_merge", "cost", { cost = true, legacy = true })
    local rc = tonumber(get("flow_rect_cost", E.FLOW_RECT_COST)) or E.FLOW_RECT_COST
    E.flow_rect_cost = (rc >= 0 and rc <= 64) and rc or E.FLOW_RECT_COST
    local se = tonumber(get("flow_settle_early", 0)) or 0
    E.flow_settle_early = (se > 0 and se < 1) and se or 0
end

---------------------------------------------------------------------------------------------------
-- dither masks: 64x64, levels 0..63, indexed [y % 64][x % 64] in physical framebuffer pixels
---------------------------------------------------------------------------------------------------
-- Blue noise: void-and-cluster (Ulichney; Gaussian sigma 1.5, 10 % initial points), ranks / 64.
-- einkx_test.lua regenerates it and checks every value.
local BLUE64 = {
    "Zk/Hg3sdnaJWyhaoTI6PGYLth9YwfWPpAU0E+J07LeRqYFdLmsfNvlQBd+GQtDSz",
    "AfS0EYRM2wPlH8Pv+dXiu+eBPmGM9mze4lQhtVClXtAk8Qs5ayA9UJ6xLXgk5cm8",
    "q2Knwj9CiF/e1XCjLn3CzSo6zb3tBbGwXF7bM5fqG/zVJxhVGQjrdpYit2DqNIwO",
    "Fa8VcJypXtUqMn4U1ERrMbGWKpTiO6SjNqxHovP3TgNco3Bn/2YI3D/HPm6Ua1gU",
    "ujPrB4Te5KzBbwHftb9fl71gwD/Xr0oI/dT3YAcxKm5tGZOuKduOwTg0WcKu/Co7",
    "d0HymNuGPcj7Si+PoIyVAKsRkOyIcDVu1CmhO+kEa1CRj6f0SlF9maMo8BzhQkXK",
    "B4Xf/Zi8o2EuL0WC6YN5wnYE6cm4h9NgZQ7JzrS6sVf+xJWqC4WfB5xEseTpF3xS",
    "mNqSE0VBxSYfnGrezlFiQd+yUrCSLwl6GrcvWGdMzHqNbmF9boyRqJiYO2I6ZNq7",
    "ZwI5kKsgMk/O3b8KTucq2DMhI5Z1qXATxM4Bj8phQl2AT2uPiHM8c1S+lvWjudHg",
    "E9havP7b1HrAVuQj3B/JVxpYvlMfG8d2nhSoZJxC/Xd7rfJ5Y1tkFXtGcD8PA+U1",
    "QsVA3oGTuZ6gyEoHXnOZ6kP8ER+xkQuIYD+yP4Ub0FvLWEkwTAaPxnM5rLgzowLn",
    "bI1NeXi9CmRKl+c6xf1uGdA2fsaBV4oN6csGejuNqiPny+ZMn/f2D9fRk2UbIYi5",
    "xoj/uJyqO3c1XMTsKSDipTwnVI0nKbDizRlN6AnI5V9HhQq3FjLqTavAYwE7k2PC",
    "8TZDR4EWeIrDt3fAk9W2J+ZM5jP3s9wUrJ3awT8ZfCua1BeV0uX7Hl1K/nOsSGvg",
    "LG0rgam8xk/PiHo0ZuNcsPyCcvFXfRHd7BWoEgzPw3SkNt7IOcBxgOrdThH0d+mX",
    "4clN6tLRAZTza8RK6Gn5Efk7pS/kCozMmhx/NsGXmKqF4Ynhs8nR3W6Fv4apLUAs",
    "Rx+BVHyiq5LnCvXrgTxhS0HVKezN4V8ZuSGdV3k+Db7exRC1TFiKtCjMoQB7jv2f",
    "pEXip2Y7dHwe4OkG3aCL/Zq4wAnZtKiD3K6lyKdOt0VMjJ/dL4Y+c0Y9e1XxPHZJ",
    "hOu0RfCOU2kVFc9wNo7ktDObjR8HdxQqXfsQAZq5ShA8unZwqlyPIoSwGlKic8m5",
    "V8bHM/wntDN+otUAe0QVdzn9F1Vh5B1m+Ezb9vFjIypYGT6OHVArg5DcOs+DtTEx",
    "rBm5qajI8agzRJi2YIsB5ISfLrxOoTbIOUiLmS1X/cP3ezCi3e7ZzLi7zUZ4N0dL",
    "i2TgDS0WPnvGZ7vOn+gxYjv3XkcE/uj5yq6H2fNoDuKksMpZuRnFTtWnAfpIjo/R",
    "FXyOu3Fg5AT4kCd4ESlM8PFoC5J0ZLEWeBasWC7xgU7BW+S6J0M/k3HvL2QxWBat",
    "6mJ+bnLrydpM0qLWra4Eeqa9SesUmg8vRnN/vkJaP1odxHmdDhraBePb+kF6g3Jy",
    "NcrEiU9YOI9XfS/iyItVx2KizM8A3PrJ04hERc0rFjM4Qh2OwV5Soy5rSYscOqTe",
    "ASx6PzBl4viDxHnAQ9hOlATtGnajvFYkDbUypO8U5ZHqbEtX+jH1KWGhCyK9Cvi+",
    "0kXeJqfREboQ7sa1eoD3Y/d4WxRJ+d1T6sK7eHiCmv/Vy8KoAcOug+nN7dmU0ZHp",
    "L5Fu3a7szVK3dMU6JWbvHqLkC7fqVMpgOmZAt3YxQKgBPkdT0r7lCbvU1HtNk4PW",
    "saRlDUINi/rBjwEhys7Qh0RvbO0E4uB9Hw2iTMn9es2n6tE5MVFYR1JjqY5fErd7",
    "iIz/hwn1dGS1X5pSNEjK5DX8mJoYjRczXSE/czJVCXOGZUgwle4xp8EcQAwS/JxC",
    "2eqLYP8BWvmgNHa/1nUuapgF2Uw/I2mLsepOlFt3j7viyI+RDsIhNWt2+jLcoYlT",
    "FvVA2tbkO5J9szlBfY9C3LxPrdAPfWD8i2JyV7gRpJbR3pM1Z9T0BfmKUys3FzN9",
    "ZM7ofFKrzeZCVdQtJxOleW+jI7is5owOUB7brDZNzF+lBeWmuLcl6RzaDgHQ7Whs",
    "ycjRw+V3DRun3L8X4qG1RsE0YR1FTKd0atRjMxn6dvWMt6HhA2qFYrH5o8YleBnI",
    "/C3IZlNho+MhGwgEjTah7JmcvLmat8lG+mF0e+IVAqg0Sbx/TfPw9NevRMqyLv2S",
    "mWrP0B6bIXx4aQo0N9xApN5TB+ezOBXrMf5XCTth4QI9DoOJs5XJi2BWk1DT+aNe",
    "wKh8dpvR0jAUr/BbsIeVuZf2kqFV5h1SyIQu3mOyalwXf4jZlEyoTaq+Jc5iGs4E",
    "7QuFULiEr6OfJiW3Rm4Q+DyIPYxKobGk6bpgGc8DL7EqMuF0Q9bC6zGgwPtWoRjY",
    "o2alx3Y/Lbn07uLwdC0JinTs8i6Su/PsBU9M1WofsUd2R8VeqIgsLQmU3CeK8AzI",
    "dBM+RDoeTyHXDSlH8hWraM3bDMcBkIV4gvFluQI4O0nHblA6N3Ulxe8JZq6wYgtU",
    "kwgWrJ5kCs4hqc5YpNvE6wGg0ov3fxanMc0ZC/xkZBh/tJxoZuF/YAqyjSGlP3L9",
    "P6I0jbzP8WJQ+MxA1U/dRkX+PUHXL6E1H8QqidUFu6SNX4gTDjzRK4bEN1d/DbqF",
    "ZpT4AtVGvcmzDtjRfHlK2DoKyl8rRphTtlWJ1N4pLdyqDcP19McphtUn7tKUymS0",
    "uDlOeL+hpM6gVaJ9rzZqxV6tcAgybC+NeyA6sEZi9WHl7yGkrW7G1O+IfXp4gJ7f",
    "M/bv6mQX3BTI7o2cEO5BfNaET2NG4lvZG9iYQmyRCv2QhVuKeBwUeCkzQBkFZvAW",
    "izJVErzFdysjvENlvXjT9mwi/pYjSJV2rRKwf+I4fmKbAo+Z5lP4oyWb5u2R9Nq3",
    "GodyiZJ7nOa3QY0T7J0rLG4PJev8rzgBmc1pFVbsNU+t3OHSzFtYHMsFnMWezlcQ",
    "Y8RC9SvgV+DKe/hApdFZ3eWt1FUCMc9P4HW7OvjD1oEjXwfqiMc/i07Sh/HrCK7t",
    "1Kl1pN4AMqiwoHsyPk+vRoBjZ7m2XoGwZthDm2K8YxdRJ8D2W6nCQXeBwY1jawUE",
    "cuWfGbks1Y6S1WMa5VDhNy+LrOgJu5TkL/QzZSqgQH71rlbPHvT1pvK3mQL8S3in",
    "PA5Mx+WIePGcCl9gIun2IagTxD0cQhF0dBpfI7AVukNZBTyq9bKgG9kaGqfFpNH/",
    "qyjTrDQw8nzs6QwD0ObS8qE5nY8pA9rX6vV4scm1/Fpwf7LhBkt5ZOUx8Wu5b0fV",
    "Ka7Hd2ohCaLiIapUj7sAlW1JRjMUyaMnQIkNEyPJZhS5HnW4Q2UDmsEgL0AUmDv4",
    "FgOzlYN5Tu/V1fL3YGexMiub/E2tHj2Cgzb+Xj8eyC2YPzEuapM+cz5oQdkO+YRk",
    "9pXuB8IxeGPqAu9FrQ/V2GPgwoZfQ+Vu7SrBvTGrUtKlsb/KgHxiRKWC/q3IypMt",
    "TD2LUgrWm1h4YRkczhJnc6pCTL7BwpKaGoL2fn4Mj6f9AiSnz6WA4elwYGTbhB2a",
    "xid/n0PC8LaFnyOCW3uBSwY90lV0bFl4fW9ZIQzBaPGVyN4XEQkvpH7Oiz6sN9eI",
    "7OsGZJ6cpSt9Ke6tmMZ8kHhKdGrOh6SyNwElu8Xpxm3cpIufq8dNZzUtKeCmXzSn",
    "XA5QjuUwiD0Vj1HU9GfsO1qQv4Z9KsXAri4PdEhS/EuR2Z+CUJ2F/hBb9pRwHjEu",
    "hzbo4DgH3PdrBRpahzS5XD6VkASmE2f/JbTyKs2IeYLhDlQhzulTsLm2GV3L7b2N",
    "IStLWzO+Xm6Lxc6LwAoIjdxF/gzucMpQm7Cn6ZlNt5o9xKs5MYBe5XvPitYgrUp+",
    "m1iF9laqKvEY+mFrQ/b3vNnarOJX8UyE1WvgSA9V0CPUc3XGd9pzOD9b0C8F0PBa",
    "VD5dQwAh0RekOU1fYkLVC8SH3d5kCshajOH4MxqGiamvCOpjxRJkbqUImNcnKjv4",
    "rNvXpK7UF8r4AtJ5Dytpf1kyUEpQ1I5L9tdpXjcQw4I6gy+TD3W6F1g4rTw2W9eJ",
}
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local masks = {}
-- level 0..63 per pixel (uint8 [64*64]); "bluenoise" or "bayer"
local function maskLevels(kind)
    local key = "lv_" .. kind
    if masks[key] then return masks[key] end
    local L = ffi.new("uint8_t[4096]")
    if kind == "bayer" then
        local b = { [0] = { [0] = 0 } }
        local n = 1
        while n < 8 do -- recursive Bayer: M2n = [4M, 4M+2; 4M+3, 4M+1]
            local nb = {}
            for y = 0, 2 * n - 1 do
                nb[y] = {}
                for x = 0, 2 * n - 1 do
                    local q = (y >= n and 2 or 0) + (x >= n and 1 or 0)
                    nb[y][x] = 4 * b[y % n][x % n] + ({ [0] = 0, 2, 3, 1 })[q]
                end
            end
            b, n = nb, n * 2
        end
        for y = 0, 63 do for x = 0, 63 do L[y * 64 + x] = b[y % 8][x % 8] end end
    else
        for y = 0, 63 do
            local row = BLUE64[y + 1]
            for x = 0, 63 do L[y * 64 + x] = B64:find(row:sub(x + 1, x + 1), 1, true) - 1 end
        end
    end
    masks[key] = L
    return L
end
E._maskLevels = maskLevels

-- per-pixel words for the threshold loop: t7 * 0x010101 with t7 = 2 * level + 1 (1..127), so that a
-- channel c is "on" exactly when (c >> 1) >= t7 (0 -> always off, 255 -> always on), and the offsets for
-- the "offset" kind: round(amp * (128 - threshold)), threshold = (2 * level + 1) * 2 on the 0..255 scale
local function maskWords(kind)
    local key = "w_" .. kind
    if masks[key] then return masks[key] end
    local L = maskLevels(kind)
    local T = ffi.new("int32_t[4096]")
    for i = 0, 4095 do T[i] = (2 * L[i] + 1) * 0x010101 end
    masks[key] = T
    return T
end
local function maskOffsets(kind, amp)
    local key = "o_" .. kind .. "_" .. amp
    if masks[key] then return masks[key] end
    local L = maskLevels(kind)
    local O = ffi.new("int32_t[4096]")
    for i = 0, 4095 do O[i] = math.floor(amp * (128 - (2 * L[i] + 1) * 2) + 0.5) + 256 end
    masks[key] = O
    return O
end
local CL768 = ffi.new("uint8_t[768]") -- clamp: CL768[v + 256] for v in -256..511
for i = 0, 767 do local v = i - 256; CL768[i] = v < 0 and 0 or (v > 255 and 255 or v) end

-- Dither the 32-bit pixels of rectangle (x0, y0, w, h) of a buffer in place (base: uint8_t*, stride in
-- bytes; x0/y0 = physical coordinates, which also index the mask, so the pattern is fixed to the glass).
-- luma = true: one threshold on Rec.709 luma (rs/bs: bit offsets of red/blue), written to all three
-- channels (the B&W modes); else every channel on its own. The 4th byte is kept.
--   kind "threshold": channels become 0 / 255. kind "offset": channels + mask offset, clamped.
-- mx, my: mask coordinates of the rectangle's corner when they differ from (x0, y0) (a copied-out block).
function E.ditherRect(base, stride, x0, y0, w, h, mask, kind, amp, luma, rs, bs, mx, my)
    local band, bor, rshift = bit.band, bit.bor, bit.rshift
    mx, my = mx or x0, my or y0
    if kind == "offset" then
        local O = maskOffsets(mask, amp or 1)
        for y = 0, h - 1 do
            local r32 = ffi.cast("uint32_t *", base + (y0 + y) * stride + x0 * 4)
            local mrow = O + band(my + y, 63) * 64
            for x = 0, w - 1 do
                local v = r32[x]
                local o = mrow[band(mx + x, 63)]
                r32[x] = bor(band(v, 0xFF000000), CL768[band(v, 255) + o], bit.lshift(CL768[band(rshift(v, 8), 255) + o], 8),
                    bit.lshift(CL768[band(rshift(v, 16), 255) + o], 16))
            end
        end
        return
    end
    local T = maskWords(mask)
    if luma then
        rs, bs = rs or 16, bs or 0
        for y = 0, h - 1 do
            local r32 = ffi.cast("uint32_t *", base + (y0 + y) * stride + x0 * 4)
            local mrow = T + band(my + y, 63) * 64
            for x = 0, w - 1 do
                local v = r32[x]
                -- luma (0..255) >> 1 against t7, as a sign: (t7 - 1 - l7) < 0 <=> l7 >= t7
                local l7 = rshift(54 * band(rshift(v, rs), 255) + 183 * band(rshift(v, 8), 255) + 19 * band(rshift(v, bs), 255), 9)
                local on = band(bit.arshift(band(mrow[band(mx + x, 63)], 255) - 1 - l7, 31), 0xFFFFFF)
                r32[x] = bor(band(v, 0xFF000000), on)
            end
        end
        return
    end
    for y = 0, h - 1 do
        local r32 = ffi.cast("uint32_t *", base + (y0 + y) * stride + x0 * 4)
        local mrow = T + band(my + y, 63) * 64
        for x = 0, w - 1 do
            local v = r32[x]
            -- per byte: ((c >> 1) | 0x80) - t7 keeps bit 7 exactly when c >> 1 >= t7 (t7 in 1..127: no
            -- borrow into the next byte); bit 7 -> 0xFF
            local r = band(bor(band(rshift(v, 1), 0x7F7F7F), 0x808080) - mrow[band(mx + x, 63)], 0x808080)
            r32[x] = bor(band(v, 0xFF000000), rshift(r, 7) * 255)
        end
    end
end

---------------------------------------------------------------------------------------------------
-- latency log: a ring of the last LAT_N updates
---------------------------------------------------------------------------------------------------
local LAT_N = 1024
pcall(ffi.cdef, [[
typedef struct { double tq, ts, te, tsub, tdone; int32_t wfm, area, flags, dmode, bits; } kt_lat_rec;
]])
-- bits: 1 = taken time is exact (the submission wait blocked), 2 = done time is exact (the completion wait
-- blocked; else it is an upper bound), 4 = probe (we waited for completion right away), 8 = full update
local WNAME = { [W.DU] = "DU", [W.GC16] = "GC16", [W.GL16] = "GL16", [W.GLR16] = "GLR16", [W.A2] = "A2",
    [W.GCC16] = "GCC16", [W.GLRC16] = "GLRC16", [W.AUTO] = "AUTO" }
E.WNAME = WNAME

local Engine = {}
Engine.__index = Engine

function E.new()
    local e = setmetatable({ markers = {}, last_marker = nil, last_submit = 0, last_present = 0, times = {},
        frames = 0, mtk = isMTK(), band_i = 0, tiles = nil, layout_key = nil, unsent = {} }, Engine)
    if e.mtk then
        local ok, data = pcall(ffi.new, "struct hwtcon_update_data")
        if ok then e.data = data else e.mtk = false end
    end
    return e
end

---------------------------------------------------------------------------------------------------
-- latency log (E.lat_log ~= "off")
---------------------------------------------------------------------------------------------------
function Engine:latReset()
    self.lat = self.lat or ffi.new("kt_lat_rec[?]", LAT_N)
    self.lat_n, self.lat_frames, self.lat_slot, self.lat_mk = 0, 0, {}, {}
end

-- one record per update; returns its slot
function Engine:latBegin(wfm, area, flags, dmode, full)
    if not self.lat then local f = self.lat_frames; self:latReset(); self.lat_frames = f or 0 end
    local k = self.lat_n % LAT_N
    local r = self.lat[k]
    local om = self.lat_mk[k] -- the marker of the record this one overwrites: forget it
    if om and self.lat_slot[om] == k then self.lat_slot[om] = nil end
    self.lat_mk[k] = nil
    r.tq = self.lat_tq or now()
    r.ts, r.te, r.tsub, r.tdone = now(), 0, 0, 0
    r.wfm, r.area, r.flags, r.dmode, r.bits = wfm, area, flags, dmode or 0, full and 8 or 0
    self.lat_n = self.lat_n + 1
    return k
end

local function median(t, q)
    if #t == 0 then return nil end
    table.sort(t)
    return t[math.max(1, math.min(#t, math.floor(#t * (q or 0.5) + 0.5)))]
end

-- per waveform: n, area (median px), ioctl ms, queue ms (present() start -> ioctl), taken ms (ioctl ->
-- the driver took it; "<=" when only an upper bound is known), done ms (median and p90 of the exact ones)
function Engine:latStats()
    local n = math.min(self.lat_n or 0, LAT_N)
    if n == 0 then return nil end
    local by, order = {}, {}
    for k = 0, n - 1 do
        local r = self.lat[k]
        local key = (WNAME[r.wfm] or tostring(r.wfm)) .. (bit.band(r.dmode, 0xFF00) == 0x300 and ("/" .. ({ [0] = "Q", "B", "S" })[bit.band(r.dmode, 0xFF)] or "?") or "")
        local s = by[key]
        if not s then s = { key = key, n = 0, area = {}, ioctl = {}, queue = {}, sub = {}, sub_x = 0, done = {}, done_ub = {} }; by[key] = s; order[#order + 1] = s end
        s.n = s.n + 1
        s.area[#s.area + 1] = r.area
        if r.te > 0 then s.ioctl[#s.ioctl + 1] = (r.te - r.ts) * 1000 end
        s.queue[#s.queue + 1] = (r.ts - r.tq) * 1000
        if r.tsub > 0 then
            s.sub[#s.sub + 1] = (r.tsub - r.te) * 1000
            if bit.band(r.bits, 1) ~= 0 then s.sub_x = s.sub_x + 1 end
        end
        if r.tdone > 0 then
            if bit.band(r.bits, 2) ~= 0 then s.done[#s.done + 1] = (r.tdone - r.ts) * 1000
            else s.done_ub[#s.done_ub + 1] = (r.tdone - r.ts) * 1000 end
        end
    end
    table.sort(order, function(a, b) return a.n > b.n end)
    local out = { updates = n, frames = self.lat_frames or 0, waveforms = {} }
    for _, s in ipairs(order) do
        out.waveforms[#out.waveforms + 1] = { wfm = s.key, n = s.n, area = median(s.area), ioctl = median(s.ioctl),
            queue = median(s.queue), taken = median(s.sub), taken_exact = s.sub_x,
            done = median(s.done), done90 = median(s.done, 0.9), done_n = #s.done, done_ub = median(s.done_ub) }
    end
    return out
end

-- a few short lines for the Playback report
function Engine:latText()
    local st = self:latStats()
    if not st then return nil end
    local lines = { string.format("updates %d (%.1f per frame)", st.updates, st.frames > 0 and st.updates / st.frames or 0) }
    local function ms(v) return v and string.format("%.1f", v) or "–" end
    for _, w in ipairs(st.waveforms) do
        local done = w.done and string.format("done %s ms (p90 %s, %d exact)", ms(w.done), ms(w.done90), w.done_n)
            or (w.done_ub and ("done ≤" .. ms(w.done_ub) .. " ms") or "done ?")
        lines[#lines + 1] = string.format("%s ×%d: %.0f kpx, ioctl %s ms, queue %s ms, taken %s%s ms, %s",
            w.wfm, w.n, (w.area or 0) / 1000, ms(w.ioctl), ms(w.queue), w.taken_exact > 0 and "" or "≤", ms(w.taken), done)
    end
    return table.concat(lines, "\n")
end

-- the ring as CSV (times in ms since the first record); returns true on success
function Engine:latCSV(path)
    local n = math.min(self.lat_n or 0, LAT_N)
    if n == 0 then return false end
    local f = io.open(path, "w")
    if not f then return false end
    local first = self.lat_n > LAT_N and self.lat_n % LAT_N or 0
    local t0 = self.lat[first].tq
    local function rel(v) return v > 0 and string.format("%.2f", (v - t0) * 1000) or "" end
    f:write("i,wfm,area,flags,dither,full,queue_ms,submit_ms,ioctl_end_ms,taken_ms,taken_exact,done_ms,done_exact,probe\n")
    for j = 0, n - 1 do
        local r = self.lat[(first + j) % LAT_N]
        f:write(string.format("%d,%s,%d,0x%x,0x%x,%d,%s,%s,%s,%s,%d,%s,%d,%d\n", j, WNAME[r.wfm] or tostring(r.wfm), r.area, r.flags, r.dmode,
            bit.band(r.bits, 8) ~= 0 and 1 or 0, rel(r.tq), rel(r.ts), rel(r.te), rel(r.tsub), bit.band(r.bits, 1) ~= 0 and 1 or 0,
            rel(r.tdone), bit.band(r.bits, 2) ~= 0 and 1 or 0, bit.band(r.bits, 4) ~= 0 and 1 or 0))
    end
    f:close()
    return true
end

---------------------------------------------------------------------------------------------------
-- software dither of the framebuffer, undone once the driver has taken the update
---------------------------------------------------------------------------------------------------
-- (px, py, pw, ph): physical rectangle of `bb` (the full framebuffer). Returns true when dithered.
function Engine:swDither(bb, px, py, pw, ph, cfa)
    if bb:getType() ~= require("ffi/blitbuffer").TYPE_BBRGB32 then return false end
    local stride = tonumber(bb.stride)
    local base = ffi.cast("uint8_t *", bb.data)
    local rowb = pw * 4
    local saved = self.sw_saved or {}
    self.sw_saved = saved
    local used = 0
    for _, s in ipairs(saved) do used = used + s[4] * s[3] * 4 end
    local need = used + rowb * ph
    if not self.sw_buf or self.sw_cap < need then
        local nb = ffi.new("uint8_t[?]", need)
        if self.sw_buf and used > 0 then ffi.copy(nb, self.sw_buf, used) end
        self.sw_buf, self.sw_cap = nb, need
    end
    local dst = self.sw_buf + used
    for j = 0, ph - 1 do ffi.copy(dst + j * rowb, base + (py + j) * stride + px * 4, rowb) end
    saved[#saved + 1] = { px, py, pw, ph, used, bb }
    local bgr = Screen.isBGRFrameBuffer and Screen:isBGRFrameBuffer()
    E.ditherRect(base, stride, px, py, pw, ph, E.sw_dither, E.sw_dither_kind, E.sw_dither_amp, not cfa,
        bgr and 16 or 0, bgr and 0 or 16)
    return true
end

-- put the original pixels back (newest first, in case two rectangles overlapped)
function Engine:swRestore()
    local saved = self.sw_saved
    if not saved or #saved == 0 then return end
    for k = #saved, 1, -1 do
        local s = saved[k]
        local px, py, pw, ph, off, bb = s[1], s[2], s[3], s[4], s[5], s[6]
        local stride = tonumber(bb.stride)
        local base = ffi.cast("uint8_t *", bb.data)
        local rowb = pw * 4
        for j = 0, ph - 1 do ffi.copy(base + (py + j) * stride + px * 4, self.sw_buf + off + j * rowb, rowb) end
        saved[k] = nil
    end
end

---------------------------------------------------------------------------------------------------
-- a2_prep bookkeeping: which regions / Flow blocks show a settled 16-level picture
---------------------------------------------------------------------------------------------------
local function isFast(wfm) return wfm == W.A2 or wfm == W.DU end
function Engine:markSettled(x, y, w, h, settled)
    for _, r in ipairs(self.regions or {}) do
        if r.x < x + w and x < r.x + r.w and r.y < y + h and y < r.y + r.h then r.settled = settled end
    end
    local g = self.grid
    if g and g.settled then
        local c0, c1 = math.max(0, math.floor((x - g.x) / g.B)), math.min(g.nc - 1, math.floor((x + w - 1 - g.x) / g.B))
        local r0, r1 = math.max(0, math.floor((y - g.y) / g.B)), math.min(g.nr - 1, math.floor((y + h - 1 - g.y) / g.B))
        for rr = r0, r1 do for cc = c0, c1 do g.settled[rr * g.nc + cc + 1] = settled end end
    end
end
-- the waveform to use for a fast update of a region that is (not) settled
local function prepWfm(wfm, settled)
    if E.a2_prep and wfm == W.A2 and settled then return W.DU end
    return wfm
end

---------------------------------------------------------------------------------------------------
-- low level
---------------------------------------------------------------------------------------------------
-- wfm, full, flags, dither_mode -> one update of (x, y, w, h); returns the marker (MTK) or nil.
function Engine:rawSubmit(x, y, w, h, wfm, full, cfa, dmode)
    if E.a2_prep then self:markSettled(x, y, w, h, not isFast(wfm)) end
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
        local swd = false
        if dmode and E.sw_dither ~= "off" and bit.band(dmode, 0xFF00) == 0x300 and (cfa or E.sw_dither_scope == "all")
            and fb.mech_wait_update_submission then
            -- the restore needs the submission wait (flushSub), hence the check above
            swd = self:swDither(bb, px, py, pw, ph, cfa and color)
            if swd then dmode = 0x300 end -- HWTCON_FLAG_USE_DITHERING_Y8_Y1_Q: quantise only
        end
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
        local lk = E.lat_log ~= "off" and self:latBegin(wfm, pw * ph, flags, dmode, full) or nil
        if C.ioctl(fb.fd, C.HWTCON_SEND_UPDATE, d) == -1 then
            self.errors = (self.errors or 0) + 1
            if self.errors <= 5 then logger.warn("kt_youtube: HWTCON_SEND_UPDATE failed errno", ffi.errno()) end
            if swd then self:swRestore() end
            return nil
        end
        if lk then
            local r = self.lat[lk]
            r.te = now()
            self.lat_slot[marker] = lk
            self.lat_mk[lk] = marker
            if E.lat_log == "probe" and (self.lat_n - 1) % 25 == 0 then
                -- exact waveform duration of this one update (stalls this frame by about that long)
                r.bits = bit.bor(r.bits, 4)
                if fb.mech_wait_update_submission then
                    pcall(fb.mech_wait_update_submission, fb, marker); r.tsub = now(); r.bits = bit.bor(r.bits, 1)
                end
                pcall(fb.mech_wait_update_complete, fb, marker); r.tdone = now(); r.bits = bit.bor(r.bits, 2)
                self.lat_slot[marker] = nil
            end
        end
        -- The driver must have *taken* this update before we draw the next frame into the framebuffer
        -- (or a region could pick up half of the following frame). Waiting right here serialised us with
        -- the driver's CFA/dither processing once per rectangle (up to 40 per Flow frame); instead the
        -- marker is queued and flushSub() waits for all of them just before the framebuffer is written
        -- again, so the next frame's decode overlaps the driver's work. Rectangles of one frame never
        -- overlap, so they need no wait between them.
        if fb.mech_wait_update_submission then self.unsent[#self.unsent + 1] = marker end
        return marker
    end
    -- Generic KOReader path (other e-readers, desktop emulator)
    local lk = E.lat_log ~= "off" and self:latBegin(wfm, w * h, 0, dmode, full) or nil
    if wfm == W.A2 then Screen:refreshA2(x, y, w, h)
    elseif wfm == W.DU then Screen:refreshFast(x, y, w, h, true)
    elseif wfm == W.GCC16 or wfm == W.GC16 then Screen:refreshFull(x, y, w, h, true)
    else Screen:refreshPartial(x, y, w, h, true) end
    if lk then self.lat[lk].te = now() end
    return nil
end

-- rough waveform durations (s): used to skip a tile whose previous update is surely still running,
-- instead of blocking the whole frame on it
local WFM_TIME = { [W.A2] = 0.13, [W.DU] = 0.27 }
local function wfmTime(wfm) return WFM_TIME[wfm] or 0.47 end

-- wait until the driver has taken every update sent so far (call before writing Screen.bb again)
function Engine:flushSub()
    local u = self.unsent
    if #u == 0 then return end
    local t0 = now()
    if self.lat_slot then
        local lat, slot = self.lat, self.lat_slot
        for i = 1, #u do
            local m = u[i]
            local tw = now()
            pcall(Screen.mech_wait_update_submission, Screen, m); u[i] = nil
            local k = slot[m]
            if k then
                local r = lat[k]
                if r.tsub == 0 then
                    r.tsub = now()
                    if r.tsub - tw > 0.001 then r.bits = bit.bor(r.bits, 1) end
                end
                if r.tdone > 0 then slot[m] = nil end
            end
        end
    else
        for i = 1, #u do pcall(Screen.mech_wait_update_submission, Screen, u[i]); u[i] = nil end
    end
    self.sub_wait = (self.sub_wait or 0) + (now() - t0)
    if self.sw_saved and #self.sw_saved > 0 then self:swRestore() end
end

function Engine:waitMarker(m)
    if self.mtk and m then
        local k = self.lat_slot and self.lat_slot[m]
        if k then
            local tw = now()
            pcall(Screen.mech_wait_update_complete, Screen, m)
            local r = self.lat[k]
            r.tdone = now()
            -- blocked = it really ended just now; else it ended before tw (an upper bound only)
            if r.tdone - tw > 0.001 then r.bits = bit.bor(r.bits, 2) end
            if r.tsub > 0 then self.lat_slot[m] = nil end
        else
            pcall(Screen.mech_wait_update_complete, Screen, m)
        end
    end
end

-- wait for every outstanding update (pause / layout changes)
function Engine:waitIdle()
    local t0 = now()
    self:flushSub()
    for k, m in pairs(self.markers) do self:waitMarker(m); self.markers[k] = nil end
    for _, r in ipairs(self.regions or {}) do r.busy_until = 0 end
    if self.grid then for i = 1, self.grid.nc * self.grid.nr do self.grid.busy[i] = 0 end end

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
-- 2x upscaling inside the JPEG decode (libjpeg-turbo scaled IDCT): Chromium renders and encodes the video at
-- half size (1/4 of the pixels to composite, filter, encode, send and decode) and we get it back full size
-- almost for free. Not in KOReader's cdefs, so declared here; E.canUpscale() says whether the lib has 2/1.
local tj_up = false
if tj then
    pcall(function()
        -- (declared once per LuaJIT state: a second load of this file, e.g. a test, must not fail here)
        if not pcall(ffi.typeof, "kt_tjscalingfactor") then
            ffi.cdef[[
typedef struct { int num; int denom; } kt_tjscalingfactor;
int tj3SetScalingFactor(void *handle, kt_tjscalingfactor scalingFactor);
kt_tjscalingfactor *tj3GetScalingFactors(int *numScalingFactors);
]]
        end
        local n = ffi.new("int[1]")
        local sf = tj.tj3GetScalingFactors(n)
        if sf ~= nil then
            for i = 0, n[0] - 1 do
                if sf[i].num == 2 and sf[i].denom == 1 then tj_up = true end
            end
        end
    end)
end
function E.canUpscale() return tj_up end
local SF_1 = tj_up and ffi.new("kt_tjscalingfactor", { 1, 1 }) or nil
local SF_2 = tj_up and ffi.new("kt_tjscalingfactor", { 2, 1 }) or nil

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

-- data: JPEG bytes; up = 2 to decode at twice the size (needs E.canUpscale()).
-- Returns a BlitBuffer (owned by the decoder; valid until the frame after next).
function Dec:decode(data, color, keep, up)
    local h = self:handle()
    if not h then
        return require("ffi/jpeg").openDocumentFromMem(data, color), false
    end
    local src = ffi.cast("unsigned char*", data)
    if tj.tj3DecompressHeader(h, src, #data) < 0 then error("JPEG header") end
    local w = tj.tj3Get(h, tj.TJPARAM_JPEGWIDTH)
    local ht = tj.tj3Get(h, tj.TJPARAM_JPEGHEIGHT)
    if tj_up then
        local f = (up == 2) and 2 or 1
        if self.sf ~= f then
            if tj.tj3SetScalingFactor(h, f == 2 and SF_2 or SF_1) < 0 then error("JPEG scaling") end
            self.sf = f
        end
        w, ht = w * f, ht * f
    end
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

-- Nearest-neighbour upscale of a decoded frame to (dw, dh) into a recycled buffer of `pool` (a second
-- decoder object, so its size never thrashes the decode pool). Exact 2x (the usual half-size capture)
-- writes each pixel twice per row and copies the row once more: ~1 store per output pixel.
function E.upscale(src, dw, dh, pool, keep)
    local sw, sh = src:getWidth(), src:getHeight()
    if sw == dw and sh == dh then return src end
    local t = src:getType()
    local dst = pool:buffer(dw, dh, t, keep)
    local bpp = (t == BB.TYPE_BBRGB32) and 4 or 1
    local ss, ds = src.stride, dst.stride
    local sp, dp = ffi.cast("uint8_t *", src.data), ffi.cast("uint8_t *", dst.data)
    if dw == sw * 2 and dh == sh * 2 then
        if bpp == 4 then
            for y = 0, sh - 1 do
                local s32 = ffi.cast("uint32_t *", sp + y * ss)
                local d32 = ffi.cast("uint32_t *", dp + 2 * y * ds)
                for x = 0, sw - 1 do local v = s32[x]; d32[2 * x] = v; d32[2 * x + 1] = v end
                ffi.copy(dp + (2 * y + 1) * ds, dp + 2 * y * ds, dw * 4)
            end
        else
            for y = 0, sh - 1 do
                local s8, d8 = sp + y * ss, dp + 2 * y * ds
                for x = 0, sw - 1 do local v = s8[x]; d8[2 * x] = v; d8[2 * x + 1] = v end
                ffi.copy(dp + (2 * y + 1) * ds, d8, dw)
            end
        end
        return dst
    end
    -- column map, cached: built once per size instead of once per frame
    local key = sw * 65536 + dw * 4 + bpp
    local xmap = pool.xmap_key == key and pool.xmap
    if not xmap then
        xmap = ffi.new("int32_t[?]", dw)
        for x = 0, dw - 1 do xmap[x] = math.min(sw - 1, math.floor(x * sw / dw)) * bpp end
        pool.xmap, pool.xmap_key = xmap, key
    end
    local prev_sy = -1
    for y = 0, dh - 1 do
        local sy = math.min(sh - 1, math.floor(y * sh / dh))
        local drow = dp + y * ds
        if sy == prev_sy then ffi.copy(drow, drow - ds, dw * bpp)
        else
            local srow = sp + sy * ss
            if bpp == 4 then
                local d32 = ffi.cast("uint32_t *", drow)
                for x = 0, dw - 1 do d32[x] = ffi.cast("uint32_t *", srow + xmap[x])[0] end
            else
                for x = 0, dw - 1 do drow[x] = srow[xmap[x]] end
            end
        end
        prev_sy = sy
    end
    return dst
end

---------------------------------------------------------------------------------------------------
-- Colour correction on the Kobo instead of in Chromium.
-- Chromium applying the mode's CSS filter plus the per-channel tint layer cost ~50% more of its CPU
-- per captured frame (PC measurement: 3.5 -> 5.2 ms at 536x302), and Chromium is the bottleneck,
-- not us (decode + upscale + present < 1 ms on the same PC). Here the whole chain is a few table
-- lookups per pixel at capture size, before upscaling:
--   per channel: gain * v^exponent (exact gamma, which CSS could only approximate)
--   saturation:  s*c + (1-s)*luma  (CSS saturate()'s own definition, Rec.709 luma)
--   brightness/contrast: one shared affine curve, clamped
-- Brightness/contrast are the same affine map on every channel, so they commute with the luma-based
-- saturation; several saturate()s multiply. That is why any CSS chain of brightness/contrast/saturate
-- (grayscale = saturate(0)) folds into this form.
---------------------------------------------------------------------------------------------------
local FX_OFF, FX_N = 4096, 12288

-- css: "brightness(1.1) saturate(1.2) contrast(1.06)" ...; returns sat, A, D (v' = A*v + D on 0..1) and
-- the leftover functions it can't fold (e.g. hue-rotate), to stay in Chromium
function E.parseCSS(css)
    local sat, A, D, rest = 1, 1, 0, {}
    for fn, arg in tostring(css or ""):gmatch("([%a%-]+)%(([^)]*)%)") do
        local v = tonumber((arg:gsub("%%$", "")))
        if v and arg:match("%%$") then v = v / 100 end
        if fn == "brightness" and v then A, D = A * v, D * v
        elseif fn == "contrast" and v then A, D = A * v, (D - 0.5) * v + 0.5
        elseif fn == "saturate" and v then sat = sat * v
        elseif fn == "grayscale" and v then sat = sat * (1 - math.min(1, v))
        elseif fn == "url" then -- #ktcal placeholder: the gains come separately
        else rest[#rest + 1] = fn .. "(" .. arg .. ")" end
    end
    return sat, A, D, table.concat(rest, " ")
end

-- spec = { gains = {r,g,b}, ex = gamma exponent, sat =, A =, D = }
function E.makeFX(spec)
    local g = spec.gains or { 1, 1, 1 }
    local ex = spec.ex or 1
    local sat, A, D = math.max(0, math.min(3, spec.sat or 1)), spec.A or 1, spec.D or 0
    local fx = { sat = sat }
    local function clamp8(v) v = math.floor(v + 0.5); return v < 0 and 0 or (v > 255 and 255 or v) end
    fx.l1 = {}
    for c = 1, 3 do
        local t = ffi.new("uint8_t[256]")
        for v = 0, 255 do t[v] = clamp8(255 * g[c] * (v / 255) ^ ex) end
        fx.l1[c] = t
    end
    -- final curve, indexed by 4x the (possibly out-of-range) saturated value + FX_OFF
    local F = ffi.new("uint8_t[?]", FX_N)
    for i = 0, FX_N - 1 do F[i] = clamp8(255 * (A * ((i - FX_OFF) / 4 / 255) + D)) end
    fx.F = F
    local SC, SL = ffi.new("int32_t[256]"), ffi.new("int32_t[256]")
    for v = 0, 255 do SC[v] = math.floor(sat * v * 4 + 0.5) + FX_OFF; SL[v] = math.floor((1 - sat) * v * 4 + 0.5) end
    fx.SC, fx.SL = SC, SL
    -- no saturation change: per channel one lookup (l1 then F folded)
    if math.abs(sat - 1) < 1e-3 then
        fx.direct = {}
        for c = 1, 3 do
            local t = ffi.new("uint8_t[256]")
            for v = 0, 255 do t[v] = F[fx.l1[c][v] * 4 + FX_OFF] end
            fx.direct[c] = t
        end
    end
    -- the per-channel steps folded into one table each (same integers, shorter chains of dependent
    -- loads, no multiplies): SCF[c][v] = SC[l1[c][v]], LWF[c][v] = luma weight * l1[c][v]
    fx.SCF, fx.LWF = {}, {}
    local LW = { 54, 183, 19 }
    for c = 1, 3 do
        local sc, lw = ffi.new("int32_t[256]"), ffi.new("int32_t[256]")
        for v = 0, 255 do sc[v] = SC[fx.l1[c][v]]; lw[v] = LW[c] * fx.l1[c][v] end
        fx.SCF[c], fx.LWF[c] = sc, lw
    end
    -- 8-bit (grey) frames: the mean gain/exponent on luma, then the curve (saturation is moot)
    local gm = (g[1] + g[2] + g[3]) / 3
    local Y = ffi.new("uint8_t[256]")
    for v = 0, 255 do Y[v] = F[clamp8(255 * gm * (v / 255) ^ ex) * 4 + FX_OFF] end
    fx.Y = Y
    return fx
end

-- in place; bgr = byte order of 32-bit frames
function E.applyFX(bb, fx, bgr)
    local w, h = bb:getWidth(), bb:getHeight()
    local stride = tonumber(bb.stride)
    local p = ffi.cast("uint8_t*", bb.data)
    if bb:getType() ~= BB.TYPE_BBRGB32 then
        local Y = fx.Y
        for y = 0, h - 1 do
            local row = p + y * stride
            for x = 0, w - 1 do row[x] = Y[row[x]] end
        end
        return
    end
    if fx.direct then
        local ri, bi = bgr and 2 or 0, bgr and 0 or 2
        local R, G, B = fx.direct[1], fx.direct[2], fx.direct[3]
        for y = 0, h - 1 do
            local row = p + y * stride
            for o = 0, (w - 1) * 4, 4 do
                row[o + ri] = R[row[o + ri]]; row[o + 1] = G[row[o + 1]]; row[o + bi] = B[row[o + bi]]
            end
        end
        return
    end
    -- one 32-bit load and one 32-bit store per pixel (the 4th byte kept as it was), tables picked by byte
    -- position (byte 0 is blue in BGRX, red in RGBX): fewer memory operations, which is what an in-order
    -- A53 core waits on (ARM LuaJIT under qemu: 1.5-3x faster; x86: the same)
    local c0, c2 = bgr and 3 or 1, bgr and 1 or 3
    local band, bor, rshift, lshift = bit.band, bit.bor, bit.rshift, bit.lshift
    local S0, S1, S2 = fx.SCF[c0], fx.SCF[2], fx.SCF[c2]
    local L0, L1, L2 = fx.LWF[c0], fx.LWF[2], fx.LWF[c2]
    local SL, F = fx.SL, fx.F
    for y = 0, h - 1 do
        local r32 = ffi.cast("uint32_t *", p + y * stride)
        for x = 0, w - 1 do
            local v = r32[x]
            local a, b, c = band(v, 255), band(rshift(v, 8), 255), band(rshift(v, 16), 255)
            local l = SL[rshift(L0[a] + L1[b] + L2[c], 8)]
            r32[x] = bor(band(v, 0xFF000000), F[S0[a] + l], lshift(F[S1[b] + l], 8), lshift(F[S2[c] + l], 16))
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Sharpening (unsharp mask) at capture size, before the 2x upscale and the panel's 1-bit dither.
-- Dithering to a few primaries smears edges into dot noise; a little edge overshoot first keeps them
-- crisp after the dither (the usual e-ink trick). Luma only: one delta per pixel added to all three
-- channels, so edges get sharper without colour fringes. A small threshold leaves flat areas and JPEG
-- noise alone (sharpening noise would make the dither pattern crawl from frame to frame).
-- Cost: ~3x3 luma blur + 3 table lookups per pixel, at capture size (a quarter of the panel's pixels).
---------------------------------------------------------------------------------------------------
E.SHARPEN = { off = 0, light = 0.6, medium = 1.1, strong = 1.8 }

function E.makeSharpen(amount, threshold)
    if not amount or amount <= 0 then return nil end
    threshold = threshold or 2
    local sh = { amount = amount }
    -- delta table: luma - blur (-255..255) -> signed change, indexed + 255
    local DT = ffi.new("int16_t[511]")
    for d = -255, 255 do
        local a = math.abs(d)
        local v = 0
        if a > threshold then v = math.floor(amount * (a - threshold) + 0.5); if v > 96 then v = 96 end end
        DT[d + 255] = d < 0 and -v or v
    end
    sh.DT = DT
    -- clamp table: value + delta (-96..351), indexed + 96
    local CL = ffi.new("uint8_t[448]")
    for i = 0, 447 do local v = i - 96; CL[i] = v < 0 and 0 or (v > 255 and 255 or v) end
    sh.CL = CL
    return sh
end

-- one row of Rec.709 luma (like applyFX) from a 32-bit row (one 32-bit load per pixel; rs/bs = bit
-- offsets of red/blue), or a copy of an 8-bit row
local function lumaRow(row, dst, w, color, rs, bs)
    if not color then ffi.copy(dst, row, w); return end
    local r32 = ffi.cast("uint32_t *", row)
    local band, rshift = bit.band, bit.rshift
    for x = 0, w - 1 do
        local v = r32[x]
        dst[x] = rshift(54 * band(rshift(v, rs), 255) + 183 * band(rshift(v, 8), 255) + 19 * band(rshift(v, bs), 255), 8)
    end
end

-- in place; bgr = byte order of 32-bit frames
-- The blur is separable ((1 2 1) down each column, then (1 2 1) along the row: the same integer sum as the
-- 3x3 kernel), with the column sums rolled along the row: 3 luma loads per pixel instead of 9. Luma is kept
-- for three rows only (computed from the original pixels just before a row is changed), so it stays in
-- the CPU cache instead of a whole-frame plane.
function E.sharpen(bb, sh, bgr)
    local w, h = bb:getWidth(), bb:getHeight()
    if w < 3 or h < 3 then return end
    local stride = tonumber(bb.stride)
    local p = ffi.cast("uint8_t*", bb.data)
    if not sh.ring or sh.ring_w < w then sh.ring = ffi.new("uint8_t[?]", 3 * w); sh.ring_w = w end
    local DT, CL = sh.DT, sh.CL
    local color = bb:getType() == BB.TYPE_BBRGB32
    local rs, bs = bgr and 16 or 0, bgr and 0 or 16
    local rshift, tobit = bit.rshift, bit.tobit
    local up, mid, dn = sh.ring, sh.ring + w, sh.ring + 2 * w
    lumaRow(p, up, w, color, rs, bs)
    lumaRow(p + stride, mid, w, color, rs, bs)
    for y = 1, h - 2 do
        local row = p + y * stride
        lumaRow(row + stride, dn, w, color, rs, bs)
        -- tobit keeps the rolled sums in integer registers; every pixel is written, unchanged ones
        -- through CL[v + 96] = v: a branch per pixel cost ~3x more in LuaJIT (side exits) than the store
        local c1 = mid[1]
        local v0, v1 = tobit(up[0] + 2 * mid[0] + dn[0]), tobit(up[1] + 2 * c1 + dn[1])
        if color then
            for x = 1, w - 2 do
                local c2 = mid[x + 1]
                local v2 = tobit(up[x + 1] + 2 * c2 + dn[x + 1])
                local d = DT[c1 - rshift(v0 + 2 * v1 + v2 + 8, 4) + 255] + 96
                local o = x * 4
                row[o] = CL[row[o] + d]; row[o + 1] = CL[row[o + 1] + d]; row[o + 2] = CL[row[o + 2] + d]
                v0, v1, c1 = v1, v2, c2
            end
        else
            for x = 1, w - 2 do
                local c2 = mid[x + 1]
                local v2 = tobit(up[x + 1] + 2 * c2 + dn[x + 1])
                row[x] = CL[row[x] + DT[c1 - rshift(v0 + 2 * v1 + v2 + 8, 4) + 255] + 96]
                v0, v1, c1 = v1, v2, c2
            end
        end
        up, mid, dn = mid, dn, up
    end
end

function Dec:free()
    for k, l in pairs(self.pool) do
        for _, b in ipairs(l) do b:free() end
        self.pool[k] = nil
    end
    if self.h then tj.tj3Destroy(self.h) end
    self.h = nil
    self.sf = nil
end

---------------------------------------------------------------------------------------------------
-- layout (16-px aligned bands / tiles)
---------------------------------------------------------------------------------------------------
local function edges(a, len, n)
    local e = { a }
    for i = 1, n - 1 do
        local v = a + math.floor(len * i / n / 16 + 0.5) * 16
        if v <= e[#e] then v = e[#e] + 16 end
        if v >= a + len then break end -- a rectangle too small for n 16-px regions gets fewer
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
    self.grid = nil
    if mode.strat == "bands" then
        local ys = edges(y, h, mode.bands or 4)
        for i = 1, #ys - 1 do self.regions[i] = { x = x, y = ys[i], w = w, h = ys[i + 1] - ys[i] } end
    elseif mode.strat == "tiles" then
        local xs = edges(x, w, mode.cols or 4)
        local ys = edges(y, h, mode.rows or 4)
        for r = 1, #ys - 1 do
            for c = 1, #xs - 1 do
                self.regions[#self.regions + 1] = { x = xs[c], y = ys[r], w = xs[c + 1] - xs[c], h = ys[r + 1] - ys[r],
                    still = 0, need_hq = false, dirty = true }
            end
        end
        if self.shown then self.shown:free(); self.shown = nil end
    elseif mode.strat == "flow" then
        local B = mode.block or 32
        local g = { x = x, y = y, w = w, h = h, B = B, nc = math.ceil(w / B), nr = math.ceil(h / B) }
        g.busy, g.still, g.hq, g.dirty, g.settled = {}, {}, {}, {}, {}
        -- settled: the panel shows a 16-level picture there (read only with E.a2_prep); unknown at first,
        -- so assume the safe case
        for i = 1, g.nc * g.nr do g.busy[i], g.still[i], g.hq[i], g.dirty[i], g.settled[i] = 0, 0, false, true, true end
        self.grid = g
        self.regions = {}
        if self.shown then self.shown:free(); self.shown = nil end
    else
        self.regions[1] = { x = x, y = y, w = w, h = h }
    end
    self.band_i = 0
end

---------------------------------------------------------------------------------------------------
-- frame difference (sampled mean absolute luma difference, 0..255) between two decoded frames
---------------------------------------------------------------------------------------------------
local function bppOf(bb)
    local t = bb:getType()
    if t == 4 then return 3 end   -- TYPE_BBRGB24
    if t == 5 then return 4 end   -- TYPE_BBRGB32
    if t == 1 then return 1 end   -- TYPE_BB8
    return nil
end
local Q10 = ffi.new("double[2551]") -- v / 10 for every luma numerator 0..2550
for v = 0, 2550 do Q10[v] = v / 10 end
local function tileDiff(a, b, ox, oy, rx, ry, rw, rh)
    -- (rx, ry) in screen coords; images start at (ox, oy). Returns the mean difference and the share of
    -- samples that changed a lot (a small moving object, a subtitle line: the mean alone washes it out).
    if not a or not b then return 255, 1 end
    local bpp = bppOf(a)
    if not bpp or bppOf(b) ~= bpp or a:getWidth() ~= b:getWidth() or a:getHeight() ~= b:getHeight() then return 255, 1 end
    local pa = ffi.cast("uint8_t *", a.data)
    local pb = ffi.cast("uint8_t *", b.data)
    local sa, sb = tonumber(a.stride), tonumber(b.stride)
    local x0, y0 = math.max(0, rx - ox), math.max(0, ry - oy)
    local x1, y1 = math.min(a:getWidth(), rx - ox + rw) - 1, math.min(a:getHeight(), ry - oy + rh) - 1
    if x1 < x0 or y1 < y0 then return 0, 0 end
    local sum, n, big = 0, 0, 0
    -- luma (3r + 6g + b) / 10 as before: the integer numerator, then Q10[] = numerator / 10 (the same double, without a
    -- division per sample); math.abs instead of a sign branch (a branch that flips at random costs a
    -- LuaJIT side exit); same samples, same summation order = the same result to the last bit
    local abs = math.abs
    for yy = y0 + 3, y1, 8 do
        local qa, qb = pa + yy * sa, pb + yy * sb
        if bpp == 1 then
            for xx = x0 + 3, x1, 8 do
                local d = abs(qa[xx] - qb[xx])
                sum = sum + d
                if d > 64 then big = big + 1 end
                n = n + 1
            end
        else
            for xx = x0 + 3, x1, 8 do
                local o = xx * bpp
                local d = abs(Q10[qa[o] * 3 + qa[o + 1] * 6 + qa[o + 2]] - Q10[qb[o] * 3 + qb[o + 1] * 6 + qb[o + 2]])
                sum = sum + d
                if d > 64 then big = big + 1 end
                n = n + 1
            end
        end
    end
    if n == 0 then return 0, 0 end
    return sum / n, big / n
end

---------------------------------------------------------------------------------------------------
-- flow: per-block change detection against the panel's contents + rectangle merging
---------------------------------------------------------------------------------------------------
-- Largest per-channel difference over a sparse 4x4 sample of a block (catches a thin moving edge that a
-- mean would wash out) and the mean, both 0..255.
local function blockDiff(a, b, bpp, x0, y0, x1, y1)
    local pa = ffi.cast("uint8_t *", a.data)
    local pb = ffi.cast("uint8_t *", b.data)
    local sa, sb = a.stride, b.stride
    local stepx = math.max(1, math.floor((x1 - x0 + 1) / 4))
    local stepy = math.max(1, math.floor((y1 - y0 + 1) / 4))
    local mx, sum, n = 0, 0, 0
    for yy = y0 + math.floor(stepy / 2), y1, stepy do
        local ra, rb = yy * sa, yy * sb
        for xx = x0 + math.floor(stepx / 2), x1, stepx do
            local oa, ob = ra + xx * bpp, rb + xx * bpp
            local d = pa[oa] - pb[ob]; if d < 0 then d = -d end
            if bpp > 1 then
                local d2 = pa[oa + 1] - pb[ob + 1]; if d2 < 0 then d2 = -d2 end
                local d3 = pa[oa + 2] - pb[ob + 2]; if d3 < 0 then d3 = -d3 end
                if d2 > d then d = d2 end
                if d3 > d then d = d3 end
            end
            if d > mx then mx = d end
            sum = sum + d; n = n + 1
        end
    end
    return mx, n > 0 and sum / n or 0
end

-- blockDiff for every block of a flow grid in one sweep: the same samples (each block's sparse 4x4 grid),
-- but walked as whole sampled image rows instead of 646 calls of 4-sample loops (LuaJIT leaves and
-- re-enters a trace at every short inner loop, which was 80% of a Flow frame's Lua time). Integer abs/max
-- without branches. Results: g.dmx[i], g.dmean[i] for every block i with samples (g.dhas[i]).
local function samplePlan(g, ox, oy, iw, ih, bpp)
    local key = ox .. "," .. oy .. "," .. iw .. "," .. ih .. "," .. bpp
    local pl = g.plan
    if pl and pl.key == key then return pl end
    local floor, max, min = math.floor, math.max, math.min
    local xs, xc, ncx = {}, {}, {}
    for c = 0, g.nc - 1 do
        local bx = g.x + c * g.B - ox
        local x0, x1 = max(0, bx), min(iw, bx + g.B) - 1
        ncx[c] = 0
        if x1 >= x0 then
            local step = max(1, floor((x1 - x0 + 1) / 4))
            for xx = x0 + floor(step / 2), x1, step do xs[#xs + 1] = xx * bpp; xc[#xc + 1] = c; ncx[c] = ncx[c] + 1 end
        end
    end
    local rows = {} -- rows[r] = list of sampled image rows of block row r
    for r = 0, g.nr - 1 do
        local by = g.y + r * g.B - oy
        local y0, y1 = max(0, by), min(ih, by + g.B) - 1
        local l = {}
        if y1 >= y0 then
            local step = max(1, floor((y1 - y0 + 1) / 4))
            for yy = y0 + floor(step / 2), y1, step do l[#l + 1] = yy end
        end
        rows[r] = l
    end
    pl = { key = key, n = #xs, rows = rows, ncx = ncx,
        xs = ffi.new("int32_t[?]", #xs + 1), xc = ffi.new("int32_t[?]", #xs + 1),
        mx = ffi.new("int32_t[?]", g.nc), sum = ffi.new("int32_t[?]", g.nc) }
    for j = 1, #xs do pl.xs[j - 1], pl.xc[j - 1] = xs[j], xc[j] end
    g.plan = pl
    local nb = g.nc * g.nr
    g.dmx, g.dmean, g.dhas = ffi.new("int32_t[?]", nb + 1), ffi.new("double[?]", nb + 1), {}
    for r = 0, g.nr - 1 do
        for c = 0, g.nc - 1 do g.dhas[r * g.nc + c + 1] = #rows[r] > 0 and ncx[c] > 0 end
    end
    return pl
end

local function blockDiffAll(a, b, bpp, g, ox, oy)
    local pl = samplePlan(g, ox, oy, a:getWidth(), a:getHeight(), bpp)
    local pa = ffi.cast("uint8_t *", a.data)
    local pb = ffi.cast("uint8_t *", b.data)
    local sa, sb = tonumber(a.stride), tonumber(b.stride)
    local XS, XC, MX, SUM, ncx = pl.xs, pl.xc, pl.mx, pl.sum, pl.ncx
    local n, nc = pl.n, g.nc
    local band, bxor, arshift = bit.band, bit.bxor, bit.arshift
    local dmx, dmean = g.dmx, g.dmean
    for r = 0, g.nr - 1 do
        local rows = pl.rows[r]
        if #rows > 0 then
            ffi.fill(MX, nc * 4); ffi.fill(SUM, nc * 4)
            for k = 1, #rows do
                local yy = rows[k]
                local qa, qb = pa + yy * sa, pb + yy * sb
                if bpp == 1 then
                    for j = 0, n - 1 do
                        local o = XS[j]
                        local d = qa[o] - qb[o]
                        local m = arshift(d, 31); d = bxor(d, m) - m
                        local c = XC[j]
                        local t = MX[c] - d
                        MX[c] = MX[c] - band(t, arshift(t, 31)); SUM[c] = SUM[c] + d
                    end
                else
                    for j = 0, n - 1 do
                        local o = XS[j]
                        local d = qa[o] - qb[o]
                        local m = arshift(d, 31); d = bxor(d, m) - m
                        local d2 = qa[o + 1] - qb[o + 1]
                        m = arshift(d2, 31); d2 = bxor(d2, m) - m
                        local d3 = qa[o + 2] - qb[o + 2]
                        m = arshift(d3, 31); d3 = bxor(d3, m) - m
                        local t = d - d2; d = d - band(t, arshift(t, 31))
                        t = d - d3; d = d - band(t, arshift(t, 31))
                        local c = XC[j]
                        t = MX[c] - d
                        MX[c] = MX[c] - band(t, arshift(t, 31)); SUM[c] = SUM[c] + d
                    end
                end
            end
            local base = r * nc + 1
            for c = 0, nc - 1 do
                local cnt = ncx[c] * #rows
                if cnt > 0 then dmx[base + c] = MX[c]; dmean[base + c] = SUM[c] / cnt end
            end
        end
    end
end

-- want[i] = true for blocks to send. Busy blocks are never in `want`, so a rectangle never overlaps an
-- update still in flight (the MTK driver would queue it behind the old one = the global wait we avoid).
-- Horizontal runs (bridging one idle, non-busy gap block: re-sending unchanged pixels is a no-op on
-- A2/DU) are merged downwards when the next row has the identical run.
-- (Round 38's merge, used only with E.flow_merge = "legacy"; mergeCost below is the default. Note that
-- with the hardware's error-diffusion dither, re-sending unchanged pixels is not quite a no-op: the
-- pattern depends on the rectangle, so bridged blocks can flip some pixels.)
local function mergeRects(g, want, canBridge)
    local nc, nr = g.nc, g.nr
    local open, out = {}, {}
    for r = 0, nr - 1 do
        local runs = {}
        local c = 0
        while c < nc do
            if want[r * nc + c + 1] then
                local c0 = c
                while c + 1 < nc and (want[r * nc + c + 2]
                    or (canBridge and c + 2 < nc and canBridge(r * nc + c + 2) and want[r * nc + c + 3])) do
                    c = c + 1
                end
                runs[#runs + 1] = { c0, c }
            end
            c = c + 1
        end
        local nopen = {}
        for _, run in ipairs(runs) do
            local k = run[1] * 65536 + run[2]
            local rect = open[k]
            if rect then rect.r1 = r; open[k] = nil
            else rect = { c0 = run[1], c1 = run[2], r0 = r, r1 = r }; out[#out + 1] = rect end
            nopen[k] = rect
        end
        open = nopen
    end
    return out
end

-- Round 39 merge (E.flow_merge = "cost", the default): cover every wanted block with as few rectangles
-- as the cost model says, never including a block that is neither wanted nor bridgeable.
-- Cost of an update = `cost` blocks of fixed overhead (ioctl, a waveform LUT of the 63 the hwtcon has,
-- MDP/CFA setup) + one per 32-px block it drives. Bridging k idle blocks to save one update pays when
-- k < cost. Steps:
--   1. horizontal runs of wanted blocks; a gap of k < cost bridgeable blocks joins two runs
--   2. runs identical to the run above extend that rectangle downwards (no extra area)
--   3. greedy agglomeration: repeatedly merge the pair of rectangles whose bounding box gains most
--      (cost - extra blocks), as long as the box holds no forbidden block and no third rectangle
--      (rectangles of one frame must never overlap: an overlap is a hwtcon LUT collision, redrawn slow
--      and grey); stops when no merge gains, unless there are more than `cap` rectangles: then the
--      least-bad legal merges go on until `cap` is met or none is legal.
-- Returns the rectangles ({c0, c1, r0, r1, n = wanted blocks}), at most `cap` of them only if a legal
-- sequence of merges exists; the caller defers what it can't send (explicitly).
local MERGE_MAXM = 160 -- step 3 runs on at most this many rectangles (more: steps 1-2 only, rest deferred)
local function mergeCost(g, want, canBridge, cost, cap)
    local nc, nr = g.nc, g.nr
    local W1 = nc + 1
    -- forbidden-block prefix sums: PF[(r)*(nc+1) + c] = forbidden blocks in rows < r, columns < c
    local PF = g.mc_pf
    if not PF or g.mc_pfn ~= (nr + 1) * W1 then
        PF = ffi.new("int32_t[?]", (nr + 1) * W1); g.mc_pf, g.mc_pfn = PF, (nr + 1) * W1
    end
    local ok = g.mc_ok or {}
    g.mc_ok = ok
    for r = 0, nr - 1 do
        local acc = 0
        local row, prow = (r + 1) * W1, r * W1
        for c = 0, nc - 1 do
            local i = r * nc + c + 1
            local a = want[i] and 1 or ((canBridge and canBridge(i)) and 2 or 0)
            ok[i] = a
            if a == 0 then acc = acc + 1 end
            PF[row + c + 1] = PF[prow + c + 1] + acc
        end
    end
    local function forbidden(c0, c1, r0, r1)
        return PF[(r1 + 1) * W1 + c1 + 1] - PF[r0 * W1 + c1 + 1] - PF[(r1 + 1) * W1 + c0] + PF[r0 * W1 + c0]
    end
    -- 1 + 2: runs, extended downwards when identical
    local out, open = {}, {}
    for r = 0, nr - 1 do
        local nopen = {}
        local c = 0
        local base = r * nc
        while c < nc do
            if ok[base + c + 1] == 1 then
                local c0, last, nw = c, c, 1
                local k = c + 1
                while k < nc do
                    local a = ok[base + k + 1]
                    if a == 1 then last = k; nw = nw + 1; k = k + 1
                    elseif a == 2 and k - last < cost then k = k + 1 -- inside a bridgeable gap
                    else break end
                end
                -- trailing bridged blocks after the last wanted one are not kept
                local key = c0 * 65536 + last
                local rc = open[key]
                if rc then rc.r1 = r; rc.n = rc.n + nw; open[key] = nil
                else rc = { c0 = c0, c1 = last, r0 = r, r1 = r, n = nw }; out[#out + 1] = rc end
                nopen[key] = rc
                c = last + 1
            else
                c = c + 1
            end
        end
        open = nopen
    end
    local m = #out
    if m < 2 or m > MERGE_MAXM then return out end
    -- 3: greedy agglomeration on a gain matrix (gain = cost - extra blocks; -huge = illegal)
    local NEG = -1e9
    local G = g.mc_g
    if not G or g.mc_gm < m then G = ffi.new("double[?]", m * m); g.mc_g, g.mc_gm = G, m end
    local alive = {}
    local function area(rc) return (rc.c1 - rc.c0 + 1) * (rc.r1 - rc.r0 + 1) end
    local function pairGain(a, b)
        local A, B = out[a], out[b]
        local c0, c1 = math.min(A.c0, B.c0), math.max(A.c1, B.c1)
        local r0, r1 = math.min(A.r0, B.r0), math.max(A.r1, B.r1)
        if forbidden(c0, c1, r0, r1) > 0 then return NEG end
        return cost - ((c1 - c0 + 1) * (r1 - r0 + 1) - area(A) - area(B))
    end
    for a = 1, m do alive[a] = true end
    for a = 1, m do
        G[(a - 1) * m + a - 1] = NEG
        for b = a + 1, m do
            local v = pairGain(a, b)
            G[(a - 1) * m + b - 1] = v; G[(b - 1) * m + a - 1] = v
        end
    end
    local live = m
    while live > 1 do
        local best, ba, bb = NEG, 0, 0
        for a = 1, m do
            if alive[a] then
                local row = (a - 1) * m - 1
                for b = a + 1, m do
                    if alive[b] then
                        local v = G[row + b]
                        if v > best then best, ba, bb = v, a, b end
                    end
                end
            end
        end
        if ba == 0 or (best <= 0 and live <= cap) then break end
        -- legal only if the box holds no third rectangle (a rectangle inside it would be overlapped)
        local A, B = out[ba], out[bb]
        local c0, c1 = math.min(A.c0, B.c0), math.max(A.c1, B.c1)
        local r0, r1 = math.min(A.r0, B.r0), math.max(A.r1, B.r1)
        local clash = false
        for k = 1, m do
            if alive[k] and k ~= ba and k ~= bb then
                local K = out[k]
                if K.c0 <= c1 and c0 <= K.c1 and K.r0 <= r1 and r0 <= K.r1 then clash = true; break end
            end
        end
        if clash then
            -- (stays illegal: rectangles only ever grow)
            G[(ba - 1) * m + bb - 1] = NEG; G[(bb - 1) * m + ba - 1] = NEG
        else
            A.c0, A.c1, A.r0, A.r1, A.n = c0, c1, r0, r1, A.n + B.n
            alive[bb] = false
            live = live - 1
            for k = 1, m do
                if alive[k] and k ~= ba then
                    local v = pairGain(ba, k)
                    G[(ba - 1) * m + k - 1] = v; G[(k - 1) * m + ba - 1] = v
                end
            end
        end
    end
    local res = {}
    for a = 1, m do if alive[a] then res[#res + 1] = out[a] end end
    return res
end

local function rectPx(g, rc)
    local x = g.x + rc.c0 * g.B
    local y = g.y + rc.r0 * g.B
    return x, y, math.min(g.x + g.w, g.x + (rc.c1 + 1) * g.B) - x, math.min(g.y + g.h, g.y + (rc.r1 + 1) * g.B) - y
end

---------------------------------------------------------------------------------------------------
-- presenting a decoded frame
---------------------------------------------------------------------------------------------------
-- Is the panel ready for another frame in this mode?
local function interval(mode)
    local iv = mode.interval or 0.3
    if mode.strat == "bands" then iv = iv / (mode.bands or 4) end
    return iv
end
function Engine:ready(mode)
    return now() - self.last_present >= interval(mode)
end
-- seconds until ready() turns true (<= 0: ready now)
function Engine:readyIn(mode)
    return interval(mode) - (now() - self.last_present)
end

-- Don't block on the previous update's completion for the fast B&W waveforms (DU/A2, PARTIAL): KOReader
-- never waits on those either, and the completion ioctl returns well after the refresh has visibly ended
-- (FBInk), which cost a slice of every frame. The driver has already copied the framebuffer once the
-- submission wait in rawSubmit returns, so drawing the next frame can't tear the running one.
-- Pacing then comes from the mode's interval alone. Settings > "Wait for panel" turns it back on.
E.wait_complete = true
local function mustWait(mode)
    return E.wait_complete or mode.full or (mode.wfm ~= W.A2 and mode.wfm ~= W.DU)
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
    if E.lat_log ~= "off" then self.lat_tq = now(); self.lat_frames = (self.lat_frames or 0) + 1 end
    self:flushSub()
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
        for _, r in ipairs(self.regions) do r.still, r.need_hq, r.dirty = 0, false, false end
        if mode.panel then self:syncShown(img, ox, oy, x, y, w, h) end
        if self.grid then
            local g = self.grid
            self:syncShown(img, ox, oy, x, y, w, h)
            local until_t = now() + wfmTime(hqw)
            for i = 1, g.nc * g.nr do g.dirty[i], g.hq[i], g.still[i], g.busy[i] = false, false, 0, until_t end
        end
    elseif mode.strat == "whole" then
        self.changed = 1
        if mustWait(mode) then self:waitMarker(self.markers[1]) end
        self.markers[1] = nil
        self:waitMarker(self.markers.all); self.markers.all = nil
        blitRegion(img, ox, oy, self.regions[1])
        self.markers[1] = self:rawSubmit(x, y, w, h, prepWfm(mode.wfm, self.regions[1].settled ~= false), mode.full, mode.cfa, mode.dither)
    elseif mode.strat == "bands" then
        self:waitMarker(self.markers.all); self.markers.all = nil
        self.band_i = self.band_i % #self.regions + 1
        local i = self.band_i
        local r = self.regions[i]
        if mustWait(mode) then self:waitMarker(self.markers[i]) end
        self.markers[i] = nil
        blitRegion(img, ox, oy, r)
        self.markers[i] = self:rawSubmit(r.x, r.y, r.w, r.h, prepWfm(mode.wfm, r.settled ~= false), mode.full, mode.cfa, mode.dither)
        self.changed = 1 / #self.regions
    elseif mode.strat == "flow" then
        self:waitMarker(self.markers.all); self.markers.all = nil
        self:presentFlow(img, ox, oy, mode)
    else -- tiles
        self:waitMarker(self.markers.all); self.markers.all = nil
        local thresh = mode.thresh or 10
        local sent = 0
        local tnow = now()
        -- mode.panel: diff against what the panel was last sent (self.shown), not the previous frame, so a
        -- slow fade or pan that changes a little every frame still gets drawn once it adds up
        local ref = prev
        if mode.panel then
            if not self.shown or self.shown_ox ~= ox or self.shown_oy ~= oy or self.shown:getType() ~= img:getType()
                or self.shown:getWidth() ~= img:getWidth() or self.shown:getHeight() ~= img:getHeight() then
                self:syncShown(img, ox, oy, ox, oy, 0, 0)
                for _, r in ipairs(self.regions) do r.dirty = true end
            end
            ref = self.shown
        end
        local settle = mode.settle
        local function draw(i, r, wfm, full, cfa, dmode)
            self:waitMarker(self.markers[i]); self.markers[i] = nil
            if blitRegion(img, ox, oy, r) and mode.panel then
                local sx, sy = r.x - ox, r.y - oy
                self.shown:blitFrom(img, sx, sy, sx, sy, math.min(r.w, img:getWidth() - sx), math.min(r.h, img:getHeight() - sy))
            end
            self.markers[i] = self:rawSubmit(r.x, r.y, r.w, r.h, wfm, full, cfa, dmode)
            r.busy_until = tnow + wfmTime(wfm)
            sent = sent + 1
        end
        for i, r in ipairs(self.regions) do
            local d, big = tileDiff(img, ref, ox, oy, r.x, r.y, r.w, r.h)
            local busy = tnow < (r.busy_until or 0)
            if d > thresh or big > 0.02 or r.dirty then
                r.last_change = tnow
                if busy then
                    -- previous update of this tile still running: don't stall every other tile on it;
                    -- remember it changed and send it on the next frame
                    r.dirty = true
                else
                    draw(i, r, prepWfm(mode.wfm, r.settled ~= false), mode.full, mode.cfa, mode.dither)
                    r.still, r.need_hq, r.dirty = 0, mode.still ~= nil, false
                    if w > 0 and h > 0 then self.changed = self.changed + (r.w * r.h) / (w * h) end
                end
            else
                r.still = r.still + 1
                -- settled (for `settle` seconds, else for two frames): one full-quality colour redraw
                local settled = settle and (tnow - (r.last_change or 0) >= settle) or (not settle and r.still >= 2)
                if r.need_hq and settled and not busy then
                    local sw = mode.still
                    if (sw == W.GLRC16) and not E.hasColor() then sw = W.GLR16 end
                    draw(i, r, sw, true, true, nil)
                    r.need_hq = false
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
    self.lat_tq = nil
end

-- Our copy of what the panel was last told to show (in the decoded frame's format and placement).
function Engine:syncShown(img, ox, oy, rx, ry, rw, rh)
    local iw, ih = img:getWidth(), img:getHeight()
    if not self.shown or self.shown:getWidth() ~= iw or self.shown:getHeight() ~= ih or self.shown:getType() ~= img:getType()
        or self.shown_ox ~= ox or self.shown_oy ~= oy then
        if self.shown then self.shown:free() end
        self.shown = BB.new(iw, ih, img:getType())
        self.shown_ox, self.shown_oy = ox, oy
        rx, ry, rw, rh = ox, oy, iw, ih
        if self.grid then for i = 1, self.grid.nc * self.grid.nr do self.grid.dirty[i] = true end end
    end
    local sx, sy = math.max(0, rx - ox), math.max(0, ry - oy)
    local w, h = math.min(iw - sx, rw - (sx - (rx - ox))), math.min(ih - sy, rh - (sy - (ry - oy)))
    if w > 0 and h > 0 then self.shown:blitFrom(img, sx, sy, sx, sy, w, h) end
end

function Engine:presentFlow(img, ox, oy, mode)
    local g = self.grid
    local bpp = bppOf(img)
    if not self.shown or self.shown_ox ~= ox or self.shown_oy ~= oy or self.shown:getType() ~= img:getType()
        or self.shown:getWidth() ~= img:getWidth() or self.shown:getHeight() ~= img:getHeight() then
        -- first frame of this layout: allocate the panel copy; everything counts as changed
        self:syncShown(img, ox, oy, ox, oy, 0, 0)
    end
    local iw, ih = img:getWidth(), img:getHeight()
    local thresh = mode.thresh or 12
    local settle = mode.settle or 0.5 -- seconds without change before the full-colour redraw
    local tnow = now()
    -- per-frame sets, reused (cleared) instead of two new tables every frame
    local nb = g.nc * g.nr
    local want, hqwant = g.want, g.hqwant
    if not want then want, hqwant = {}, {}; g.want, g.hqwant = want, hqwant end
    for i = 1, nb do want[i], hqwant[i] = false, false end
    local nwant, nhq = 0, 0
    if bpp then blockDiffAll(img, self.shown, bpp, g, ox, oy) end
    local dmx, dmean, dhas = g.dmx, g.dmean, g.dhas
    for r = 0, g.nr - 1 do
        for c = 0, g.nc - 1 do
            local i = r * g.nc + c + 1
            local changed = g.dirty[i]
            if not changed and bpp and dhas[i] then
                changed = dmx[i] > thresh * 3 or dmean[i] > thresh
            end
            if changed then
                g.still[i] = tnow -- g.still = when the block last changed (settling is time-based)
                if tnow < g.busy[i] then g.dirty[i] = true -- in flight: send the newest picture when it ends
                else want[i] = true; nwant = nwant + 1 end
            else
                if g.hq[i] and tnow - g.still[i] >= settle and tnow >= g.busy[i] then hqwant[i] = true; nhq = nhq + 1 end
            end
        end
    end
    local function idle(i) return tnow >= g.busy[i] and not hqwant[i] end
    local prep = E.a2_prep and mode.wfm == W.A2
    if E.a2_prep then
        -- a settled block bridged into a fast rectangle would be turned back into 1-bit and re-settled a
        -- moment later: bridge only blocks that already show a fast-waveform picture
        local settled = g.settled
        idle = function(i) return tnow >= g.busy[i] and not hqwant[i] and not settled[i] end
    end
    local bbox = false
    if E.flow_bbox > 0 and nwant >= E.flow_bbox * nb then
        -- nearly everything changed: one bounding rectangle, if no block in it is still being driven
        local c0, c1, r0, r1 = g.nc, -1, g.nr, -1
        for r = 0, g.nr - 1 do for c = 0, g.nc - 1 do
            if want[r * g.nc + c + 1] then
                if c < c0 then c0 = c end; if c > c1 then c1 = c end
                if r < r0 then r0 = r end; if r > r1 then r1 = r end
            end
        end end
        local free = true
        for r = r0, r1 do for c = c0, c1 do if tnow < g.busy[r * g.nc + c + 1] then free = false end end end
        if free then
            bbox = true
            for r = r0, r1 do for c = c0, c1 do
                local i = r * g.nc + c + 1
                if not want[i] then want[i] = true; nwant = nwant + 1 end
                if hqwant[i] then hqwant[i] = false; nhq = nhq - 1 end
            end end
        end
    end
    self.flow_bbox_used = bbox
    local total = g.w * g.h
    local sent = 0
    local maxr = mode.maxrects or 16
    local function sendRect(rc, wfm, full, cfa, dmode, after, dur)
        local st = self.flow_stats
        local fast = wfm ~= mode.still
        for rr = rc.r0, rc.r1 do for cc = rc.c0, rc.c1 do
            local i = rr * g.nc + cc + 1
            -- a settled block (showing its 16-level picture) swept into a fast rectangle (the round-38 bug)
            if fast and not want[i] and not g.hq[i] and mode.still ~= nil then st.settled_bridged = st.settled_bridged + 1 end
            after(i); g.busy[i] = tnow + dur
        end end
        local px, py, pw, ph = rectPx(g, rc)
        local sx, sy = px - ox, py - oy
        local cw, ch = math.min(pw, iw - sx), math.min(ph, ih - sy)
        if cw > 0 and ch > 0 and sx >= 0 and sy >= 0 then
            Screen.bb:blitFrom(img, px, py, sx, sy, cw, ch)
            self.shown:blitFrom(img, sx, sy, sx, sy, cw, ch)
        end
        local m = self:rawSubmit(px, py, pw, ph, wfm, full, cfa, dmode)
        if m then self.markers.flow = m end -- waitIdle() waits for the newest one
        sent = sent + 1
        if total > 0 then self.changed = self.changed + pw * ph / total end
        local a = (rc.c1 - rc.c0 + 1) * (rc.r1 - rc.r0 + 1)
        st.blocks = st.blocks + a
        if fast then st.fast = st.fast + 1; st.bridged = st.bridged + a - (rc.n or a)
        else st.hq = st.hq + 1; st.hq_sent = st.hq_sent + (rc.n or a) end
    end
    local send
    -- what this frame sent (blocks: 32-px blocks driven; bridged: idle blocks inside fast rectangles;
    -- deferred / hq_deferred: wanted blocks held over to the next frame by the rectangle cap)
    local st = { fast = 0, hq = 0, want = nwant, hqwant = nhq, deferred = 0, hq_deferred = 0, bridged = 0, blocks = 0,
        settled_bridged = 0, hq_sent = 0 }
    self.flow_stats = st
    if E.flow_merge == "legacy" then
        -- the round-38 merge, kept for A/B tests: bridges any idle block (settled ones too, unless
        -- a2_prep), defers rectangles past maxrects by marking them dirty (a deferred settle redraw then
        -- comes back as a fast update)
        send = function(set, wfm, full, cfa, dmode, after)
            local rects = mergeRects(g, set, (wfm ~= mode.still and not bbox) and idle or nil)
            table.sort(rects, function(a, b) return (a.c1 - a.c0 + 1) * (a.r1 - a.r0 + 1) > (b.c1 - b.c0 + 1) * (b.r1 - b.r0 + 1) end)
            local dur = wfmTime(wfm)
            for _, rc in ipairs(rects) do
                local nw = 0
                for rr = rc.r0, rc.r1 do for cc = rc.c0, rc.c1 do if set[rr * g.nc + cc + 1] then nw = nw + 1 end end end
                rc.n = nw
                if sent >= maxr then
                    for rr = rc.r0, rc.r1 do for cc = rc.c0, rc.c1 do
                        local i = rr * g.nc + cc + 1
                        g.dirty[i] = g.dirty[i] or set[i] or false
                    end end
                    if wfm ~= mode.still then st.deferred = st.deferred + nw else st.hq_deferred = st.hq_deferred + nw end
                else sendRect(rc, wfm, full, cfa, dmode, after, dur) end
            end
        end
    else
        -- round 39: never bridge a settled block (it would be turned back into a 1-bit picture and
        -- settled again a moment later: extra flicker and settle work); merge by the cost model;
        -- anything past maxrects is deferred to the next frame on purpose (fast blocks: dirty; settle
        -- redraws: they simply stay pending) and counted in self.flow_stats
        local settledP = E.a2_prep and g.settled
        local function bridgeable(i)
            -- (not want[i]: with a2_prep a block wanted by the other pass is never swept into this one)
            return not want[i] and tnow >= g.busy[i] and not hqwant[i] and (g.hq[i] or mode.still == nil)
                and not (settledP and settledP[i])
        end
        -- a block that shows a fast picture, hasn't changed for flow_settle_early x settle and is idle may
        -- join a neighbour's settle redraw a little early (fewer, larger 16-level updates)
        local early = settle * E.flow_settle_early
        local function settleEarly(i)
            return g.hq[i] and not want[i] and not hqwant[i] and tnow >= g.busy[i] and tnow - g.still[i] >= early
        end
        send = function(set, wfm, full, cfa, dmode, after)
            local fast = wfm ~= mode.still
            local budget = maxr - sent
            local br = nil
            if fast and not bbox then br = bridgeable
            elseif not fast and E.flow_settle_early > 0 then br = settleEarly end
            local rects = mergeCost(g, set, br, E.flow_rect_cost, math.max(1, budget))
            table.sort(rects, function(a, b)
                if a.n ~= b.n then return a.n > b.n end
                if a.r0 ~= b.r0 then return a.r0 < b.r0 end
                return a.c0 < b.c0
            end)
            local dur = wfmTime(wfm)
            for _, rc in ipairs(rects) do
                if sent >= maxr then
                    if fast then
                        for rr = rc.r0, rc.r1 do for cc = rc.c0, rc.c1 do
                            local i = rr * g.nc + cc + 1
                            if set[i] then g.dirty[i] = true end
                        end end
                        st.deferred = st.deferred + rc.n
                    else
                        st.hq_deferred = st.hq_deferred + rc.n -- g.hq stays true: hqwant again next frame
                    end
                else
                    sendRect(rc, wfm, full, cfa, dmode, after, dur)
                end
            end
        end
    end
    local function fastDone(i) g.dirty[i] = false; g.hq[i] = mode.still ~= nil end
    if nwant > 0 and prep then
        -- settled blocks go out on DU (any -> black/white), the others on A2 (black/white -> black/white);
        -- one bounding rectangle with any settled block in it goes out on DU as a whole
        local du, a2, ndu = g.wantdu or {}, g.wanta2 or {}, 0
        g.wantdu, g.wanta2 = du, a2
        local anyS = false
        for i = 1, nb do
            local s1 = want[i] and g.settled[i]
            du[i], a2[i] = s1, want[i] and not s1
            if s1 then ndu = ndu + 1; anyS = true end
        end
        if bbox and anyS then send(want, W.DU, mode.full, mode.cfa, mode.dither, fastDone)
        else
            if ndu > 0 then send(du, W.DU, mode.full, mode.cfa, mode.dither, fastDone) end
            if nwant > ndu then send(a2, mode.wfm, mode.full, mode.cfa, mode.dither, fastDone) end
        end
    elseif nwant > 0 then
        send(want, mode.wfm, mode.full, mode.cfa, mode.dither, fastDone)
    end
    if nhq > 0 and (sent < maxr or E.flow_merge ~= "legacy") then
        local sw = mode.still
        if sw == W.GLRC16 and not E.hasColor() then sw = W.GLR16 end
        local before = self.changed
        send(hqwant, sw, true, mode.color, nil, function(i) g.hq[i] = false end)
        self.changed = before -- a settling redraw clears ghosting, it doesn't add any
    end
    self.tiles_sent = sent
end

-- updates per second (bands: band updates; whole/tiles: frames)
function Engine:fps()
    if #self.times == 0 then return 0 end
    local s = 0
    for _, v in ipairs(self.times) do s = s + v end
    return #self.times / s
end
function Engine:resetStats() self.times = {}; self.last_present = 0; self.last_submit = 0; self.layout_key = nil end
function Engine:dropShown()
    if self.shown then self.shown:free(); self.shown = nil end
    if self.sw_saved and #self.sw_saved > 0 then self:flushSub() end
    self.sw_buf, self.sw_cap = nil, 0
end

-- compatibility helper: one update of a rectangle in this mode (used for the paused still)
function Engine:submit(x, y, w, h, mode, opts)
    opts = opts or {}
    self:waitIdle()
    local hqw = (mode.color and E.hasColor()) and W.GLRC16 or W.GLR16
    if opts.hq then self.markers.all = self:rawSubmit(x, y, w, h, hqw, true, mode.color, nil)
    else self.markers.all = self:rawSubmit(x, y, w, h, mode.wfm, mode.full, mode.cfa, mode.dither) end
    self.last_present = now()
end

-- pure helpers, for apps/kt_youtube.koplugin/test.lua
E._t = { tileDiff = tileDiff, blockDiff = blockDiff, blockDiffAll = blockDiffAll, mergeRects = mergeRects, mergeCost = mergeCost,
    rectPx = rectPx, edges = edges }

return E
