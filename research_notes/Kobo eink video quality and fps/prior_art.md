# Prior art: video / fast-moving content on e-ink (Kobo, Kindle, Kaleido colour, commercial monitors)

Scope note: research done 2026-11-16. Sources read in full: the FBInk header and source (`fbink.h`, `fbink.c`, master), the Modos Glider README, USAGE.md and firmware (`fw/User/*.c/h`), and the gmplay-next and kindle-kdc READMEs (GitHub, fetched raw). The KOReader `ffi/framebuffer_mxcfb.lua` was read from the **local harness copy** (`harness/lib/koreader/ffi/framebuffer_mxcfb.lua`); the URLs below point at the upstream koreader-base file. Crowd Supply update pages returned 403. The Boox help "Refresh Modes" page returned 404. DisplayDaily was paywalled. Items marked "search snippet, not fetched" come from search-engine summaries and were not verified on the page.

## 1. Kobo / Kindle / KOReader / FBInk-style video and animation players: waveforms, dithering, resolutions, fps

### Takeaway
No public Kobo video player with published fps numbers turned up. The best documented current prior art is **gmplay-next** for jailbroken Kindles (Nov 2026). It uses FBInk with A2 and ordered dither at 360p and 12 fps sources. It gets ~5 fps when it waits for each refresh to complete and ~10 fps ("overdrive") when it waits only for *submission*. An experimental per-pixel pulse driver (kdc) reaches 10.9 new frames/s on a PW4. For the Kobo Clara Colour specifically, the FBInk and KOReader sources hold the most useful device facts:
- the hwtcon dither flags (Y8→Y4 / Y8→Y1, with quant-only, ordered and "S" variants);
- the CFA post-process modes;
- GLRC16/GCC16 being expected as FULL (flashing) updates;
- a 16 px alignment quirk;
- CFA processing being applied to every 32bpp refresh unless it is skipped.

### Cited Findings
**FBInk (NiLuJe), waveform semantics (generic header comments, not Clara Colour measurements)**
- WFM_A2: "From B&W to B&W, fast (~120ms), some ghosting… Will never flash." FBInk recommends bracketing a series of A2 refreshes between white screens to honour the "from B&W" requirement: "non-flashing GC16 for the in transition, A2 or GC16 for the out transition." — [fbink.h](https://github.com/NiLuJe/FBInk/blob/master/fbink.h)
- WFM_DU: "From any to B&W, fast (~260ms), some light ghosting… On-screen pixels will be left as-is for new content that is *not* B&W." GC16: "~450ms, high fidelity… If not [flashing], only changed pixels will update." GL16/REAGL: ~450ms. — [fbink.h](https://github.com/NiLuJe/FBInk/blob/master/fbink.h)
- "On mxcfb EPDC v1 (as well as all Kindle) & most MTK devices, REAGL & REAGLD generally expect to *always* be flashing. The same is also true for Kaleido-specific modes (GCC16 & GLRC16)." GCC16 is "for color image content on Kaleido panels"; GLRC16 is "for color highlights on text on Kaleido panels." — [fbink.h](https://github.com/NiLuJe/FBInk/blob/master/fbink.h)
- Kobo MTK refresh code: "the caller is responsible for honoring the expected wfm + mode pairings… REAGL, GLRC16 & GCC16 should always be paired with FULL… Except on the Elipsa 2E." — [fbink.c refresh_kobo_mtk](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)
- Kobo MTK hardware dithering is "handled as part of the image processing pass by the MDP". FBInk maps HWD_QUANT_ONLY to `HWTCON_FLAG_USE_DITHERING_Y8_Y4_Q`, HWD_ORDERED to `..._Y8_Y4_B`, and Floyd-Steinberg/default to `..._Y8_Y4_S`. "It's easy enough to swap from Y4 targets to Y1 targets: just add 0x200" for A2 and DU. It also clears `HWTCON_FLAG_FORCE_A2_OUTPUT` when dithering. (The source does not say what the "S" suffix stands for.) — [fbink.c](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)
- Nickel's own usage, as observed by NiLuJe: hardware dithering "appears to be the only form of HW dithering Nickel seems to use for now, for *some* of its A2 updates (e.g., mainly small UI highlights). It uses AUTO for larger UI highlights, and undithered A2 for virtual keyboard highlights." — [fbink.c](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)
- CFA post-processing: "on a color panel @ 32bpp, unless you explicitly request CFA_SKIP, *every* refresh implies CFA processing. But if you really don't want color… just switch to 8bpp… if the two CPU cores are online, the CFA processing is spread across two kernel threads, but the performance impact is hard to measure with the naked eye." The available CFA modes are AIE_S4, AIE_S7, AIE_S9, G0, G1, G2, NTX, NTX_SF and SKIP; the default "matches G1 (or whatever was set via HWTCON_SET_CFA_MODE)". FBInk only attaches the CFA flags when the waveform is GCC16 or GLRC16. — [fbink.c](https://github.com/NiLuJe/FBInk/blob/master/fbink.c), [fbink.h](https://github.com/NiLuJe/FBInk/blob/master/fbink.h)
- FBInk has a `saturation_boost` option ("Boost image saturation, in %. Useful on Kaleido panels. Only affects 32bpp"). It is implemented with Darel Rex Finley's HSP changeSaturation formula (alienryderflex.com/saturation.html). — [fbink.h](https://github.com/NiLuJe/FBInk/blob/master/fbink.h), [fbink.c](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)
- MTK Kobo off-by-one: "the effective refresh *may*… be cut off 1 pixel short… consider enforcing aligning refresh coordinates & dimensions to multiples of 8." — [fbink.c](https://github.com/NiLuJe/FBInk/blob/master/fbink.c)
- The default EPDC scheme is QUEUE_AND_MERGE: "the EPDC itself will attempt to bundle updates together". The wait ioctls are "a kind of vsync fence"; "With some waveform modes (mainly A2/DU), it'll return significantly earlier if the region's fb content hasn't changed." — [fbink.h](https://github.com/NiLuJe/FBInk/blob/master/fbink.h)
- FBInk's README mentions only a "doom" fire-effect demo "to stress-test the EPDC". The page gives no fps figures. — [FBInk README](https://github.com/NiLuJe/FBInk)

**KOReader (koreader-base `ffi/framebuffer_mxcfb.lua`; read from the local harness copy)**
- On Kobo MTK, KOReader sets: `waveform_a2 = A2`, `waveform_fast = DU`, `waveform_ui = AUTO`, `waveform_full = GC16`, `waveform_reagl = GLR16`, `waveform_color = GCC16`, `waveform_color_reagl = GLRC16`. It also sets `alignment_constraint = 16` and `dither_alignment_constraint = 16`, because "there appears to be an off-by-one issue somewhere in the driver… partial refreshes at exact coordinates will sometimes be cut-off one pixel short." — [framebuffer_mxcfb.lua](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- KOReader promotes to the Kaleido waveforms only when the `dither` flag is set (image content): REAGL partial → GLRC16, GC16 full → GCC16. "REAGL & Kaleido updates (almost) always need to be full", so it forces `UPDATE_MODE_FULL`. — [framebuffer_mxcfb.lua](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- Its CFA flag is `HWTCON_FLAG_CFA_EINK_G2` by default on colour Kobos, or 0 (≈ G1) when the user disables CFA post-processing. It is OR'ed only into Kaleido-waveform updates ("Boost saturation for CFA modes"). — [framebuffer_mxcfb.lua](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- Kobo MTK dithering: DU uses `HWTCON_FLAG_USE_DITHERING_Y8_Y1_S`; other waveforms use `..._Y8_Y4_S`. A commented-out experiment to set CFA_SKIP on A2/DU "leads to… interesting… results when used @ 32bpp… The driver seems to have trouble choosing the right working buffer, so you get to see a lot of weird crap." — [framebuffer_mxcfb.lua](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- KOReader waits for *submission* (not completion) after non-fast PARTIAL updates on MTK Kobos, and waits for completion after FULL updates. It notes flicker on vanishing highlights that "doesn't happen when CFA processing is disabled… so I guess this all comes from the CFA processing." — [framebuffer_mxcfb.lua](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)

**gmplay-next (Kindle, LamEnder, updated 2026-11-08; one author's numbers on one monochrome i.MX PaperWhite 4)**
- "Video uses the fast A2 black-and-white mode with ordered dithering. The UI uses 16-level gray." "the video's luma plane is scaled, dithered and rotated in one NEON-vectorized pass, into a back buffer while the screen is still busy with the previous frame." — [gmplay-next README](https://github.com/LamEnder/gmplay-next)
- "Overdrive waits only until the display controller has taken in the previous update (MXCFB_WAIT_FOR_UPDATE_SUBMISSION), not until it has finished." Measured on a PW4 at 360p: off (wait for complete) ~5 fps with no glitches; on (capped) ~10 fps with occasional glitches; max (uncapped) ~18–21 fps with frequent glitches. "Glitches happen where a refresh is overtaken by the next one." A full-screen B/W refresh takes "around 130–170 ms on a PaperWhite 4". — [gmplay-next README](https://github.com/LamEnder/gmplay-next)
- Recommended transcode: `fps=12, scale=-2:360, format=gray`, H.264 `-tune fastdecode` (CABAC and deblocking off, "~40% less CPU per frame"). "The screen shows at most ~11 frames/s (5 with plain refreshes)". In the author's test, 60 fps sources displayed at 1.8 fps, while 12 fps files displayed at "12.0 frames/s with no frames dropped". 480p costs "~65% more CPU; the screen dithers the picture anyway". MPEG-4 Part 2 uses about 35% less CPU than H.264. — [gmplay-next README](https://github.com/LamEnder/gmplay-next)
- Ghosting: an optional `-c SECS` does a "full flashing refresh every SECS seconds", and `-c 30` is suggested. Audio is the master clock, and video frames are dropped to keep up. — [gmplay-next README](https://github.com/LamEnder/gmplay-next)
- **kdc** (experimental, PW4 only): this is a "per-pixel pulse-drive display controller". It replaces the DU4 slot of a reloaded stock waveform with a few-frame "pulse" (fb 0x00 = pulse toward black, 0xFF = pulse toward white, other = hold). A userspace planner keeps per-pixel target/start/remaining-scans state and only pulses pixels that still need to move. "A pixel that changes target mid-way is retargeted". Measured on Bad Apple: FBInk A2 gave 4.6 new frames/s; kdc with overlapped planning gave 10.9 frames/s with "better contrast, less ghosting". A full-screen scan takes ~93 ms, "~45 ms is driver/PXP overhead"; "Smaller moving areas scan much faster (~33–65 ms)". Pulse-length table at 20 °C: 3 frames/scan gives ~13.6 scans/s and a ~390 ms full B↔W change; 1 frame/scan gives ~25 scans/s and ~590 ms. The author notes the risk of image retention, and a waveform reload with a size change "hard-froze a PW4". — [kindle-kdc README](https://github.com/LamEnder/kindle-kdc)
- kdc kernel findings for the Kindle i.MX driver: QUEUE_AND_MERGE reads the fb "when the update is *processed*" and may merge pending updates into their bounding box. WAIT_FOR_UPDATE_COMPLETE/SUBMISSION "block while holding fb_info->lock". "Partial GC16 is silently turned into GL16." — [kindle-kdc README](https://github.com/LamEnder/kindle-kdc)

**Older Kindle/Onyx community data (pre-2020; search snippets, not fetched)**
- geekmaster's Kindle video player: about 1.5 FPS on the DX/DXG, because updates block for ~600 ms. The transcoder uses an 8×8 ordered dither, and frames are pre-dithered, so playback is just unpacking into the framebuffer. A poster called 7.8 fps "smooth enough on eink". — MobileRead threads ([p=2072575](https://www.mobileread.com/forums/showthread.php?p=2072575), [p=2069867](https://www.mobileread.com/forums/showthread.php?p=2069867)), search snippet, not fetched
- An Onyx user on A2 video: "around 600 width is okay… 5 FPS". A 2023 post: A2 "still stands for the best refreshing mode for video, as X mode looses a lot of definition". — MobileRead ([p=4312593](https://www.mobileread.com/forums/showthread.php?p=4312593) / [p=4440008](https://www.mobileread.com/forums/showthread.php?p=4440008)), search snippet, not fetched; I could not tie each quote to an exact post

### Inferences
- The biggest cheap win on Kobo MTK is likely to pipeline on `HWTCON_WAIT_FOR_UPDATE_SUBMISSION` instead of `..._COMPLETE`, with a cap to avoid overtake glitches. On a PW4 this doubled fps (5 → 10). KOReader already uses submission waits on MTK Kobos, so the ioctl exists and behaves.
- Rendering at a low source resolution (360p or so) and frame-dropping to roughly 8–12 fps matches what every working player does. Decoding a 30/60 fps stream wastes CPU on frames the panel can never show.
- For the YouTube player's GLRC16 tiles and bands, the sources say GLRC16 (and GCC16) "expect to be flashing" and are forced to FULL by KOReader. A changed-tile GLRC16 PARTIAL path is therefore off-label. It could explain flashing, slowness, or driver promotion, and is worth testing against GLRC16+FULL on small regions or A2/DU for motion.
- Colour cannot survive true A2/DU (1-bit targets). Colour during motion therefore has to come either from a Y4 waveform (GLRC16/GCC16/AUTO/GC16 at 32bpp with CFA processing) or from 1-bit CFA-aware dithering (see section 3). CFA_SKIP on fast waveforms is known to produce garbage at 32bpp, according to KOReader.
- Align every refresh rectangle to 16 px (KOReader) or at least 8 px (FBInk) to avoid stale 1-px seams on rolling bands and tiles.

### Gaps
- I found no Kobo-specific video player, and no FBInk-based video demo with published fps. The FBInk README shows only the doom fire demo. Plato, InkBox and goMarkableStream were **not covered** for lack of budget.
- I found no measured A2/DU/GLRC16 durations for the Clara Colour's hwtcon. FBInk's ~120/260/450 ms are generic header numbers.
- kdc depends on lab126's `/proc/eink/waveform/source` reload. I found nothing showing that Kobo hwtcon has a runtime waveform-reload equivalent, so whether a kdc-style pulse driver can be ported to Kobo is **unknown**, and it carries panel-safety risk.
- reMarkable: only screen-capture tools turned up (reDump ~12–15 fps capture, reStream). These are capture rates, not panel playback, so they are excluded.

## 2. Commercial e-ink monitors and tablets (Dasung, Boox, Bigme, Hisense, Modos): publicly described algorithms

### Takeaway
Only Modos (Glider/Caster, open source) documents its algorithms in detail:
- per-pixel update state, so each pixel is its own update region;
- early cancellation and retargeting;
- hardware Bayer, blue-noise and error-diffusion dither;
- a hybrid mode that drives changing pixels in binary and re-renders still pixels in 16-level grey;
- an adaptive "auto-clear" that triggers a full clear after a threshold of accumulated changed pixels;
- a "Watching" (video) preset that is fast mono with **blue-noise** dither.

Boox (BSR), Dasung (Turbo) and Bigme (xRapid) publish only marketing descriptions: a GPU plus proprietary software, and speed/fidelity mode ladders.

### Cited Findings
**Modos Glider / Caster (open-source FPGA EPD controller)**
- Features listed: "Hardware bayer dithering, blue-noise dithering, and error-diffusion dithering with no additional latency"; "Hybrid automatic binary and 16-level grayscale driving mode"; "Latency-optimized binary and 4-level grayscale driving modes"; "Host software runtime controllable regional update and mode switching". — [Glider README](https://github.com/Modos-Labs/Glider)
- Firmware mode enum: `UM_MANUAL_LUT_NO_DITHER`, `UM_MANUAL_LUT_ERROR_DIFFUSION`, `UM_FAST_MONO_NO_DITHER`, `UM_FAST_MONO_BAYER`, `UM_FAST_MONO_BLUE_NOISE`, `UM_FAST_GREY`, `UM_AUTO_LUT_NO_DITHER`, `UM_AUTO_LUT_ERROR_DIFFUSION`. The user-facing presets are "Browsing" = FAST_MONO_BAYER (the default), **"Watching" = FAST_MONO_BLUE_NOISE**, "Typing" = FAST_GREY and "Reading" = AUTO_LUT_NO_DITHER. `FRAME_RATE_HZ` is 60. — [Glider fw/User/caster.h](https://github.com/Modos-Labs/Glider/blob/main/fw/User/caster.h), [fw/User/ui.c](https://github.com/Modos-Labs/Glider/blob/main/fw/User/ui.c), [fw/User/config.c](https://github.com/Modos-Labs/Glider/blob/main/fw/User/config.c)
- Per-pixel pipelining: a conventional controller "only accepts a new incoming image after the previous update is finished. The update usually takes about 100ms, translating to an image rate of 10Hz." Instead, "The Caster simply treats every pixel as an individual update region." — [Glider README](https://github.com/Modos-Labs/Glider)
- Early cancellation: "If a pixel changes before it's fully driven, instead of waiting for it to be fully driven, it's driven toward the requested input state, and the frame counter is updated depending on the newly calculated driving time." "By combining both… The tradeoff between framerate and contrast ratio is also no longer relevant." — [Glider README](https://github.com/Modos-Labs/Glider)
- Hybrid greyscale: "When the input image is changed, it switches to binary mode and does the update. When the image hasn't changed for a while, it re-renders the image in greyscale." — [Glider README](https://github.com/Modos-Labs/Glider)
- Per-pixel state cost: "a 16-bit state per pixel (for 2 sets of old pixel values and pixel-specific timer counters)". Throughput is 133 MP/s with dithering enabled and 280 MP/s with it disabled. (The README's feature list says ">200MP/s when disabled"; the spec list says 280 MP/s.) — [Glider README](https://github.com/Modos-Labs/Glider)
- Waveform notes: "There are no 16-level greyscale modes without flashing. The DU4 is the only greyscale mode that's non-flashing." "the waveform for GL16, GLR16, and GLD16 are identical… REGAL requires an additional algorithm on the host image processing and is not a technology based on tweaking the waveform." "Some commercial implementations allow users to reduce the frame count and/or alter the waveform playback speed, so the user can trade between contrast ratio and frame rate." — [Glider README](https://github.com/Modos-Labs/Glider)
- Adaptive auto-clear: modes Off/Adaptive/Fixed, fixed intervals of 1/5/15 min, and Adaptive thresholds "Sometimes"/"Occasionally"/"Often". The base thresholds are 25,000,000 / 7,500,000 / 2,500,000 accumulated damage units, scaled by panel pixel count relative to 3200×2400. When accumulated damage passes the threshold, the controller clears and resets the counter. (The damage-counter units are presumably changed pixels, but I did not verify this in caster.c.) — [Glider fw/User/autoclear.c](https://github.com/Modos-Labs/Glider/blob/main/fw/User/autoclear.c), [config.h](https://github.com/Modos-Labs/Glider/blob/main/fw/User/config.h)
- USAGE note: on ARM Macs, install StillColor to disable FRC (temporal) dithering, "otherwise the host may continuously dither pixels and make the EPD update more often than intended." — [Glider USAGE.md](https://github.com/Modos-Labs/Glider/blob/main/USAGE.md)
- Good e-Reader reports Modos as saying the "Video mode will allow for a refresh rate of 60 fps thanks to the pipeline controller design". This is a vendor claim. The shipping firmware names the video preset "Watching" and scans at 60 Hz. — [Good e-Reader](https://goodereader.com/blog/?p=380228) (search snippet, not fetched)
- Tom's Hardware's hands-on says Modos' blue-noise dithered mode "is also best for video playback, though certainly not optimal", and that Bayer and blue-noise make photos look better but text "a bit less sharp". — [Tom's Hardware](https://www.tomshardware.com/uk/monitors/portable-monitors/hands-on-with-modos-tech-13-3-inch-e-paper-monitors) (search snippet, not fetched)

**Boox (BSR / refresh modes)**
- Boox describes BSR only in general terms: "a series of powerful hardware and software". Its modes are HD ("least ghosting"), Balanced, Fast ("Subtle ghosting may occur") and Ultrafast ("Though some detail would be lost it enables you to watch videos"). It gives no fps. — [Boox BSR blog](https://shop.boox.com/en-au/blogs/news/boox-super-refresh-bsr-technology)
- ewritable: BSR (2022) "combined a dedicated GPU… with proprietary software". The Go Color 7 (Kaleido 3) has no BSR, so third-party apps run less smoothly. — [ewritable fast refresh guide](https://ewritable.net/guides/fast-refresh-technology/), [ewritable Go Color 7](https://ewritable.net/brands/boox/tablets/boox-go-color-7/)
- A user report (ledstrain) says the fast modes use only pure black and white, with greys made entirely by dithering. It suggests disabling "Display Enhancement" so the dither stops moving on static content. — [ledstrain.org](https://ledstrain.org/d/3189/8) (search snippet, not fetched)

**Dasung**
- Notebookcheck on the Paperlike 253: the Turbo demo video is "too jittery to be enjoyable". — [Notebookcheck](https://www.notebookcheck.net/Dasung-wants-to-save-your-eyes-with-their-25-3-inch-Paperlike-253-e-ink-desktop-monitor.512596.0.html) (search snippet, not fetched)
- Dasung Paperlike 103 (10.3", 1874×1404, black and white) is marketed at "60 hertz refresh rates"; Dasung's 25-inch B&W runs at a "choppy 33 hertz". — [invidis / Sixteen:Nine](https://invidis.com/sixteen-nine/2025/01/23/chinese-manufacturer-finds-a-way-to-get-video-running-smooth-ish-on-e-paper-displays/)
- Paperlike Color (25.3", Kaleido 3, 3200×1800): uses "Turbo Ultra-speed Refresh tech". No modes, fps or dithering are described. — [The eBook Reader](https://blog.the-ebook-reader.com/2023/09/12/new-paperlike-color-first-monitor-with-color-e-ink-video/)

**Bigme, Hisense** (vendor claims only; search snippets, not fetched)
- Bigme xRapid: about 15 fps (inkNote Color+ era), "53fps" claimed on the HiBreak Plus (up from 43), 30 FPS claimed on the B13 monitor, and up to 60 FPS on the B251 Pro in a special fast mode that may reduce contrast and colour. — [Bigme / Igor'sLAB B251 Pro](https://www.igorslab.de/en/bigme-b251-pro-253-inch-color-e-ink-monitor-60-fps/), [washinmura press release](https://aeo.washinmura.jp/ai/shenzhen-dawo-cloud-reading-and-writing-technology-co-ltd/en/news/2026-04-06-communication-reading-and-productivity-c)
- Hisense A9 / A5 Pro CC: "Smooth"/"Speed" modes, plus an X-Mode equivalent that makes video "a reality". No fps given. — [Good e-Reader](https://goodereader.com/blog/e-paper/key-specs-revealed-on-the-new-hisense-a9-e-ink-smartphone)

### Inferences
- The techniques we can copy in software on Kobo, from Glider:
  1. **blue-noise** ordered dither for video. It is static per pixel, so unchanged areas don't toggle, unlike temporal or error-diffusion dither, which shimmers.
  2. **hybrid** drive: fast 1-bit for regions that are changing, then a single greyscale or colour "settle" refresh of a region once it has been still for N frames.
  3. **damage-accumulated auto-clear**: count changed pixels and issue a GC16/GCC16 full flash after roughly 1× (or a configurable multiple of) the screen area has changed, instead of every N frames.
- Per-pixel early cancellation is hardware-only on Glider. On Kobo, the nearest approximation is submission-pipelined (overdrive) updates; whether hwtcon retargets in-flight pixels is unknown.
- Error-diffusion dither suits stills, but across frames it spreads changes to pixels that didn't need to change, which inflates the changed-tile area. Ordered or blue-noise dither keeps the diff sparse, which suits a changed-tile updater.

### Gaps
- BSR, Dasung Turbo, Bigme xRapid and Hisense internals (waveform truncation? GPU dither type?) are **unpublished**. I found no technical description beyond marketing.
- I found no independent fps measurements for any Boox, Dasung, Bigme or Hisense mode.
- The Crowd Supply technical posts ("A Technical Deep Dive Into Glider", "Developer Kit API Demo") returned 403. I relied on the GitHub README and firmware instead.

## 3. Colour e-ink (Kaleido 3 / Gallery 3) video: keeping colour in motion, typical fps, saturation tricks

### Takeaway
Kaleido is a CFA over a greyscale Carta panel, so its driving speed equals greyscale speed. Colour depends on reaching intermediate grey levels under each colour filter: 16 levels gives 4096 colours, and binary gives 8 colours. E Ink quoted Kaleido 3 at ~8–9 fps for video; Kaleido 4 is claimed at up to 18 fps. Colour in fast modes is preserved by:
1. using a 4-bit colour waveform (GLRC16/GCC16) with CFA post-processing; or
2. CFA-aware dithering to 1-bit per sub-pixel, which gives 8 colours plus spatial dither, using a kernel that diffuses error only to same-colour pixels;

with a saturation boost and a low-pass pre-filter before the CFA sampling. Gallery 3 (multi-pigment) is far too slow for video.

### Cited Findings
- Kaleido 3 frame rate: "8-9 frames per second", achieved by "updated module hardware design with enhanced compatible waveforms" and customers' software enhancements. Good e-Reader also says software speed modes such as "A2 or Onyx Boox X-Mode" can raise the rate. — [Good e-Reader](https://goodereader.com/blog/?p=255160); DisplayDaily headline "[E Ink Confirms Kaleido 3 Frame Rate](https://displaydaily.com/e-ink-confirms-kaleido-3-frame-rate)" (paywalled; its editors reportedly doubted the quality, per search snippet)
- Kaleido 4: "video playback at up to 18fps" credited to new algorithms, plus an oxide TFT backplane that "supports higher driving voltages and faster refreshes". Kaleido 3 offers 300 ppi B/W and 150 ppi colour. — [Notebookcheck](https://www.notebookcheck.net/E-Ink-launches-Kaleido-4-colour-e-paper-with-video-playback-at-up-to-18fps.1425716.0.html)
- Glider on CFA panels: "the low-level driving is the same with the greyscale panels. Thus it has the same level of refreshing time (100~200ms), and the same level of greyscale (16 level translate to 16^3=4096 colors)." Kaleido 3 has "at least 2 different configurations… One features RGB filter covering 1 pixel per color, the other features a 2R/2G/1B configuration". — [Glider README](https://github.com/Modos-Labs/Glider)
- Glider's CFA rendering: render at full resolution and send only the colour component matching each pixel's filter (≈ subpixel rendering). First apply low-pass filtering, because "Only 1/3 of the pixels are sent to the screen… you would see jagged edges/aliasing". — [Glider README](https://github.com/Modos-Labs/Glider)
- CFA dithering: "Ordinary dithering kernels don't work too well on color screens… error-diffusion… pushes/diffuses error [to] neighboring pixels without considering their color. Ideally, it should push/diffuse the error only to pixels with the same color" ("Wenting's kernel"). Bayer and blue-noise matrices likewise "ha[ve] to be modified to work on the color screen". Glider shows 8-colour Bayer, blue-noise and error-diffusion versions. — [Glider README](https://github.com/Modos-Labs/Glider)
- Gamma: "selecting the closest numerical value does not necessarily mean the closest color… One solution is to work in the linear space… The difference is quite evident when dithering down to 1 bit for a color screen." — [Glider README](https://github.com/Modos-Labs/Glider)
- Colour stats: CFA-based colour EPD has ~4096 colours and "~1.5% sRGB" gamut, with ~150 ms response. Gallery screens historically took 15–30 s, Gallery 3 promised "sub 1 second", and Spectra 6 Plus takes 7 s. — [Glider README](https://github.com/Modos-Labs/Glider)
- On Kobo MTK, the colour post-process is selected by the hwtcon CFA flags (AIE_S4/S7/S9, G0/G1/G2, NTX, NTX_SF, SKIP). KOReader uses G2 as its saturation-boosting default for GCC16/GLRC16, and FBInk offers a software HSP saturation boost for 32bpp images. — [fbink.c](https://github.com/NiLuJe/FBInk/blob/master/fbink.c), [framebuffer_mxcfb.lua](https://github.com/koreader/koreader-base/blob/master/ffi/framebuffer_mxcfb.lua)
- Boox: favouring colour slows transitions; colour content renders at reduced resolution. — [Parka Blogs Note Air3 C review](https://www.parkablogs.com/content/review-boox-note-air3-c-e-ink-tablet) (search snippet, not fetched)
- Gizmodo: "past attempts at using Kaleido to watch YouTube weren't ideal" (in coverage of a Boox Mira Pro colour monitor). — [Gizmodo](https://gizmodo.com/this-color-e-ink-monitor-promises-its-almost-fast-enough-to-keep-up-with-youtube-2000597035) (search snippet, not fetched)

### Inferences
- **Option A (colour, slower).** Keep the moving region on GLRC16, which needs FULL per FBInk and KOReader, with the G2 CFA flag. Pre-boost saturation (HSP or HSV ×1.3–1.6) and low-pass the frame before upload. Expect at most the ~8–9 fps E Ink figure, and less with full-region flashing.
- **Option B (fast, keeps some colour).** Do the CFA mapping ourselves: sample each panel pixel's filter colour from a pre-blurred, saturation-boosted frame, then 1-bit dither per pixel with a same-colour-neighbour blue-noise or Bayer mask in linear light. Push the result through A2/DU. Whether this survives hwtcon depends on whether the kernel's CFA processing can be bypassed for that update; KOReader found CFA_SKIP on A2/DU broken at 32bpp. A possible route is an 8bpp fb, where FBInk notes colour is avoided, but later Kobos reportedly no longer allow 8bpp. **Needs on-device testing.**
- **Option C (hybrid, Glider-style).** Use A2/DU 1-bit (grey) for tiles in motion. When a tile has been unchanged for ~0.5–1 s, re-issue it with GLRC16/GCC16 so colour "blooms" back in stills and slow scenes.
- Saturation boost matters more on Kaleido than elsewhere because the gamut is ~1.5% sRGB. Every vendor and project path (KOReader G2, FBInk saturation_boost) boosts saturation.

### Gaps
- I found nothing that documents the exact order of hwtcon's pipeline (CFA mapping vs dither vs waveform on MTK Kobo), or what the AIE_S4/S7/S9, NTX and NTX_SF modes actually do. These are only names in headers.
- I found no source describing how Boox, Bigme or Dasung keep colour during fast modes on Kaleido 3. Whether they drop to 8-colour dithering or keep 4-bit is undocumented.
- I found no measured fps for Kaleido 3 video on any shipping device: no Tab Ultra C, Note Air3 C, Go Color 7 or Kobo Clara Colour measurements.

## 4. Measured fps numbers per mode (measured vs claimed)

### Takeaway
Independent or author-measured numbers exist only for monochrome Kindle work, per gmplay-next and kdc on a PW4: about 5 fps waiting for completion, about 10 fps pipelined, 18–21 fps uncapped with glitches, and 10.9 fps per-pixel pulse. **Every colour fps figure is a vendor claim**: Kaleido 3 8–9, Kaleido 4 up to 18, Bigme 15/30/43/53/60. Modos and Dasung give 60 Hz monochrome claims, which are panel scan rates rather than full-transition rates.

### Cited Findings
| Device / project | Mode | fps | Measured or claimed | Source |
|---|---|---|---|---|
| Kindle PW4 (mono, i.MX) gmplay-next, 360p | A2 + ordered dither, wait-for-complete | ~5 | measured (author) | [gmplay-next](https://github.com/LamEnder/gmplay-next) |
| same | A2, wait-for-submission, capped 10 | ~10 | measured (author) | [gmplay-next](https://github.com/LamEnder/gmplay-next) |
| same | A2, uncapped overdrive | ~18–21 (frequent glitches) | measured (author) | [gmplay-next](https://github.com/LamEnder/gmplay-next) |
| same, Bad Apple 30 s | FBInk A2 vs kdc pulse drive | 4.6 vs 10.9 new frames/s | measured (author) | [kindle-kdc](https://github.com/LamEnder/kindle-kdc) |
| kdc pulse lengths | 3 / 2 / 1 frames per scan | 13.6 / 16.5 / 25 scans/s; full B↔W 390 / 480 / 590 ms | measured (author, 20 °C) | [kindle-kdc](https://github.com/LamEnder/kindle-kdc) |
| Kindle PW4 | full-screen B/W refresh | 130–170 ms | measured (author) | [gmplay-next](https://github.com/LamEnder/gmplay-next) |
| Kindle DX (2012) | geekmaster player | ~1.5 | community (search snippet) | [MobileRead](https://www.mobileread.com/forums/showthread.php?p=2072575) |
| Onyx (pre-2023) | A2, ~600 px wide | ~5 | community (search snippet) | [MobileRead](https://www.mobileread.com/forums/showthread.php?p=4312593) |
| E Ink Kaleido 3 | video | 8–9 | vendor | [Good e-Reader](https://goodereader.com/blog/?p=255160) |
| E Ink Kaleido 4 | video | up to 18 | vendor | [Notebookcheck](https://www.notebookcheck.net/E-Ink-launches-Kaleido-4-colour-e-paper-with-video-playback-at-up-to-18fps.1425716.0.html) |
| Bigme xRapid (Kaleido 3 devices) | Normal/Extreme | ~15; 30 (B13); 43→53 (HiBreak Plus); 60 (B251 Pro) | vendor (search snippets) | [Igor'sLAB](https://www.igorslab.de/en/bigme-b251-pro-253-inch-color-e-ink-monitor-60-fps/), [press release](https://aeo.washinmura.jp/ai/shenzhen-dawo-cloud-reading-and-writing-technology-co-ltd/en/news/2026-04-06-communication-reading-and-productivity-c) |
| Dasung Paperlike 103 (mono) | Turbo | "60 Hz" | vendor | [invidis](https://invidis.com/sixteen-nine/2025/01/23/chinese-manufacturer-finds-a-way-to-get-video-running-smooth-ish-on-e-paper-displays/) |
| Dasung 25" (mono) | Turbo | "33 Hz", "choppy" | vendor/press | [invidis](https://invidis.com/sixteen-nine/2025/01/23/chinese-manufacturer-finds-a-way-to-get-video-running-smooth-ish-on-e-paper-displays/) |
| Modos Paper Monitor (mono) | "Video"/Watching | "60 fps" claimed; fw scans at 60 Hz | vendor | [Good e-Reader](https://goodereader.com/blog/?p=380228) (snippet), [caster.h](https://github.com/Modos-Labs/Glider/blob/main/fw/User/caster.h) |
| Conventional EPDC (generic) | single global update | ~10 Hz (100 ms update) | design note | [Glider README](https://github.com/Modos-Labs/Glider) |
| FBInk generic durations | A2 / DU / GC16, GL16 | ~120 / ~260 / ~450 ms | header comments, not per device | [fbink.h](https://github.com/NiLuJe/FBInk/blob/master/fbink.h) |

### Inferences
- "60 Hz/fps" vendor claims (Modos, Dasung, Bigme) almost certainly describe the panel scan or update-submission rate with per-pixel pipelining and early cancellation, not 60 complete transitions per second. A single B↔W transition is still ≥100 ms, per Glider's ~100 ms update and ~150 ms response. Perceived motion is smoother, but each frame is only partly driven.
- For a Clara Colour, a realistic target is 4–6 fps when waiting for completion and 8–12 fps when pipelined on submission, on monochrome A2 for the moving region at reduced resolution. Colour (GLRC16) will be at or below Kaleido 3's 8–9 fps vendor ceiling, and likely lower with FULL updates. This is extrapolated from PW4 data plus the E Ink claim, not measured.

### Gaps
- I found no measured fps for any Kobo device, colour or mono, in any mode.
- I found no independent measurements for Boox, Dasung, Bigme or Hisense video modes.
- The gmplay-next and kdc numbers come from a single author on a single PW4 and are days old (Nov 2026); nobody has reproduced them independently yet.
