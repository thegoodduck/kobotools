# MTK hwtcon EPDC on Kobo Clara Colour (N367 / 393): waveform modes, flags and settings for fast video

Scope: the Kobo Clara Colour (codename "spaColour", device ID 393, Mark 12, MT8113), Kaleido 3 colour panel, 1072x1448 @ 300 dpi, driven from userspace through `/dev/fb0` with the HWTCON ioctls.

Primary sources used:
- **Kobo's GPL kernel.** `hw/mt8113-claraC_shine5C` in kobolabs/Kobo-Reader is a one-line pointer to `mt8113-libraC_vision7`, so the Clara Colour and Libra Colour share one kernel tree. I downloaded it and read `drivers/misc/mediatek/hwtcon/*` and `drivers/misc/mediatek/cfa/*`. Kernel paths below are relative to `linux/v4.9/` in that tarball. Link: https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7
- **FBInk master:** `eink/mtk-kobo.h`, `fbink.c`, `fbink.h`, `fbink_device_id.c`.
- **KOReader** (local copy at `harness/lib/koreader`): `ffi/mxcfb_kobo_h.lua`, `ffi/framebuffer_mxcfb.lua`, `frontend/device/kobo/device.lua`.
- **Plato:** `crates/core/src/framebuffer/kobo1.rs`.

Shorthand used in the citations:
- KERNEL = https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7 (file named inline)
- FBINK_H = https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h
- FBINK_C = https://github.com/NiLuJe/FBInk/blob/master/fbink.c
- FBINK_API = https://github.com/NiLuJe/FBInk/blob/master/fbink.h
- FBINK_DEV = https://github.com/NiLuJe/FBInk/blob/master/fbink_device_id.c
- KOR_FB = https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua (local: harness/lib/koreader/ffi/framebuffer_mxcfb.lua)
- KOR_H = https://github.com/koreader/koreader-base/blob/master/ffi/mxcfb_kobo_h.lua (local: harness/lib/koreader/ffi/mxcfb_kobo_h.lua)
- KOR_DEV = https://github.com/koreader/koreader/blob/master/frontend/device/kobo/device.lua (local: harness/lib/koreader/frontend/device/kobo/device.lua)
- PLATO = https://github.com/baskerville/plato/blob/master/crates/core/src/framebuffer/kobo1.rs

## Waveform mode numbers, which are colour or mono, FULL vs PARTIAL pairing, and measured latencies

### Takeaway
The MTK Kobo driver accepts exactly these user waveform modes:
- INIT=0
- DU=1
- GC16=2
- GL16=3
- GLR16/REAGL=4
- A2=6
- GCK16=8
- GLKW16=9
- GCC16=10 (colour)
- GLRC16=11 (colour)
- AUTO=257

There is no DU4, GC4 or GL4 on Kobo MTK. Only GCC16 and GLRC16 are Kaleido colour-tuned. KOReader and FBInk pair GLR16, GLRC16 and GCC16 with UPDATE_MODE_FULL (except on the Elipsa 2E). The kernel silently turns GC16+PARTIAL into GL16. For video, A2 (partial, binary) is the only genuinely fast mode. I found no published millisecond measurements specific to MTK Kobos; the latency figures that exist are FBInk's generic i.MX-era estimates.

### Cited Findings

**Constants (KOR_H and FBINK_H agree):**
- `HWTCON_WAVEFORM_MODE_INIT=0, DU=1, GC16=2, GL16=3, GLR16=4 (REAGL=4), A2=6, GCK16=8, GLKW16=9, GCC16=10, GLRC16=11, AUTO=257` — [KOR_H](https://github.com/koreader/koreader-base/blob/master/ffi/mxcfb_kobo_h.lua); [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)
- The kernel's user-to-driver map (`gtUserWfmMapTabA` in `drivers/misc/mediatek/hwtcon/hal/hwtcon_wf_lut_config.c`) lists only INIT, DU, GC16, A2, GL16, GLR16, GCK16, GLKW16, GCC16 and GLRC16, plus AUTO handled separately. Any other value logs "use a unsupported waveform mode" and maps to INIT. So DU4, GC4 and GL4 do not exist on this driver — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)

**What the colour modes are for:**
- FBInk's header annotates GCC16 as "Used for images on color panels" and GLRC16 as "Used for color highlights on text. (GLKW16 in dark mode)". It also says "GLRC16 *is* a REAGL waveform mode, so it won't actually flash" — [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)

**FULL vs PARTIAL pairing:**
- FBInk's header: "on newer devices (i.e., not the Elipsa 2E), anything involving REAGL (i.e., GLR16, GLKW16 & GLRC16) is *always* paired with FULL. Likewise, stuff tweaked for Kaleido (GCC16 & GLRC16) is also *always* paired with FULL" — [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)
- KOReader forces `UPDATE_MODE_FULL` for any REAGL or Kaleido waveform ("REAGL & Kaleido updates (almost) always need to be full"). KOReader blocks on `WAIT_FOR_UPDATE_COMPLETE` after every FULL update — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- Plato uses `(UPDATE_MODE_FULL, GLRC16)` for dithered colour partial updates, `(UPDATE_MODE_FULL, GCC16)` for colour full updates, and `(UPDATE_MODE_PARTIAL, A2)` for its "Fast" mode — [PLATO](https://github.com/baskerville/plato/blob/master/crates/core/src/framebuffer/kobo1.rs)

**Kernel remapping** (`hwtcon_core_update_task_wf_mode` in `hwtcon_fb.c`):
- GC16 with UPDATE_MODE_PARTIAL becomes GL16, unless night-mode wfm mapping is on, in which case it becomes GCK16 (or GLKW16 if FULL).
- DU, A2, INIT, AUTO, GCK16, GLKW16, GCC16 and GLRC16 pass through unchanged.
- Source: [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)
- The update_mode field must be exactly 0 (PARTIAL) or 1 (FULL), or the ioctl returns HWTCON_STATUS_INVALID_PARAM. A sysfs knob `force_update_mode` (on the fb device) overrides it globally when set to anything other than -1 — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7) (`hwtcon_fb.c`)

**What KOReader uses on MTK Kobo:**
- waveform_a2 = A2, fast = DU, ui = AUTO, full = GC16, reagl/partial = GLR16, night = GLKW16, flashnight = GCK16, colour = GCC16, colour REAGL = GLRC16 — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)

**Nickel's own usage** (FBInk's observations):
- Undithered A2 for keyboard highlights, with "no wait_for ioctls are used *at all*".
- Dithered A2 for small UI highlights, AUTO for larger ones, DU for the text field.
- Nickel otherwise uses AUTO almost everywhere.
- Source: [FBINK_C](https://github.com/NiLuJe/FBInk/blob/master/fbink.c) (`refresh_kobo_mtk`, plus the comment in KOR_FB)

**Latency figures (generic, NOT measured on MTK):** FBInk documents these per mode:
- A2: "From B&W to B&W, fast (~120ms), some ghosting"
- DU: "From any to B&W, fast (~260ms)"
- GC16: "~450ms"
- GL16 and REAGL: "~450ms"
- INIT: "~2000ms"
- Source: [FBINK_API](https://github.com/NiLuJe/FBInk/blob/master/fbink.h)
- These are FBInk's general (mainly i.MX-era) estimates, not Kaleido/MTK measurements.

**Other timing data points:**
- KOReader: an effective `WAIT_FOR_UPDATE_COMPLETE` "could block for ~150ms to north of 500ms, depending on the waveform mode" — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- KOReader: bumping UIManager's yield-to-EPDC to ~175 ms fixes highlight flicker on MTK — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)

**AUTO:**
- FBInk: AUTO lets the EPDC choose via histogram analysis, and FBInk swaps AUTO+flashing to GC16 — [FBINK_API](https://github.com/NiLuJe/FBInk/blob/master/fbink.h)
- The kernel has `AUTO_WAVEFORM_TABLE_CNT 25` (`hwtcon_def.h`) — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)

**Night/Eclipse modes:**
- Submitting GCK16 or GLKW16 automatically enables the driver's `night_mode` (timing/power behaviour) via `enable_night_mode_by_wfm`, and any other mode disables it again (`hwtcon_core_submit_task`) — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)

### Inferences
- For video, the realistic choices are:
  - **A2, PARTIAL:** about 120 ms class, so roughly 5–8 fps if frames don't overlap in flight. Binary only.
  - **DU, PARTIAL:** about 260 ms class, so roughly 3–4 fps. Still binary output, so only useful for "any → B/W" transitions.
- Every grey-capable mode (GL16, GC16, GLR16) and every colour mode (GCC16, GLRC16 FULL) is in the 450 ms+ class, so colour video is likely ≤2 fps.
- These fps numbers are extrapolations from the generic latencies above, not measurements.
- GLRC16 (REAGL colour, FULL, non-flashing) is the least-bad choice for slow, high-quality colour "slideshow" frames. GCC16 FULL flashes and is best used as a periodic cleanup.

### Gaps
- I found no published per-mode latency measurements for the Clara or Libra Colour (MTK hwtcon). Web searches turned up only reviews.
- How to measure on the device: FBInk's `wait_for_complete_kobo_mtk` logs "Waited %ldms for completion" (computed from the ioctl's remaining-jiffies return value against a 5000 ms timeout) — [FBINK_C](https://github.com/NiLuJe/FBInk/blob/master/fbink.c). The kernel's log at `TCON_LVL_USER0` also prints "upd interval=%dms" per SEND_UPDATE — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7) (`hwtcon_fb.c`). Run `fbink -W A2 ...` with verbose logging to time each mode.
- The waveform file's frame counts per mode and the panel frame rate are not visible in the source (the waveform is loaded from a file at runtime).

## hwtcon flags: dithering, CFA processing, FORCE_A2_OUTPUT, pen/video/regal

### Takeaway
`hwtcon_update_data` is `{rect{top,left,width,height}, waveform_mode, update_mode, update_marker, flags, dither_mode}`.

**Flags:**
- `USE_DITHERING=0x1`
- `FORCE_A2_OUTPUT=0x10`, plus `_WHITE=0x20` and `_BLACK=0x40` (pen mode)
- CFA mode packed in bits 0x7F00
- `CFA_SKIP=0x8000`

**dither_mode:**
- High byte selects the target depth: 0x1xx = Y8→Y4, 0x2xx = Y8→Y2, 0x3xx = Y8→Y1, and 0x10xxx = Y4→…
- Low byte selects the algorithm: 0 = Q (quantise only), 1 = B (Bayer/ordered), 2 = S (Floyd-Steinberg-like).

Dithering is done by the MTK MDP hardware block. CFA colour mapping is done on the CPU in two kernel threads using E Ink's binary blob. There are no dedicated "video" or "regal" request flags; REGAL is implied by the waveform (GLR16, GLRC16, GLKW16).

### Cited Findings

**Struct and flag values (from FBINK_H, which credits "<linux/hwtcon_ioctl_cmd.h>" from the Kobo kernel):**
- `HWTCON_FLAG_USE_DITHERING 0x1`
- `HWTCON_FLAG_FORCE_A2_OUTPUT 0x10` ("Mainly used for pen updates, requires HWTCON_WAVEFORM_MODE_A2")
- `HWTCON_FLAG_FORCE_A2_OUTPUT_WHITE 0x20`, `HWTCON_FLAG_FORCE_A2_OUTPUT_BLACK 0x40`. The header's comments look swapped ("Black pen" on WHITE), and it says "Pen color is auto-detected if only HWTCON_FLAG_FORCE_A2_OUTPUT is provided".
- `HWTCON_FLAG_CFA_FLDS_MASK 0x00007f00`
- `HWTCON_FLAG_CFA_SKIP 0x00008000` ("Disables CFA processing, leading to B&W rendering")
- Source: [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)
- KOReader's copy has the same values in decimal: 1, 16, 32, 64, CFA_EINK_G1=256, CFA_EINK_G2=1536, CFA_SKIP=32768, `TEMP_USE_SENSOR=0x100000` — [KOR_H](https://github.com/koreader/koreader-base/blob/master/ffi/mxcfb_kobo_h.lua)

**CFA per-update flags:**

| Flag | Value | Kernel CFA_MODE |
|---|---|---|
| G1 (EINK_NORMAL) | 0x100 | 1 |
| AIE_S4 | 0x200 | 2 |
| AIE_S7 | 0x300 | 3 |
| AIE_S9 | 0x400 | 4 |
| G0 (desaturate) | 0x500 | 5 |
| G2 | 0x600 | 6 |
| NTX | 0xA00 | 10 |
| NTX_SF ("simple fast color mapping") | 0xB00 | 11 |

- Global default ioctls: `HWTCON_SET_CFA_MODE _IOW('F',0x50,uint32_t)` and `HWTCON_GET_CFA_MODE _IOW('F',0x51,uint32_t)`. The default mode is EINK_NORMAL (G1) and is used when no CFA flag is set — [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)
- The kernel also exposes a `cfa_mode` sysfs attribute on the fb device (`hwtcon_fb.c`, `DEVICE_ATTR(cfa_mode)`) — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)

**What the CFA modes do:**
- Per FBInk: the "S" (AIE) variants "affect more things than plain saturation (contrast? intensity?...)", giving "polarization & clipping effects", and "rarely look good" but are the most vibrant. G2 "Boosts saturation without being too destructive" and "roughly matches a 50% HSP sat boost". NTX and NTX_SF "look like test implementations by NTX" — [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)
- KOReader sets `CFA_PROCESSING_FLAG = HWTCON_FLAG_CFA_EINK_G2` on colour devices (0 if the user enables `no_cfa_post_processing`). It ORs that flag in only on Kaleido waveforms (GCC16 and GLRC16), and only when the update is "dithered" (image content) and colour is enabled. Plain UI refreshes stay non-CFA "in order not to … slow down the FM" — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- KOReader issue #11756 (NiLuJe) confirms G2 ≈ 50% saturation boost and that software saturation boosting beyond about 50% "starts actively murdering content by eating contrasts". Yellows are nearly absent, reds are best, greens are "somewhat salvageable", and blues are weak. Nickel "doesn't even _dither_ anymore on color panels". The software HSP boost is "a ~100ms pass because floating point" — [koreader#11756](https://github.com/koreader/koreader/issues/11756)

**Where CFA work happens:**
- CFA mapping (E Ink's `libEink_Kaleido`, functions `eink_color_mapping_Gain` with gain 0/1/2 and `eink_color_mapping_AIE` with S4/S7/S9 tables, shipped as `EInk_Kaleido_v2308_render.o_shipped`) runs on the CPU. It uses two kernel threads, `kthread_bind`'d to CPU1 and CPU0, and converts the RGBA/ARGB region to a Y8 subpixel image (`drivers/misc/mediatek/cfa/cfa_driver.c`; `cfa_convert_threads = 2` in `hwtcon_fb.c`) — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)
- FBInk: "on a color panel @ 32bpp, unless you explicitly request CFA_SKIP, *every* refresh implies CFA processing … if the two CPU cores are online, the CFA processing is spread across two kernel threads, but the performance impact is hard to measure with the naked eye" — [FBINK_C](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)

**When CFA applies:**
- Kernel `hwtcon_core_use_cfa_color_mapping()` and `hwtcon_mdp_need_cfa()` return 0 (no CFA) if any of these hold:
  - the panel is B/W
  - the fb source format is Y8 (8bpp)
  - `CFA_SKIP` is set
- Otherwise CFA is on if a per-update CFA flag is set, or if the global cfa_mode > 0 (default G1 = 1).
- Source: [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7) (`hwtcon_core.c`, `hwtcon_mdp.c`)

**Dither modes** (`enum hwtcon_dithering_mode`):

| Algorithm | Y8→Y4 | Y8→Y2 | Y8→Y1 | Y4→Y2 | Y4→Y1 |
|---|---|---|---|---|---|
| Q ("Quantize only?") | 0x100 | 0x200 | 0x300 | 0x10200 | 0x10300 |
| B ("Bayer? (i.e., Ordered)") | 0x101 | 0x201 | 0x301 | 0x10201 | 0x10301 |
| S ("Floyd-Steinberg?") | 0x102 | 0x202 | 0x302 | 0x10202 | 0x10302 |

- Y8_Y4_S is the default. FBInk notes "It's easy enough to swap from Y4 targets to Y1 targets: just add 0x200" for A2/DU — [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h); [FBINK_C](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)
- The kernel passes `dither_mode` straight to the MDP (`easy_mtk_mdp_func_v2`) only when `flags & HWTCON_FLAG_USE_DITHERING`. For `MDP_DITHER_ALGO_Y8_Y1_{Q,B,S}` it switches the MDP output to `V4L2_PIX_FMT_Y1_M1`; otherwise the output is Y4 (`hwtcon_mdp.c`). Dithering is therefore hardware (MDP), not CPU — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)
- KOReader on MTK: when dithering, it uses `Y8_Y1_S` for DU and `Y8_Y4_S` for everything else. It notes "We only use A2 for the virtual keyboard, and Nickel forgoes dithering in that context" — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- Plato on MTK: dithered A2 gets `Y8_Y1_S`, other dithered updates get `Y8_Y4_S`. Its "FastMono" mode is A2 + `HWTCON_FLAG_FORCE_A2_OUTPUT` (PARTIAL) — [PLATO](https://github.com/baskerville/plato/blob/master/crates/core/src/framebuffer/kobo1.rs)
- FBInk clears FORCE_A2_OUTPUT whenever dithering is requested ("FIXME: That combination might actually be viable here...") — [FBINK_C](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)

**CFA_SKIP with A2/DU at 32bpp is broken:**
- KOReader has a commented-out block that would add CFA_SKIP on A2/DU, with the note: "that leads to... interesting... results when used @ 32bpp... The driver seems to have trouble choosing the right working buffer, so you get to see a lot of weird crap" — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)

**No per-update inversion or night-mode flag:**
- There is no per-update "invert" or "nightmode" flag on Kobo MTK. Global HW inversion is done with `echo "night_mode 4" > /proc/hwtcon/cmd` (0 = off), which is what KOReader's `setHWNightmode` does — [KOR_DEV](https://github.com/koreader/koreader/blob/master/frontend/device/kobo/device.lua)
- The `HWTCON_SET_NIGHTMODE _IOW('F',0x26,int32_t)` ioctl is described as one-way/broken — [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)

**Swipe and halftone are Kindle-only:**
- Swipe animation (`MTK_EPDC_FLAG_ENABLE_SWIPE`), halftone and `MXCFB_SET_UPDATE_FLAGS_MTK` ("fast mode") exist only in the **Kindle** MTK driver path (`refresh_mtk`, `refresh_kindle_mtk`), not in Kobo hwtcon — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua); [FBINK_C](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)

### Inferences
- **Mono video, best speed:** waveform A2 (6), PARTIAL (0), `flags = HWTCON_FLAG_USE_DITHERING (0x1)`, `dither_mode = 0x302` (Y8→Y1 error diffusion) or `0x301` (Y8→Y1 ordered).
  - Ordered/Bayer is likely better for video: it has no frame-to-frame "crawling" error-diffusion patterns, so it causes fewer pixel flips and less ghosting.
  - Alternatively use A2 + `FORCE_A2_OUTPUT (0x10)` without dithering for pure threshold output.
- **CFA overhead:** to avoid the CPU CFA pass on every A2 frame, prefer an 8bpp (Y8) source format (see the bpp section). On 32bpp the CFA_SKIP route is reported as glitchy by KOReader.
- **Colour frames:** GLRC16 (11) + FULL with `CFA_EINK_G2 (0x600)`, matching KOReader's choice. Add USE_DITHERING with `Y8_Y4_S (0x102)` or ordered `0x101`. KOReader and Plato both dither colour images with S.
- **AIE S4/S7/S9:** likely too destructive for video.
- **Source vs hardware dithering:** dithering in the source image (e.g. ordered dither to the 16-level palette in the decoder) and passing through with no HW dither is an alternative. The HW MDP dither costs no CPU, though.

### Gaps
- The exact semantics of "Q" (quantise without dither?) and whether "S" is true Floyd-Steinberg are FBInk's guesses (marked with "?" in the header).
- Whether FORCE_A2_OUTPUT is faster than plain A2, and whether it bypasses CFA, is undocumented.
- How DU or A2 output interacts with CFA processing at 32bpp (whether any colour survives a binary waveform) is not documented anywhere I found. The kernel always feeds the CFA Y8 result into MDP quantisation, so colour under A2/DU is presumably reduced to a binary subpixel pattern. This is unverified.

## Concurrency: how many in-flight updates, collisions, alignment, and whether small partials are faster

### Takeaway
The hwtcon pipeline has 63 waveform LUTs (MAX_LUT_REGION_COUNT = 63), so up to about 63 non-overlapping regions can be driven concurrently. The task queue holds up to 1000 items, and wait ioctls time out at 5 s.

Overlapping an update with a region still in flight causes a pixel-level LUT collision. The collided pixels are re-queued as a new **PARTIAL** task, and its waveform is **auto-reselected** as GL16/GC16, or GCC16 if CFA is active. That makes overlapping fast frames slow and grey-ish.

Queued tasks waiting for the pipeline are merged when one region contains another and the mode, waveform and regal settings match. In effect the driver drops stale frames.

Alignment: KOReader enforces 16-pixel alignment on MTK because of a driver off-by-one. Smaller regions mainly save MDP and CFA work; the waveform duration does not depend on region size.

### Cited Findings

**Capacity and timeouts:**
- `#define MAX_LUT_REGION_COUNT 63`, `LUT_BIT_ALL_SET 0x7FFFFFFFFFFFFFFF`, `HWTCON_MAX_QUEUE_ITEM 1000`, `HWTCON_WAIT_WF_LUT_RELEASE_TIMEOUT (5000)`, `HWTCON_TASK_TIMEOUT_MS 10000` (`hwtcon_def.h`). Collision LUT masks are two 32-bit words (`collision_lut_0/1`, `hal/hwtcon_pipeline_config.h`) — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)

**Collision handling** (`hwtcon_core_create_collision_task` in `hwtcon_core.c`). If the pipeline reports collision LUTs, the kernel creates a new task with:
- "force new task waveform mode to partial"
- region = collision region
- `flags = 0`
- `lut_dependency` = the colliding LUT mask

It then calls `hwtcon_core_auto_select_waveform_mode()`. That function picks GLRC16 (PARTIAL) or GCC16 (FULL) if the original used CFA plus REGAL, GCC16 if CFA without REGAL, and GL16 (PARTIAL) or GC16 (FULL) otherwise, with GCK16/GLKW16 in night mode — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)

**Merging:**
- Collision tasks merge with each other when regions intersect or contain one another and modes match (`hwtcon_core_insert_task_to_collision_task_list`).
- Normal queued tasks merge only on RECT_RELATION_CONTAIN with the same update_mode, regal_status, waveform_mode and regal_mode (`hwtcon_core_insert_normal_task_to_mdp_done_task_list`).
- Source: [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)

**collision_test is unimplemented:**
- The `collision_test` field of the marker struct is "Unimplemented, for good reason", and `HWTCON_WAIT_FOR_UPDATE_COMPLETE` actually takes a pointer to a plain `uint32_t` marker — [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)
- KOReader passes `uint32_t[1]` for both COMPLETE and SUBMISSION — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)

**ioctl numbers** (magic 'F'):

| ioctl | Definition | Decimal |
|---|---|---|
| SEND_UPDATE | `_IOW(0x2E, struct hwtcon_update_data)` | 1076119086 |
| WAIT_FOR_UPDATE_SUBMISSION | `_IOW(0x37, uint32_t)` | 1074021943 |
| WAIT_FOR_UPDATE_COMPLETE | `_IOWR(0x2F, struct hwtcon_update_marker_data)` | 3221767727 |
| SET_TEMPERATURE | `_IOW(0x2C, int32_t)` | 1074021932 |
| SET_PWRDOWN_DELAY | `0x30` | — |
| SET_PAUSE / SET_RESUME | `0x33` / `0x35` | — |
| GET_PANEL_INFO | `0x130` | — |

- Sources: [KOR_H](https://github.com/koreader/koreader-base/blob/master/ffi/mxcfb_kobo_h.lua); [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)
- The header says "WAIT_FOR_UPDATE_SUBMISSION … Backend support may not be entirely implemented" — [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)
- KOReader on non-Elipsa MTK waits for submission of the just-sent marker after PARTIAL non-DU/A2 updates (`wait_for_submission_after = true`) — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)

**Alignment:**
- KOReader on MTK sets `alignment_constraint = 16` and `dither_alignment_constraint = 16`: "there appears to be an off-by-one issue somewhere in the driver, so partial refreshes at exact coordinates will sometimes be cut-off one pixel short" — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- FBInk notes the same off-by-one and suggests multiples of 8 — [FBINK_C](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)
- KOReader also discards regions with w<=1 or h<=1 ("might murder some kernels") — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- The region must lie inside the panel or the update is rejected (`hwtcon_rect_contain_00` check in `hwtcon_fb_check_update_data_invalid`) — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)

**Power-down delay:**
- `HWTCON_SET_PWRDOWN_DELAY` defaults to 500 ms (`EINK_DEFAULT_POWER_DOWN_TIME 500`). The header says "-1 means never power down", but the kernel's ioctl handler rejects `delay_time < 0` with INVALID_PARAM (`hwtcon_fb_ioctl_set_power_down_delay_time`). So "never" can't be set through the ioctl; use a large positive value instead — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7); [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)
- KOReader writes `fiti_power 1` to `/proc/hwtcon/cmd` before refreshes to wake the PMIC, as Nickel does on touch — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)

### Inferences
- **Full-frame video (one region):** send frame N+1 only after `WAIT_FOR_UPDATE_COMPLETE(N)`. Otherwise in-flight pixels collide and get redrawn with GL16 or GCC16 (450 ms+ class, grey). This would also explain the "smear" when people blast A2 frames at e-ink.
- **Pipelining alternative:** split the screen into horizontal bands (multiples of 16 px). Update bands round-robin so that a band is only re-sent after its previous update completes. Up to 63 can be in flight. This pipelines MDP/CFA work against waveform playback.
- **Small regions:** they don't make a single waveform finish faster (the waveform length is fixed per mode and temperature). They do reduce MDP and CFA CPU time and allow more concurrency. Diff-based updates (only changed tiles, 16-px aligned) also reduce flicker.
- **Over-submitting:** if you submit faster than the hardware consumes, queued frames whose region is fully contained by a later identical-mode frame are merged, so the driver self-drops frames. Latency stays bounded only if you wait on submission.
- **Temperature:** `HWTCON_SET_TEMPERATURE` can force a temperature zone. On PocketBook and reMarkable, faking 24 °C lowers DU latency (KOReader comments). On Kobo MTK this is untested and risky for image quality.

### Gaps
- No measurement found of how many concurrent A2 updates the MT8113 sustains before MDP or CFA becomes the bottleneck.
- No published fps measurements for any video or animation attempt on the Clara or Libra Colour (web searches for video, Bad Apple or Doom on Kobo Colour found nothing).

## Kaleido 3 specifics: colour resolution, saturation under DU/A2, ghosting cleanup

### Takeaway
Kaleido 3 is a colour-filter array over a 300 ppi greyscale E Ink film:
- 300 ppi in B/W, 150 ppi in colour
- 4096 colours (16 levels per channel), 16 greys
- about 30% more saturated than Kaleido Plus

In the Kobo driver, colour is produced by E Ink's CFA mapping library converting RGB to a Y8 subpixel image. Colour is only "tuned" under GCC16 and GLRC16. A2 and DU are binary and will at best give a dithered subpixel pattern. No official ghosting-cleanup cadence exists; the KOReader and AGENTS.md conventions are a flash (GC16, or GCC16 for colour) every N updates.

### Cited Findings
- E Ink's Kaleido 3 page: 150 ppi colour (up from 100 ppi on Kaleido Plus), 300 ppi B/W, 4096 colours, 16 grey levels, about 30% higher saturation than Kaleido Plus, ComfortGaze front light. It claims "animations and videos" capability but gives no response-time figure — [E Ink Kaleido 3](https://www.eink.com/brand/detail/Kaleido3)
- Clara Colour: 6" Kaleido 3, 1448×1072, 300 ppi B/W and 150 ppi colour — [the-ebook-reader review](https://blog.the-ebook-reader.com/2024/05/20/kobo-clara-colour-review-with-video-demo/)
- FBInk device quirks for the Clara Colour (ID 393, "Spa Colour", "Mark 12"):
  - hasColorPanel, isMTK, hasEclipseWfm
  - `canHWInvert = false` ("not via update flags, it's a global state")
  - screenDPI 300
  - rotation quirk NTX_ROTA_CCW_TOUCH, map {UR:3, CW:2, UD:1, CCW:0}
  - Source: [FBINK_DEV](https://github.com/NiLuJe/FBInk/blob/master/fbink_device_id.c)
- The CFA library takes `rotate`, the panel CFA rotation (`hw_tcon_get_cfa_panel_rotate`) and the EPD type (CFA type 1 → `EPDFB_DC_FLAG_OFB_CFA_G4`, type 2 → `CFA_G4_2`) (`cfa_driver.c`). So the CFA subpixel layout is panel-specific and handled in-kernel; userspace supplies plain RGB at full 1072×1448 — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)
- In the MDP path for CFA updates, the source is the CFA's Y8 output and the destination is `V4L2_PIX_FMT_Y4_M0` ("cfa use y8 as input"). When CFA is skipped or cfa_mode is 0, the MDP converts the fb format directly (`hwtcon_mdp.c`) — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)
- KOReader notes that highlight flicker on MTK "doesn't happen when CFA processing is disabled … so I guess this all comes from the CFA processing" — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- KOReader issue #11756: saturation-boost proof-of-concept builds accumulated saturation with each refresh (ghosting-like). The colour gamut is weak in yellow and blue — [koreader#11756](https://github.com/koreader/koreader/issues/11756)
- Goodereader describes Kobo's colour "FastGLR" behaviour as a hybrid A2-style update, but gives no numbers. This is a qualitative review claim — [goodereader](https://goodereader.com/blog/?p=379597)
- FBInk's A2 guidance: "Consider bracketing a series of A2 refreshes between white screens to transition in and out of A2 … non-flashing GC16 for the in transition, A2 or GC16 for the out transition". A2 "From B&W to B&W … On-screen pixels will be left as-is for new content that is *not* B&W" — [FBINK_API](https://github.com/NiLuJe/FBInk/blob/master/fbink.h)
- Project convention (kobotools AGENTS.md): use `"full"` about every 10 moves to clear ghosting (local file `/home/viktor/Documents/kobotools/AGENTS.md`; not an external source).

### Inferences
- Effective colour detail is about 536×724 colour "pixels" (half of 1072×1448 linearly, per the 150 vs 300 ppi spec). Downscaling colour video to about 536×724 (or rendering at 1072×1448 with soft chroma) wastes nothing. Luma detail can stay at full resolution.
- **Under A2/DU**, expect essentially monochrome output. The CFA's Y8 subpixel pattern is quantised to 1 bit, so colour saturation collapses. Treat A2 video as B/W.
- **Quasi-colour video (very slow):** GLRC16 FULL with G2, about 1 fps or less.
- **Ghosting cleanup:** the safe pattern is to enter A2 from a clean frame (GC16 or GL16), then insert a full GC16 flash (GCC16 if colour) every about 10–30 A2 frames or on scene cuts. The cadence is a tunable heuristic; no source specifies it for Kaleido.

### Gaps
- No E Ink datasheet with Kaleido 3 waveform timings (A2/DU/GC16 frame counts, temperature dependence) is publicly available. The waveform comes from a per-panel file loaded by the driver.
- No source quantifies colour saturation retained under DU or A2.

## Night mode / inversion, framebuffer bpp (32 vs 8) and rotation impact on speed

### Takeaway
The Clara Colour framebuffer is 32bpp (ARGB32/ABGR32) by default. The bpp is set by the device tree, and `FBIOPUT_VSCREENINFO` cannot change it: the kernel forces bpp from `color_format`.

Switching to Y8 (8bpp) is possible through the sysfs attribute `mdp_src_format` (values `Y8`, `ARGB32`, `ABGR32`). At Y8 the kernel skips CFA entirely (no colour, no CPU CFA threads) and the userspace buffer is a quarter the size. That is the fastest path for mono video, but it is unverified on the Clara Colour and conflicts with KOReader's claim that later MTK devices "no longer allow switching to 8bpp".

Inversion is global only (`/proc/hwtcon/cmd night_mode 4`), applied by the MDP for free. Rotation is applied by the MDP in hardware.

### Cited Findings

**bpp is fixed by device tree, but switchable through sysfs:**
- `hwtcon_fb_check_rotate()` (called from `check_var`) overwrites `var->bits_per_pixel` from `hwtcon_device_info()->color_format`: 16 for RGB565, 32 for ARGB32, 8 for Y8. The device tree's `color_format` defaults to `EPD_COLOR_FORMAT_ARGB32` if absent (`hwtcon_driver.c`) — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7) (`hwtcon_fb.c`)
- `mdp_src_format_write` (sysfs `DEVICE_ATTR(mdp_src_format)`) accepts the names `Y8`, `ARGB32`, `ABGR32` (and `RGBA32`). For Y8 it sets `bits_per_pixel = 8`, `grayscale = 1`, `line_length = width`, `color_format = EPD_COLOR_FORMAT_Y8` — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7) (`hwtcon_fb.c`)
- KOReader: "For some mysterious reason, Eclipse waveform modes are completely broken outside of 32bpp. (This is no longer a concern on later devices, as they no longer allow switching to 8bpp at all)" — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- FBInk, by contrast: "if you really don't want color, we have a much better solution: just switch to 8bpp" — [FBINK_C](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)
- FBInk's Libra Colour notes say "unlike its later brethren, [the Elipsa 2E] *can* switch bitdepth" — [FBINK_DEV](https://github.com/NiLuJe/FBInk/blob/master/fbink_device_id.c)

**CFA cost by format:**
- CFA is skipped whenever the current colour format is Y8 (`hwtcon_core_use_cfa_color_mapping`, `hwtcon_mdp_need_cfa`) — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)
- At 32bpp KOReader detects a BGR layout (`red.offset ~= 0`) and enables "Kobo @ 32bpp BGR tweaks" — [KOR_DEV](https://github.com/koreader/koreader/blob/master/frontend/device/kobo/device.lua)

**Pixel-format speed (FBInk API docs):**
- "On a 32bpp fb, Gray will still be faster than RGB … the fastest codepath is Gray on an 8bpp fb … No such luck on 32bpp, because of a mandatory RGB <-> BGR conversion" — [FBINK_API](https://github.com/NiLuJe/FBInk/blob/master/fbink.h)

**Inversion:**
- `fbink_set_fb_info` grayscale=2 (GRAYSCALE_8BIT_INVERTED) at 8bpp "will automagically enforce HW inversion". On Kobo MTK, inversion is the global `invert_fb` flag. The MDP applies `invert_enable` during conversion (`hwtcon_core_invert_fb()` in `hwtcon_mdp.c`) — [FBINK_API](https://github.com/NiLuJe/FBInk/blob/master/fbink.h); [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)
- Procfs knob: `echo "night_mode 4" > /proc/hwtcon/cmd` on, `"night_mode 0"` off — [KOR_DEV](https://github.com/koreader/koreader/blob/master/frontend/device/kobo/device.lua); [FBINK_H](https://github.com/NiLuJe/FBInk/blob/master/eink/mtk-kobo.h)
- In night mode KOReader leaves Kaleido waveforms alone but swaps partial modes to GLKW16 (forced FULL) and flashes to GCK16 — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)

**Rotation:**
- The MDP is called with `rotate = hwtcon_fb_get_rotation() * 90`, so rotation is done in MDP hardware (`hwtcon_mdp.c`). NTX/NTX_SF CFA modes instead pass rotate to the CPU CFA routine — [KERNEL](https://github.com/kobolabs/Kobo-Reader/tree/master/hw/mt8113-libraC_vision7)
- The ioctl rectangle is in native (fb) rotation coordinates. KOReader converts with `getPhysicalRect` before SEND_UPDATE — [KOR_FB](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)

### Inferences
- **Mono video:** a Y8 framebuffer (sysfs `echo Y8 > /sys/class/graphics/fb0/mdp_src_format`; exact path assumed, not verified) gives:
  - 1.55 MB per frame instead of 6.2 MB (1072×1448)
  - no CFA kernel-thread work
  - direct grey writes from the decoder
- **Caveats:** Nickel and KOReader expect 32bpp, so restore `ARGB32` (or whatever was read back first) on exit. Eclipse modes reportedly break at 8bpp on the Elipsa 2E.
- **Staying at 32bpp:** write grey into all three channels. CFA still runs unless CFA_SKIP is set, and KOReader reports CFA_SKIP is glitchy on A2/DU at 32bpp. Setting the global default cfa_mode to 0 (NONE) with `HWTCON_SET_CFA_MODE` (or sysfs `cfa_mode`) during playback is another way to disable CFA without per-update flags. Untested.
- **Inversion and rotation:** both are effectively free (MDP). Keep the native rotation anyway, to avoid userspace rotate copies.

### Gaps
- It is unverified whether writing `Y8` to `mdp_src_format` works on firmware 4.4x Clara Colour kernels and whether it survives Nickel. The kernel snapshot is the published GPL tarball, and its exact firmware version is unknown.
- No measurements of CFA CPU time per full frame on the MT8113 (FBInk: "hard to measure with the naked eye").
