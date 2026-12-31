# What other e-ink projects do for moving pictures, and what kobotools could borrow

Research done 2026-12-31 for kt_youtube's two engines: **Native** (ktvdec → shared memory → `ktyt_eink.lua`)
and **Chromium** (screencast JPEG → LuaJIT decode → `ktyt_eink.lua`), on the Kobo Clara Colour
(MT8113, hwtcon, Kaleido 3).

This note builds on the three earlier notes in this folder and tries not to repeat them:
- `prior_art.md` covers gmplay-next, kindle-kdc, Modos Glider, Boox, Dasung, Bigme, Kaleido fps claims, and FBInk/KOReader basics.
- `mtk_hwtcon_waveforms.md` covers the Kobo hwtcon kernel: modes, flags, collisions, CFA and Y8.
- `frame_pipeline.md` covers CDP screencast, JPEG cost, decode-ahead and acks.

**Sources.** Everything here was read on the web or in source code cloned into a scratch folder: epdiy, waved, rmview,
goMarkableStream, reStream, kindlevncviewer, PaperTTY, Plato, and the PineNote `rockchip_ebc` driver.

**Labels.** Every claim is marked as one of:
- **[read]**: I read it in the source or on the page.
- **[summary]**: from a page summary or search result, not verified line by line.
- **[measured here]**: my own PC simulation (section 7).
- **[speculation]**: my own inference.

Nothing here was run on a Kobo.

**What the repo already does** (from `git log` and code). Several "others do X" ideas are already in kobotools, and
I mark them as done instead of re-proposing them:
- Flow mode: Modos-style per-block updates, with A2/DU for blocks in motion and a GLRC16 settle once they stop.
- Damage-based colour-reset flash: `since_flash += engine.changed`.
- 16-px alignment.
- Ordered HW dither for the mono modes, and Floyd–Steinberg ("S") for the CFA colour modes, because Bayer beats
  against the Kaleido grid.
- Persistent TurboJPEG decoder and early screencast acks.
- Native engine: Chromium only resolves the stream, and ktvdec decodes it with its own NEON scale/rotate/convert.

Two device measurements already in the git log matter for ranking:
- `7b0d070`: "Kobo-side work ~22 ms/frame of ~150, so the limit is Chromium's capture + encode" (Chromium engine, 240p).
- `98d5ef2`: 6.7 fps with Wait for panel.

---

## 1. Linux e-ink drivers that schedule updates in software (PineNote, reMarkable 2, ESP32)

### PineNote: `rockchip_ebc` (mainline-track DRM driver, Rockchip RK3566 EBC)
Read in `drivers/gpu/drm/rockchip/rockchip_ebc.c` on branch `branch_pinenote_6-12-11` of
[m-weigand/linux](https://github.com/m-weigand/linux) (driver © Samuel Holland). Background is the RFC cover letter,
[lore.kernel.org](https://lore.kernel.org/all/1790161.aHo8FjPgqx@archbook/T/), and the
[diff-mode patch](https://lists.infradead.org/pipermail/linux-rockchip/2022-April/031033.html).

**What it does [read]:**
- **Per-area, frame-numbered scheduling.** Each damage clip gets a `frame_begin`. A clip that overlaps an area
  *already being driven* waits until that area ends (`other_end + 1`).
- **Splitting.** The new clip is first split (`try_to_split_area`, at most `split_area_limit = 12` splits per
  scheduling call). The parts that don't overlap start now, and only the overlapping part waits. Code comment:
  "we would optimally want to split the new area into three parts that do not overlap with the already-started
  area, and one which is overlapping. The overlapping one will be scheduled for later, but the other three
  should start immediately."
- **Dropping.** An area that has not started yet and lies entirely inside another not-started area is dropped,
  because its content is superseded.
- **Diff mode.** `diff_mode` (on by default) makes the hardware "ignore the LUT and always send zeroes for pixels
  with unchanged values", so a flashing waveform doesn't flash unchanged pixels.
- **Damage-based auto-refresh.** `auto_refresh` with `refresh_threshold = 20`, measured "in screen area multiples".
  The [pinenote-tweaks user guide](https://pndeb.github.io/pinenote-tweaks/user_guide) suggests ~20 for document
  apps [summary].
- **Black & white mode.** `bw_mode = 1` is "2-level black&white with dithering", using a fixed 4×4 ordered
  `pattern[4][4]`, plus `bw_threshold`.
- **`prepare_prev_before_a2`**: "Convert prev buffer to bw when switching to the A2 waveform". The driver makes
  the *previous* state black and white before running A2, because A2 is defined only from B/W to B/W.
- **Override knobs.** `temp_override` and `dclk_select` (200 or 250 MHz pixel clock).

**For kobotools:**
- On Kobo, the kernel does the scheduling (hwtcon) and turns collisions into a slow auto-selected GL16/GLRC16 task
  (`mtk_hwtcon_waveforms.md`). PineNote shows what userspace has to imitate: never send over an in-flight area,
  send the free parts now, and keep the busy part for later. Flow's `g.busy[i]` / `g.dirty[i]` already do this per
  32-px block, so this is **validation, not a new idea**.
- `prepare_prev_before_a2` *is* new for us. See idea #3 in section 8.

### reMarkable 2: waved (userspace "SWTCON" replacement) and rm2fb
[matteodelabre/waved](https://github.com/matteodelabre/waved) is a prototype userspace driver. It generates every
panel frame on the CPU from the WBF waveform file. Source read in `lib/display.cpp` / `display.hpp`.

**What it does [read]:**
- One generator thread takes the next queued update. While the queue holds more updates *with the same mode*, it
  merges them into one bounding box with overlaid intensities (`merge_update`: "Two updates can be merged if they
  bear the same update mode").
- It double-buffers panel frames (`yoffset` page flip, waiting for the vsync of the previous frame).
- It can log per-update queue, dequeue, generate and vsync timestamps (`ENABLE_PERF_REPORT`), so you get a
  latency CSV.

**For kobotools:**
- Merging superseded same-mode work is what hwtcon already does for queued tasks.
- The idea worth borrowing is the **per-update latency log** (queue → submit → complete) as a test tool. See #8.
- [rm2fb](https://github.com/ddvk/remarkable2-framebuffer) is the shim that lets apps draw on the rM2 through that
  path; it is not a speed technique.

### ESP32 / parallel-bus panels: epdiy, 20 fps Bad Apple, 30 fps Game Boy
**epdiy** ([vroland/epdiy](https://github.com/vroland/epdiy)) [read in `src/highlevel.c`, `src/epdiy.h`]:
- `epd_hl_update_area` builds a per-pixel *difference image* (old and new nibble) plus `dirty_lines` /
  `dirty_columns`, and drives only rows and columns that changed.
- Modes include `MODE_DU`, `MODE_A2`, `MODE_GL16` and epdiy-only `MODE_EPDIY_WHITE_TO_GL16`, a fast mode that is
  valid only when starting from white.

**Tony Weston's Bad Apple** ([Hackaday, 2026-07-21](https://hackaday.com/2026/07/21/20-fps-on-e-paper-display-without-help/)) [summary]:
- **20 fps on a 960×540 panel** driven by a plain ESP32 (LilyGo / M5PaperS3).
- Self-calibrated waveforms that "move only the pigment particles needed for the next image", plus an MPEG-like
  frame difference. Commenters note visible ghosting.

**30 fps Game Boy on a Waveshare ESP32-S3 1.54"** ([Hackaday, 2026-10-14](https://hackaday.com/2026/10/14/tiny-e-paper-display-delivers-30-fps-of-game-boy-fun/)) [summary]:
- Each pixel gets "a 'budget' for up to 8 pulses depending on how much it needs to change".
- Pixels "aren't driven long enough to fully flip them if they're going only one shade lighter or darker".

**Wenting Zhang's e-ink Game Boy on the M5PaperS3** ([Hackaday, 2026-07-02](https://hackaday.com/2026/07/02/an-eink-esp32-based-gameboy/)) [summary]:
- "Partial refresh at up to 60 Hz" using his Modos/Caster techniques.
- 3× upscale to fake greys with black-and-white output.

**For kobotools:** all three reach high fps by **owning the waveform** (per-pixel pulse planning, the same family as
kindle-kdc in `prior_art.md`). On the Kobo the waveform comes from hwtcon's runtime-loaded file, and nothing
documents a safe way to replace it.

The FOSDEM 2026 talk "E-paper driving waveforms explained" (Alex Wenger,
[slides](https://archive.fosdem.org/2026/events/attachments/SK3Z3Q-epaper-driving-waveforms-explained/slides/267180/open_wave_1lskmqs.pdf))
warns that "Overdriving causes overshoot, ghosting, and stress" and stresses DC balance and VCOM [summary]. Custom
waveforms therefore stay in "do not do" (section 9).

## 2. Screen mirroring and VNC on e-readers (what they schedule and how they compress)

| Project | Direction | Refresh / transfer strategy | Numbers |
|---|---|---|---|
| [kindlevncviewer](https://github.com/hwhw/kindlevncviewer) (Kindle/Kobo, LuaJIT, KOReader's ancestor code) | PC → e-reader | **[read]** RFB rects are unioned into one bounding box for 150 ms (`waitRefresh`, then one `fb:refresh`). A full refresh is issued after `refreshFullAfterPixels` × screen area (default **2.0**) of accumulated updates. Optional `-dither_bw` ("speeds up display on eink, but looks ugly") switches to A2 fast / GL16 slow. | no fps given |
| [eink-vnc](https://github.com/everydayanchovies/eink-vnc) (Kobo Libra 2; Plato's renderer + rust-vnc) | PC → Kobo | [summary] "optimized for text based workflows … achieves a framerate of 30 fps"; "Do not use with fast changing content like videos" (wear warning) | 30 fps text |
| [PaperTTY](https://github.com/joukos/PaperTTY) (Raspberry Pi + IT8951 / Waveshare) | PC/VNC → panel | **[read]** `ImageChops.difference(...).getbbox()`, then one partial update of that box, and a full refresh every N updates. The IT8951 driver switches to a **1-bpp transfer with A2** when the image is pure B/W and aligned to 32×16 px. | — |
| [goMarkableStream](https://github.com/owulveryck/goMarkableStream) (reMarkable) | tablet → browser | **[read]** delta frames as runs of changed pixels; a gzip full frame when **>30 %** of pixels changed (`RK_DELTA_THRESHOLD = 0.30`); "about 10% of the CPU for a frame every 200 ms" | 5 fps default |
| [reStream](https://github.com/rien/reStream) (reMarkable) | tablet → PC | **[read]** raw framebuffer through lz4 over ssh, or netcat for "more fps and less load" | — |
| [rmview](https://github.com/bordaigorl/rmview) (reMarkable) | tablet → PC | **[read]** VNC from the tablet; optional ssh tunnel compression | — |
| [mxc_epdc_fb_damage](https://github.com/NiLuJe/mxc_epdc_fb_damage) (Kobo i.MX kernel module) | — | **[summary]** exposes every EPDC update as a `/dev/fbdamage` event, so a VNC server (rM-vnc-server) sends only damaged areas | — |
| Bad Apple on a Boox Max Lumi via HDMI ([finalrewind](https://finalrewind.org/projects/bad-apple)) | PC → Boox | [summary] "20-or-so FPS … quite smooth at the cost of visible ghosting" at 1400×1050 | ~20 fps |

**Takeaways:**
- Everyone uses (a) bounding-box or run deltas, (b) a switch to a cheap full frame once roughly 30 % or more has
  changed, and (c) area-accumulated cleanup.
- kobotools already does (c). Section 7 shows that during camera pans, 100 % of 32-px blocks change every displayed
  frame, so (b) matters: under heavy motion, per-block work buys nothing (idea #9).
- The other lesson is architectural: the **e-reader does almost no work**. It blits deltas that a strong machine
  prepared. That is idea #7 (a PC/bridge "pre-chewed" stream).

## 3. Commercial devices: what is known beyond `prior_art.md`

**Onyx Boox (Android, EpdController).** The unofficial SDK docs
([progressive-kiwi](https://progressive-kiwi.github.io/onyx-inking-unofficial-docs/epd-rendering.html)) [summary] list:

| Mode | Time per the docs | Notes |
|---|---|---|
| GC | ~700 ms | |
| A2 | "~20–30 ms" | |
| DU | ~120 ms | |
| REGAL | ~300 ms | |
| HAND_WRITING_REPAINT_MODE | ~30–50 ms | "Repaints only the changed region using a partial A2-like pass" |

The A2 figure is far below every other A2 figure we have (FBInk ~120 ms, PW4 measured 130–170 ms for a full
screen), so I treat these as SDK-documentation guesses, not measurements. The useful pattern is per-view default
modes plus pen-up repaint: Onyx renders fast A2 during motion and repaints the view in a quality mode when the
stroke ends. That is the same "hybrid settle" that Flow already does.

**Kindle "Pillow".** Pillow is Lab126's UI layer for system chrome and dialogs (a `pillowAlert` window role in the
Awesome WM layer table, [kindlemodding](https://kindlemodding.org/kindle-dev/awesome-window-manager)) [summary]. I
found **no evidence that Pillow is a rendering-speed technique**. The Kindle speed tricks are in the EPDC driver
(MTK "fast mode" flag, swipe and halftone), and `mtk_hwtcon_waveforms.md` already shows those are Kindle-only, not
Kobo hwtcon. Nothing to borrow.

**Hisense, Dasung, Bigme, Kindle Colorsoft.** I found nothing technical beyond what `prior_art.md` lists (vendor
fps claims only). Colorsoft reviews talk about reading, not video.

**Modos (2025–2026).** The Paper Monitor is now sold with a "75 Hz" claim
([Notebookcheck](https://www.notebookcheck.net/Modos-E-Ink-display-supports-impressive-75-Hz-refresh-rate.1080417.0.html)) [summary].
None of the pages I read say whether that is a scan rate or a full-transition rate. Same conclusion as
`prior_art.md`: it is per-pixel pipelining on an FPGA, not something hwtcon exposes.

## 4. Dithering for video: what the halftoning literature says (beyond Glider)

Rehman & Evans (UT Austin) studied **binary video halftones at 15–30 fps**, the e-paper case. Sources:
[EURASIP JIVP 2010](https://users.ece.utexas.edu/~bevans/papers/2011/video/index.html),
[IEEE TIP draft](https://users.ece.utexas.edu/~bevans/papers/2012/videohalftoning/VideoHalftoningIEEETIP2012Draft.pdf),
[PhD thesis](https://users.ece.utexas.edu/~bevans/students/phd/hamood_rehman/phd.pdf). [summary of the PDFs]:

- They name two artifacts: **flicker** (pixels toggling between frames while the content didn't change) and the
  **dirty-window effect** (a fixed pattern that seems to stay on the glass while the picture moves behind it).
- **Frame-independent ordered dither** with a 32×32 void-and-cluster (blue-noise) mask has the *lowest* flicker
  ("The lowest curve is for frame-independent ordered-dither (FIOD) halftone") and the *most* dirty-window effect.
  Frame-independent Floyd–Steinberg is the reverse.
- "Reduction of flicker can potentially introduce dirty-window-effect", so it is a trade-off, not a free win.
- Frame-dependent error diffusion (carrying state across frames) reduces flicker compared with independent
  diffusion.

**For e-ink**, flicker is the expensive artifact. Every toggled pixel is a pixel the waveform must drive: it adds
ghosting, it makes a block "changed" in Flow, and it occupies the region (collision risk). The dirty-window effect
is cosmetic. So the e-ink choice is ordered/blue-noise dither, which matches Modos' "Watching = FAST_MONO_BLUE_NOISE"
(`prior_art.md`). My simulation (section 7) puts numbers on this for our capture size.

**Spatiotemporal blue noise** (masks that change every frame so that their *average* over time is smooth) is made
for displays that integrate over time (LCD, path tracing). On e-ink it is a bad idea [speculation, from first
principles]: it maximises flicker by design. The same applies to Apple-style FRC temporal dithering. The Glider
USAGE note asks Mac users to disable FRC because "the host may continuously dither pixels and make the EPD update
more often than intended" (`prior_art.md`).

**Measured-palette dithering.** [epaper-dithering](https://pypi.org/project/epaper-dithering/0.6.3/) [summary] does
error diffusion in linear RGB against a *measured* palette (photograph full-screen patches and average 5+ samples),
with "tone compression" that remaps luminance into the panel's real range. It says reflective colours are "30-87%
darker than pure RGB". It has no Kaleido profile. Its relevance to us is calibrating the *pre-correction* we apply
before the kernel's CFA mapping. See #10.

## 5. Kaleido colour in motion: what is new

- I found no project that publishes a CFA-aware *software* dither running through a Kobo/Kindle kernel; the CFA
  mapping is E Ink's binary blob inside the kernel (`mtk_hwtcon_waveforms.md`).
- The repo comment in `ktyt_eink.lua` (device experience) says hardware **Bayer** dither on CFA modes "beats against
  the Kaleido colour-filter grid and shows as a dot screen", so colour modes use the "S" (diffusion) dither.
- **New angle [speculation]:**
  - Blue noise has no periodic component, so it should not form a moiré "dot screen" against the CFA grid the way a
    regular Bayer matrix does. That is the reason Glider builds CFA-adapted blue-noise and Bayer variants.
  - hwtcon has no blue-noise mode. A blue-noise mask can still be **added to the image as a threshold offset**,
    followed by the hardware's **quantise-only "Q"** mode (`dither_mode` 0x300, Y8→Y1) instead of "S" (0x302).
    Adding a mask and then thresholding *is* ordered dithering with that mask.
  - This would give the colour DU/A2 modes the low-flicker behaviour of ordered dither without the Bayer dot
    screen. This is idea #1; it needs a device test.

## 6. Streaming / producer side: alternatives to screencast JPEG for the Chromium engine

The device log says Chromium's capture plus JPEG encode is the Chromium engine's limit (`7b0d070`). Two techniques
other web-video tools use:

- **`requestVideoFrameCallback`** gives one callback per *presented video frame* with its media time
  ([web.dev](https://web.dev/articles/requestvideoframecallback-rvfc)) [summary].
- **`VideoFrame.copyTo()` with RGB conversion.** It "can convert pixel data to RGB pixel format … Previously the only
  possible way to achieve this was rendering the frame on a canvas". The blink-dev Intent to Ship estimated M126
  ([blink-dev](https://groups.google.com/a/chromium.org/g/blink-dev/c/4ZyzUn4meaY)) [summary]. A `rect` option
  (crop) exists in the spec. I found no scaling option.
- One measured comparison of canvas extraction in the browser ([javascript-video-processing-analysis](https://github.com/itsdevdom/javascript-video-processing-analysis))
  [summary]: 2D canvas `getImageData` ~6.1 ms vs WebGL readback ~3.6 ms per frame on a desktop. kobotools runs
  `--use-gl=disabled`, so only the 2D path applies.

**Idea #5:** when kt_youtube plays a *direct stream* in a plain `<video>` (not the embed),
`new VideoFrame(video)` → `copyTo({format:"I420"})` (or just the Y plane for grey modes) hands over the decoded
picture with no compositor readback, no JPEG encode and no JPEG decode.

It costs a transport: base64 through CDP, or a binary WebSocket/HTTP POST to a Lua listener. At 240p the Y plane is
~100 KB per frame, ~137 KB as base64.

It is speculative on three counts:
- whether a hidden or 1×1 `<video>` keeps decoding at full rate in headless-shell 150;
- the transport cost on the Kobo;
- the Native engine already avoids Chromium for direct streams.

So it only matters for videos where Native fails.

## 7. My PC simulation: how many pixels flip per displayed frame for each dither [measured here]

**Why.** Flips per frame are what the panel has to drive and what makes Flow blocks "changed". The goal was to put
numbers on sections 4 and 5 at our real capture size.

**Setup.**
- Scripts: `sim/dither_flip_sim.py` and `sim/make_pan_clip.py` in this folder (Python 3 + numpy + Pillow + `/usr/local/bin/ffmpeg`).
- Frames are scaled to **536×302 grey** (half-width capture), taking every 4th source frame (30 → 7.5 fps,
  ≈ `--every 4`).
- Clips. They are synthetic, because no real video can be downloaded here:
  - `pan.mp4`: 1/f-noise "landscape" with grain and a camera pan, x264 CRF 30.
  - The same clip after a JPEG q60 round trip (Chromium engine).
  - `zoom.mp4`: an ffmpeg mandelbrot zoom with temporal noise, x264 CRF 30. Its encode was cut off by a timeout,
    so only 94 frames, i.e. 24 displayed.
  - The repo's `h264_480p.mp4` (testsrc2: flat colours, moving bar). It stands in for cartoons and graphics.

**Methods.**

| Method | What it is |
|---|---|
| `fs` | Floyd–Steinberg per frame (≈ hwtcon "S", the colour-mode default) |
| `bayer4` / `bayer8` | Bayer ordered (≈ hwtcon "B") |
| `bn` | 64×64 void-and-cluster blue noise |
| `bn_hN` | blue noise with **hysteresis**: keep the previous bit wherever the pixel is within N/255 of its threshold |
| `dzN+…` | a per-pixel input dead-band of N grey levels before dithering |

**Metrics.**
- **flip %**: share of pixels whose bit changed since the previously displayed frame.
- **block %**: share of 32-px blocks with more than 2 % of their pixels flipped. This is the Flow-mode proxy.
- **blurred PSNR**: Gaussian σ = 1.2 px blur of the halftone against the blurred source. This is a crude "viewed from
  a distance" quality score, and it penalises hysteresis for showing slightly stale pixels.

| Clip | fs flip % | bayer4 flip % | bn flip % | bn_h8 flip % | bn_h16 flip % | dz6+bn flip % |
|---|---|---|---|---|---|---|
| pan (raw) | 47.2 | 10.9 | 11.0 | 7.6 | 5.1 | 10.9 |
| pan (JPEG q60) | 47.2 | 10.8 | 10.9 | 7.5 | 5.0 | 10.7 |
| zoom | 44.4 | 17.5 | 17.5 | 14.6 | 12.0 | 17.4 |
| testsrc2 (flat) | 35.6 | 1.95 | 2.04 | 1.53 | 1.19 | 2.00 |

| Clip | fs block % / PSNR | bayer4 block % / PSNR | bn block % / PSNR | bn_h8 block % / PSNR | bn_h16 block % / PSNR |
|---|---|---|---|---|---|
| pan (raw) | 100 / 35.0 | 100 / 28.5 | 100 / 28.4 | 100 / 27.6 | 100 / 25.5 |
| zoom | 99.6 / 35.2 | 85.7 / 29.7 | 85.6 / 29.7 | 82.9 / 27.7 | 81.2 / 24.6 |
| testsrc2 (flat) | 97.6 / 35.1 | 21.6 / 31.4 | 22.5 / 31.5 | 15.7 / 29.1 | 13.4 / 26.1 |

**What it shows (simulation only; the blurred-PSNR metric favours error diffusion, as expected):**
- **Error diffusion flips 2.5–18× more pixels per frame than any ordered dither** (35–47 % vs 2–17 %). On flat or
  cartoon content it marks **97.6 %** of blocks as changed, against **~22 %** for ordered. This is the cost the
  colour modes pay today by using "S" on CFA.
- **Blue noise vs Bayer:** same flip rate, and PSNR within 0.9 dB (blue noise ≥ Bayer 8×8). Blue noise is a *look* choice (no
  cross-hatch, and presumably no beat with the CFA grid), not a speed choice.
- **Hysteresis h = 8** cuts flips by **17–31 %** and changed blocks on flat content by **27 %** (21.6 → 15.7 %). It
  costs 0.8–2.4 dB of blurred PSNR. h = 16 cuts more but loses 3–5 dB, too much.
- **The input dead-band does almost nothing** (≤ 4 %): downscaling to 536 px already averages away grain and JPEG
  noise. Not worth doing.
- **During a camera pan every 32-px block changes on every displayed frame**, whatever the dither. A block
  scheduler cannot save anything there. Only whole-frame efficiency matters.

## 8. Ranked list: the 10 most promising ideas for kobotools

"Gain" says what would improve. Numbers come from section 7 or from cited sources; anything else is labelled as a
guess. Nothing has been measured on a Kobo.

**1. Blue-noise mask + hwtcon "Q" quantise for the colour fast modes (DU/A2 with CFA), replacing "S" diffusion.**
- *Source:* Rehman & Evans (ordered dither has the least flicker); Modos "Watching" = blue noise; the repo's own
  finding that Bayer makes a dot screen on CFA.
- *Gain:* sim: flips per frame 35–47 % → 2–17 %. Changed Flow blocks on flat content 98 % → ~22 %. Expected result is
  less ghosting, fewer busy blocks, and fewer colour-reset flashes needed. The fps gain is indirect: more blocks free
  per tick in Flow DU colour.
- *Risk:* medium.
  - The semantics of "Q" are FBInk's guess.
  - E Ink's CFA library may filter neighbouring pixels and smear the mask.
  - The mask amplitude has to be tuned against the G2 gain.
  - Needs a device A/B on a still gradient, then on motion.
- *Files:* `apps/kt_youtube.koplugin/ktyt_eink.lua` (`ditherFor`: a new `"bluenoise"` algo → low byte 0; mask add in
  `applyFX` for the Chromium engine); `native/ktvdec/ktv_conv.c` (add a tiled 64×64 mask in the NEON store loop;
  near-free); `apps/kt_youtube.koplugin/main.lua` (Dithering setting).

**2. Turn the kernel's CPU CFA pass off globally while a grey/mono mode plays** (`HWTCON_SET_CFA_MODE` 0 or the
fb `cfa_mode` sysfs attribute), and restore G1 on exit.
- *Source:* kernel reading in `mtk_hwtcon_waveforms.md`. CFA runs on every 32-bpp update "if a per-update CFA flag
  is set, or if the global cfa_mode > 0 (default G1 = 1)", in two kernel threads bound to CPU0 and CPU1. So today
  even `cfa = false` modes pay it. Mode 0 makes the MDP convert the fb directly, with no `CFA_SKIP` flag, which is
  the one KOReader saw glitch.
- *Gain:* frees kernel CPU on both cores for Chromium or ktvdec. The size is unknown: FBInk calls the cost "hard to
  measure with the naked eye" for UI updates, but video sends 5–10 updates/s.
- *Risk:* medium.
  - Untested whether mode 0 shows the same working-buffer glitch.
  - It **must** be restored on every exit path, including crashes, or Nickel stays grey. The launcher script should
    reset it too (not in this note's area).
- *Files:* `ktyt_eink.lua` (set on Engine start for `grey`/`cfa = false` modes, reset on stop); `main.lua` (close
  path); `launcher/claude-apps-kbmenu.sh` (safety reset; another helper's area).

**3. DU for the first fast update of a block that was settled in GLRC16/GLR16, then A2.**
- *Source:* PineNote's `prepare_prev_before_a2` ("Convert prev buffer to bw when switching to the A2 waveform"),
  FBInk's "A2: From B&W to B&W", and epdiy's `MODE_EPDIY_WHITE_TO_GL16` (fast modes valid only from a known start
  state).
- *Gain:* quality. Today Flow drives A2 from a 16-level settled state, so stuck greys and colour remnants are likely,
  and they need flashes. DU is defined as "any → B/W". It costs about +140 ms on that one update of that block
  (FBInk generic timings).
- *Risk:* low.
- *Files:* `ktyt_eink.lua` `presentFlow`. Add a per-block `g.settled[i]`: set it in the settle `send` callback and
  clear it in the fast one. (`g.hq[i]` means "needs a settle", not "is settled".) Then split `want` into a DU set
  (settled blocks) and an A2 set.

**4. Software 1-bit dither with hysteresis (h ≈ 8) for the mono/grey modes, hwtcon dither off.**
- *Source:* video-halftoning literature (frame-dependent halftoning reduces flicker) and the section 7 sim.
- *Gain:* sim: −17 to −31 % flips, −27 % changed blocks on flat content, −0.8 to −2.4 dB blurred PSNR. Exact bit
  diffs also allow exact changed-rectangles.
- *Risk:* medium.
  - Staleness / dirty-window effect.
  - Needs a previous-bit plane.
  - Moves work from the free MDP to the CPU: about one NEON compare per pixel in ktv_conv, which is cheap, but slower
    in Lua for the Chromium engine.
- *Files:* `native/ktvdec/ktv_conv.c` + `ktvdec.c` (new `y1`/`y8dith` output with hysteresis); `apps/kt_video.koplugin/ktvideo.lua`
  (format); `ktyt_eink.lua` (mode flag: `dither = nil` when pre-dithered).

**5. Chromium engine: grab decoded frames with `requestVideoFrameCallback` + `VideoFrame.copyTo` instead of
`Page.startScreencast`** (direct-stream `<video>` only).
- *Source:* WebCodecs RGB `copyTo` (Intent to Ship, est. M126); web.dev rVFC.
- *Gain:* removes compositor capture, Chromium's JPEG encode, base64-of-JPEG and TurboJPEG decode. Those stages are
  the measured bottleneck (~150 ms/frame at 240p per `7b0d070`), but how much of that 150 ms is capture and encode
  versus video decode is **unknown**.
- *Risk:* high.
  - Video decode still runs on the CPU.
  - A hidden video may throttle.
  - The raw transport costs something.
  - Only useful when Native can't play the video.
- *Files:* `ktyt_player.lua` (page JS, a CDP binding or a local socket); `main.lua` `frameTick`; `ktyt_eink.lua`
  (skip the JPEG decoder).

**6. A per-update latency log for both engines** (waved's `ENABLE_PERF_REPORT` idea): log the queue → submit →
complete time per rectangle with its waveform and area, written to a CSV in the playback report.
- *Gain:* none by itself. It turns every later A/B on the device (#1–#4, #9) into numbers instead of impressions,
  and it would finally give the real A2/DU/GLRC16 durations on MT8113, which `prior_art.md` says are unknown.
- *Risk:* low. Blocking waits must stay off the frame path, so log the wait only on the sampled frames.
- *Files:* `ktyt_eink.lua` (`rawSubmit`/`waitMarker` timestamps); `main.lua` (Playback report).

**7. Optional "pre-chewed" stream from the PC bridge** (kindlevncviewer / PaperTTY / goMarkableStream /
geekmaster / gmplay pattern).
- The PC fetches and decodes the video and does all the work at panel resolution: scaling, colour pre-correction,
  blue-noise dither with hysteresis, and changed-rectangle planning.
- It streams delta frames: runs or rectangles of 1-bit or 4-bit pixels, with a full frame above ~30 % change
  (goMarkableStream's rule).
- The Kobo only memcpys into the fb and submits the rectangles.
- *Gain [guess]:* Kobo CPU per frame drops to a memcpy plus ioctls, and the panel becomes the only limit. Expensive
  server-side tricks become possible, such as CFA-aware dither and motion-compensated temporal stability.
- *Risk:* high, architectural. It needs a PC or server running, Wi-Fi throughput, and a new protocol. It does not help
  when away from the PC.
- *Files:* `tools/cc-bridge.py` (another area), a new client in `apps/kt_video.koplugin`, and an engine choice in
  `main.lua`.

**8. Treat "whole-frame motion" specially: when more than ~70–90 % of blocks changed for a few frames, send one
bounding rectangle per frame** (PaperTTY / kindlevncviewer bounding box; goMarkableStream's >30 % → full frame).
- *Source:* sim: 100 % of blocks change on every displayed frame of a pan.
- *Gain:* fewer ioctls and fewer per-rectangle MDP/CFA passes (the code comment in `rawSubmit` already notes the
  per-rectangle cost). The size is unknown, and it may already be small if `mergeRects` produces few rectangles in
  pans. **Check the rectangle count first** (the `tiles_sent` stat).
- *Risk:* low.
- *Files:* `ktyt_eink.lua` `presentFlow` / `mergeRects`.

**9. Hysteresis-free blue noise for the mono modes** (cosmetic twin of #1). Replace hwtcon Bayer "B" with a
blue-noise offset + "Q".
- *Gain:* sim: no speed change (same flips, within 0.9 dB). Visually no cross-hatch, matching Modos' choice for video.
- *Risk:* low once #1 has validated "Q".
- *Files:* same as #1.

**10. Measured-palette pre-correction for the GLRC16 settle frames.**
- Photograph full-screen patches on the Kobo, fit a small 3D LUT or per-channel curves plus tone compression
  (epaper-dithering's method), and apply them before the kernel's CFA/G2 mapping, in place of today's fixed CSS-like
  FX.
- *Gain:* colour fidelity only, not speed. The existing per-video auto colour balance stays.
- *Risk:* low-medium. It needs a careful photo procedure, and the result depends on the light.
- *Files:* `ktyt_eink.lua` (`makeFX`/`applyFX`); `ktv_conv.c` if moved native.

**Expected order of payoff [speculation]:**
- #2 and #3 are the cheapest experiments.
- #1 has the largest measured effect in simulation.
- #6 should be done first, because it makes all the others measurable.

## 9. Considered and **not** recommended

- **Custom or short waveforms, per-pixel pulse drive** (kindle-kdc, Tony Weston's 20 fps, the 30 fps Game Boy).
  These give the highest fps anywhere, but hwtcon loads its waveform at runtime with no documented safe override.
  kdc hard-froze a PW4 (`prior_art.md`), and the FOSDEM 2026 talk warns of overshoot, stress, and damage at high
  temperature. The risk to the panel is not worth it.
- **Faking the panel temperature** (`HWTCON_SET_TEMPERATURE`, PineNote's `temp_override`) to get shorter
  waveforms. Same panel-stress argument. Unmeasured.
- **Spatiotemporal / FRC dither.** It maximises flips on e-ink (section 4).
- **Error diffusion for motion**, including on colour, if #1 works. 2.5–18× the flips (section 7).
- **Overdriving the same region before completion.** On hwtcon, collisions turn into slow GL16/GLRC16 tasks
  (`mtk_hwtcon_waveforms.md`). Already off by default since `98d5ef2`.
- **An input dead-band / temporal denoise before dithering.** ≤ 4 % fewer flips at 536 px (section 7).

## 10. Gaps

- The simulation is grey only, synthetic, and at one resolution. Real YouTube content (talking heads, static slides)
  probably sits between "testsrc2" and "pan", but this is unverified.
- I could not verify that hwtcon's "Q" mode is a plain threshold, or what E Ink's CFA library does spatially to a
  per-pixel offset. #1 and #9 depend on it.
- I could not find how much CPU the hwtcon CFA threads take per video update. #2's gain is unknown until it is
  measured (e.g. `top -H` kernel threads during playback).
- Several pages could only be read as summaries: Onyx docs, Hackaday articles, Rehman PDFs and blink-dev. Quotes from
  them are marked [summary].
- Not covered for lack of budget: InkBox OS, KOReader's own PicDocument/animated-GIF paths, and Hisense/Bigme SDKs
  (none public).
