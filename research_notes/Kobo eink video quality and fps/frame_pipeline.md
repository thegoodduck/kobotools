# Frame pipeline: CDP screencast → LuaJIT decode → 32bpp fb on Kobo Clara Colour (Kaleido 3)

## Context from this repo (not external sources)

**Pipeline as of the start of this research (git HEAD):**
- **Capture.** `apps/kt_youtube.koplugin/ktyt_player.lua` `S:startScreencast` calls `Page.startScreencast{format="jpeg", quality=58..72, maxWidth=vw, maxHeight=vh, everyNthFrame=1}`.
- **Per frame, in `main.lua` `PlayerView:frameTick`:**
  - `mime.unb64(f.data)`
  - `require("ffi/jpeg").openDocumentFromMem(data, not mode.grey)`. This creates a new tj handle and a new RGB24/BB8 BlitBuffer for every frame.
  - `Screen.bb:blitFrom` into the 32bpp framebuffer.
  - The frame is acked **after** presenting.
- **Dropping.** Only the newest frame is kept (`S.frame` is overwritten), so dropped frames are never decoded and never acked.
- **Gating.** Frames are shown when `Engine:ready(mode)` allows. That check is **time-based**: `now() - last_present >= mode.interval` (`ktyt_eink.lua:353`), not based on the panel's update marker.
- **Chromium.** Debian trixie `chromium-headless-shell` **150**, armhf (`chromium/README.md`). It pre-scales, rotates and colour-boosts each frame with CSS filters plus an SVG feComponentTransfer gamma filter (`ktyt_player.lua:254-270`). The current CSS (`ktyt_eink.lua:45-47`):
  - `COLOR_CSS = "saturate(1.45) contrast(1.06)"`
  - `FAST_CSS = "saturate(1.8) contrast(1.15)"`
  - `GREY_CSS = "grayscale(1) contrast(1.35) brightness(1.05)"`
- **Panel modes** (`ktyt_eink.lua`):
  - GLRC16/GCC16 colour
  - DU + HW dither `0x302` (`HWTCON_FLAG_USE_DITHERING_Y8_Y1_S`)
  - A2 + `0x302`
  - GLR16 + `0x102` (`Y8_Y4_S`)
  - With `cfa=true`, each update ORs in `fb.CFA_PROCESSING_FLAG` (G2).

**Uncommitted changes appeared while I was researching.** The working tree now has edits to `ktyt_eink.lua` and `main.lua`. They add `E.newDecoder()`, which keeps one TurboJPEG handle, sets `TJPARAM_FASTDCT` + `TJPARAM_FASTUPSAMPLE`, and decodes "straight into a 32-bit buffer in the framebuffer's own byte order" (`ktyt_eink.lua:170-260`). Several §2 recommendations below are therefore probably being implemented already; they are marked "(in progress in working tree)".

## 1. Page.startScreencast parameters, flow control, throughput, alternatives; cheapest format to decode

### Takeaway
Stay with JPEG. In PC tests it is the cheapest format to decode with KOReader's libraries: WebP took about 5x as long and PNG about 9x. `maxFramesInFlight` and `sendLastFrame` are **not available in Chromium 150**. They landed on Chromium main at position #1683103 (2026-08-20), and the M150 branch point is #1639810.

Chromium also does not capture or encode frames beyond the in-flight limit. With the app's "ack only the presented frame" scheme, it already runs at about **1 frame in flight** in steady state, because the 2 un-acked startup frames hold their slots for good. So the current flow control wastes little.

The useful lever on 150 is **when** to ack. Acking a little before the panel is ready overlaps Chromium's capture, encode and transfer with the panel update. On 150, quality, size and `everyNthFrame` are the only cost knobs.

### Cited Findings
- **Spec, startScreencast.** The current CDP spec lists `format` (`jpeg` or `png` only), `quality` [0..100], `maxWidth`, `maxHeight`, `everyNthFrame`, `maxFramesInFlight` ("Defaults to 3") and `sendLastFrame`. The spec text for `sendLastFrame`: "enables storing the last produced frame in memory, which is immediately sent upon screencastFrameAck. This way, overall performance is traded for a better latency." — [devtools-protocol Page.pdl (tip of tree)](https://raw.githubusercontent.com/ChromeDevTools/devtools-protocol/master/pdl/domains/Page.pdl)
- **Date of the new parameters.** The Chromium commit "[CDP] Allow sending last produced frame in screencast" is dated 2026-08-20 and has `Cr-Commit-Position: refs/heads/main@{#1683103}`. It says "allow configuring maxFramesInFlight parameter in Page.startScreencast, that was hardcoded to 3 before". It describes `sendLastFrame` as "trading performance (capturing all frames) for latency" and as usable for "fast screenshot" functionality. — [GitHub API commit history for page_handler.cc](https://api.github.com/repos/chromium/chromium/commits?path=content/browser/devtools/protocol/page_handler.cc&per_page=100) (Gerrit [CL 8257929](https://chromium-review.googlesource.com/c/chromium/src/+/8257929))
- **M150 branch point.** M150 branched at `chromium_main_branch_position: 1639810` (branch 7871). M155 is at 1697595. — [ChromiumDash milestone 150](https://chromiumdash.appspot.com/fetch_milestones?mstone=150), [milestone 155](https://chromiumdash.appspot.com/fetch_milestones?mstone=155)
- **Chromium flow control** (`content/browser/devtools/protocol/page_handler.cc`, main):
  - In `OnFrameFromVideoConsumer`: `if (EnoughScreencastFramesInFlight() && !send_last_frame_) return;`, with the comment "Do not capture a new frame when not in sendLastFrame mode, and we cannot send this frame right away. This is a choice for performance over latency."
  - In `sendLastFrame` mode, every produced frame is read back into an `SkBitmap` and stored as `last_frame_`, overwriting the previous one. Only the frame sent is encoded. Readback still happens for every compositor frame.
  - `ScreencastFrameAck` does `--frames_in_flight_` and then `MaybeSendLastScreencastFrame()`. The counter only ever goes down on an ack or a failed encode.
  - `SendScreencastFrame` increments the counter and encodes on `base::ThreadPool`. JPEG goes through `gfx::JPEGCodec::Encode`, screencast always passes `optimize_for_speed=true`, and `kDefaultScreenshotQuality = 80`.
  - Frames come from a `DevToolsVideoConsumer` (frame-sink video capture, `PIXEL_FORMAT_ARGB` on desktop). Its size is fixed with `SetMinAndMaxFrameSize(snapshot_size, snapshot_size)`, computed from maxWidth/maxHeight, so Chromium downscales **before** encoding.
  - `everyNthFrame` is applied as `if (++frame_counter_ % capture_every_nth_frame_) return;`.
  - — [page_handler.cc](https://raw.githubusercontent.com/chromium/chromium/main/content/browser/devtools/protocol/page_handler.cc)
- **Spec, captureScreenshot.** It accepts `format` jpeg/png/webp, `quality`, `clip`, `fromSurface`, `captureBeyondViewport` and `optimizeForSpeed`. — [Page.pdl](https://raw.githubusercontent.com/ChromeDevTools/devtools-protocol/master/pdl/domains/Page.pdl)
- **Spec, beginFrame.** `HeadlessExperimental.beginFrame` can return `screenshotData` in jpeg, png or webp. It "Requires that the target was created with enabled BeginFrameControl" and is "Designed for use with --run-all-compositor-stages-before-draw". — [HeadlessExperimental.pdl](https://raw.githubusercontent.com/ChromeDevTools/devtools-protocol/master/pdl/domains/HeadlessExperimental.pdl)
- **Decode cost by format.** Own measurement on the PC (Ryzen 7 5700, x86-64) using KOReader's own `libturbojpeg.so.0.5.0` and `libwebp.so.7`, decoding the same 1072x604 detailed photo:
  - JPEG q70 (178 KB) to BGRX: 1.86 ms
  - WebP q70 (198 KB, `WebPDecodeBGRAInto`): 9.6 ms
  - PNG at compression level 1 (1.44 MB, KOReader `ffi/png` / lodepng): 16.7 ms

  These are relative numbers on x86. The test image is a high-detail wallpaper; real screencast frames will probably be smaller.

### Inferences
- **JPEG is the only sensible screencast format.**
  - PNG costs about 9x more to decode, and a PNG frame is about 8x bigger in the pipe and in base64.
  - WebP is available only from captureScreenshot or beginFrame (polling), and it decodes about 5x slower with the shipped libwebp.
- **Steady state on Chromium 150 with the current app logic:**
  1. At start, Chromium sends 3 frames: in flight = 3.
  2. The app presents only the newest and acks it: in flight = 2, so Chromium captures the **next produced** frame, encodes it and sends it: in flight = 3 again.
  3. The two overwritten startup frames are never acked, so they hold 2 slots permanently.

  The effective in-flight count is therefore 1 after startup, and the app re-runs startScreencast whenever quality, geometry or mode changes. Each frame is captured **after** the ack, so its age when it arrives is about one video-frame interval plus Chromium's encode time plus transfer.
  - Wasted work: the 2 startup frames per (re)start, plus any frame that arrives and is overwritten before a tick. The latter should be rare at about 1 in flight.
  - Correctness is fine. It is fragile, though: if code ever acks the overwritten frames too, Chromium will send 3 frames at a time and waste encodes. Either keep it as is, or ack every received frame but only after the panel-ready point described next.
- **Overlap on 150 (no sendLastFrame).** Ack the presented frame **early**, at about `expected panel-ready time − (Chromium capture + encode + transfer time)`, rather than after `present()`. Chromium's work for the next frame then runs during the panel update, and the frame is still captured late enough to be fresh. Calibrate the lead time with `metadata.timestamp` against the Lua receive time.
- **Acking on receipt** gives maximum overlap but up to one panel interval (120–420 ms) of extra staleness. That trade-off is acceptable only for colour stills or slow modes.
- **When Chromium ≥ ~M154/155 ships** (any version containing #1683103), try `maxFramesInFlight=1, sendLastFrame=true` with an immediate ack. The cost is that Chromium reads back (but does not encode) every compositor frame into an SkBitmap, which costs CPU on the same 2 cores. A/B it against the time-shifted ack; do not assume it is better.
- **Unknown parameters on Chromium 150 are untested.** I did not verify whether 150 ignores or rejects `maxFramesInFlight`/`sendLastFrame`. Test before sending them, and handle an error reply.
- **`everyNthFrame` and Chromium's CPU load.** Under the ack scheme it only skips compositor frames *while waiting for a capture slot*, so it barely reduces work. It is not a useful knob here.
- **captureScreenshot polling** (`{format="jpeg", quality=Q, optimizeForSpeed=true, clip=videoRect}`) gives exact pull semantics: one request when the panel is nearly ready, one frame back. It is a different code path (`GetSnapshotFromBrowser`) and may force a new frame. It is worth an on-device A/B against screencast, but it has no clear advantage.
- **beginFrame** stops the compositor from running on its own clock, which probably starves `<video>` playback. Not recommended.
- **JPEG quality.** Decode time grows with compressed size. In the PC test, q70→q50 cut size by 28% and decode time by 14%, and Chromium's encode time likely falls in a similar way (inference).
  - q50–60 is enough for 1-bit A2/DU output.
  - q65–70 is enough for GLRC16 colour, given the 150 ppi colour resolution.
  - Do not go above about 75.

### Gaps
- I did not search for on-device screencast fps or latency figures for ARM. Measure on the Kobo (Chromium software compositing + H.264 software decode + JPEG encode on 2×A53).
- I did not check whether Chromium 150's CDP dispatcher rejects or ignores the unknown `maxFramesInFlight`/`sendLastFrame` parameters.

## 2. JPEG decoding cost on Cortex-A53; scale-on-decode, grayscale, FASTDCT, base64; what KOReader ships

### Takeaway
KOReader ships **libjpeg-turbo's TurboJPEG 3 API** (`libturbojpeg.so.0.5.0`, header `TURBOJPEG_VERSION_NUMBER = 3002000`). It exposes:
- `TJPARAM_FASTDCT` and `TJPARAM_FASTUPSAMPLE` (through `tj3Set`)
- `TJPF_GRAY` output
- `TJPF_RGBX`/`BGRX` direct 32bpp output with an arbitrary pitch
- `tj3SetScalingFactor`, `tj3SetCroppingRegion` and the YUV functions. These are exported but not declared in KOReader's cdef, so they need one extra `ffi.cdef`.

The largest measured saving is to stop allocating per frame and to decode straight to 32bpp, which removes the RGB24→RGB32 conversion blit. FASTDCT, scale-on-decode and gray output gave smaller and content-dependent savings in the PC test.

### Cited Findings
- **How `ffi/jpeg.lua` decodes** (local source `harness/lib/koreader/ffi/jpeg.lua`): `openDocumentFromMem(data, color, size)`:
  1. `tj3Init(TJINIT_DECOMPRESS)` **on every call**
  2. `tj3DecompressHeader`
  3. `BB.new(w,h,TYPE_BBRGB24 or TYPE_BB8)` **on every call**
  4. `tj3Decompress8(..., TJPF_RGB or TJPF_GRAY)`
  5. `tj3Destroy`

  No FASTDCT, scaling or crop is set.
- **What `ffi/turbojpeg_h.lua` declares** (local source): TJPF_RGB/BGR/RGBX/BGRX/XBGR/XRGB/GRAY/RGBA/BGRA…, TJPARAM_… including `FASTUPSAMPLE`, `FASTDCT`, `SCANLIMIT` and `MAXPIXELS`, and the functions `tj3Init/InitVersion/Set/Get/DecompressHeader/Decompress8/Compress8/Destroy/SaveImage8/Free`. It does **not** declare `tj3SetScalingFactor`, `tj3SetCroppingRegion` or the YUV functions.
- **What the library exports.** `nm -D` on the shipped desktop `libs/libturbojpeg.so.0.5.0` lists `tj3SetScalingFactor@@TURBOJPEG_3`, `tj3GetScalingFactors`, `tj3SetCroppingRegion`, `tj3DecompressToYUVPlanes8`, `tj3DecompressToYUV8` and `tj3DecodeYUV8`. This is the x86-64 build; verify the ARM build on the device. — local inspection
- **Which decoder KOReader uses for images.** `RenderImage` sends JPEGs to TurboJPEG (`Pic.openJPGDocumentFromData`) and WebP to libwebp; MuPDF is not used for JPEG. — local `frontend/ui/renderimage.lua:62-131`
- **Other image libraries shipped:** `libjpeg.so.8`, `libwebp.so.7`, `libpng16`, `liblodepng`, `libwrap-mupdf.so`, `libblitbuffer.so` (C blitter). — local `ls libs/`
- **Framebuffer pixel order.**
  - KOReader's `ColorRGB32` is laid out in memory as `{r,g,b,alpha}` (`ffi/blitbuffer.lua:54`).
  - Kobo sets `hasBGRFrameBuffer` when the 32bpp fb has `red.offset ~= 0`, with the comment "Ensure we decode images properly, as our framebuffer is BGRA..." (`frontend/device/kobo/device.lua:705-708`).
  - MuPDF is told `bgr = true` in that case (`frontend/document/canvascontext.lua:56`).
- **NEON tuning for A53.** The libjpeg-turbo changelog says the ARM64 NEON decompression routines were optimised for in-order pipelines, "about 15% on average on a Cortex-A53 core". The device runs **32-bit armhf**, which uses the separate AArch32 NEON code. — [libjpeg-turbo ChangeLog (mirror)](https://flutter.googlesource.com/third_party/libjpeg-turbo/+/3f56bd597c874a4bbc4e86a9311952bdf99bbb32/ChangeLog.md)
- **PC benchmark.** Own measurement on a Ryzen 7 5700 (x86-64 with SIMD, **not ARM**), KOReader's x86 libturbojpeg 3.x, 1072x604, 4:2:0, mean of 200 runs, reused handle unless stated, run through `harness/lib/koreader/luajit` with `setupkoenv`. The test frame is a **high-detail** photo:

  | Operation | q50 (128 KB) | q70 (178 KB) | q85 (264 KB) |
  |---|---|---|---|
  | `mime.unb64` (C) | 0.33 ms | 0.46 ms | 0.71 ms |
  | RGB 1/1 | 1.61 | 1.88 | 2.40 |
  | RGB FASTDCT+FASTUPSAMPLE | 1.41 | 1.74 | 2.21 |
  | BGRX 1/1 | 1.58 | 1.86 | 2.40 |
  | BGRX FASTDCT+FASTUPSAMPLE | 1.40 | 1.73 | 2.21 |
  | GRAY 1/1 | 1.25 | 1.53 | 2.10 |
  | GRAY FASTDCT | 1.20 | 1.47 | 1.98 |
  | RGB scale 1/2 | 1.32 | 1.60 | 2.18 |
  | GRAY 1/2 | 1.12 | 1.40 | 1.95 |
  | RGB 1/4 | 1.15 | 1.45 | 1.97 |
  | `ffi/jpeg.openDocumentFromMem` RGB (new handle + BB) | 1.74 | 2.10 | 2.74 |
  | `blitFrom` RGB24→RGB32 | ≈0.59 | ≈0.59 | ≈0.59 |
  | `blitFrom` BB8→RGB32 | ≈0.45 | ≈0.45 | ≈0.45 |
  | `blitFrom` RGB32→RGB32 | ≈0.05 | ≈0.05 | ≈0.05 |

  - `ffi.copy` of 2.6 MB: ≈0.05 ms.
  - A LuaJIT per-pixel loop (simple saturation-like maths over BGRX): 1.25–1.5 ms.
  - On a **smooth synthetic** frame (31 KB at q70) the ratios were different:

    | Operation | Time |
    |---|---|
    | RGB 1/1 | 0.95 ms |
    | FASTDCT+FASTUPSAMPLE | 0.77 ms |
    | GRAY | 0.59 ms |
    | RGB 1/2 | 0.67 ms |
    | RGB 1/4 | 0.50 ms |

### Inferences
- **The savings depend on content and were measured only on x86.**
  - On the detailed 178 KB frame, entropy decoding dominated: FASTDCT/upsample saved about 7%, GRAY about 19%, 1/2 scale about 15%.
  - On the smooth 31 KB frame they saved about 19%, 38% and 30%.
  - Real video frames at 1072x604 are probably between the two. On an in-order A53 the IDCT, upsampling and colour conversion share is probably *larger* than on Zen 3, so FASTDCT, GRAY and scaling may help *more* there. Measure on the device.
- **Estimated device timings.** No published Cortex-A53/armhf tjbench figures were found. Assuming the A53 is about 8–15x slower per core than Zen 3 (my estimate, not sourced):
  - full RGB decode: about 10–30 ms
  - RGB24→RGB32 blit: about 5–9 ms
  - `unb64`: about 3–7 ms
  - a LuaJIT per-pixel pass over 1072x604: about 12–25 ms

  Decode is probably not the main bottleneck when panel updates take 120–420 ms. The bigger costs are CPU contention with Chromium and the panel itself. This needs device measurement.
- **Decoder changes, in order of value:**
  1. One persistent `tjhandle` (in progress in working tree).
  2. One persistent output buffer, reallocated only when the size changes.
  3. Decode with `tj3Decompress8(h, ptr, len, bb.data, bb.stride, TJPF_RGBX or TJPF_BGRX)` into a `BB.TYPE_BBRGB32` buffer (in progress in working tree). `blitFrom` is then RGB32→RGB32, at memcpy speed: on the PC, 0.05 ms against 0.6 ms for 24→32, about 25–30% of decode+blit on the detailed frame.
     - Choose RGBX or BGRX to match how the existing RGB24 path displays correctly, and check colours on the device.
     - Decoding directly into `Screen.bb` at the fb stride works only if the screen BB is unrotated and the rect is inside it. Tiles mode needs the previous frame for diffing, so use persistent A/B buffers instead (§5).
  4. `TJPARAM_FASTUPSAMPLE=1` and `TJPARAM_FASTDCT=1` (in progress in working tree). Any quality loss is hidden by dithering and the 150 ppi colour resolution (inference).
  5. Grey modes: decode with `TJPF_GRAY`, which skips chroma decoding and output. If you must expand to 32bpp, BB8→RGB32 is still cheaper than RGB24→RGB32. Keep `grayscale(1)` in Chromium so its chroma planes are flat and cheap.
  6. Prefer a smaller **source** size (`maxWidth/maxHeight`) over scale-on-decode, because it also cuts Chromium's encode and transfer time. Use `tj3SetScalingFactor` only if you cannot shrink at the source.
  7. `tj3SetCroppingRegion` (for bands/tiles) skips IDCT for cropped-out blocks, but entropy decoding still runs. The saving is modest and was not measured.
- **Extra declarations.** Wrap these in `pcall` in case a future KOReader declares them:
  `ffi.cdef[[ typedef struct { int num; int denom; } tjscalingfactor; int tj3SetScalingFactor(void*, tjscalingfactor); typedef struct { int x, y, w, h; } tjregion; int tj3SetCroppingRegion(void*, tjregion); ]]`
- **Base64.** `mime.unb64` is C (LuaSocket) and ran at about 500 MB/s on the PC, small next to decode. A pure-Lua base64 decoder would probably be much slower; I did not measure it, so keep `mime.unb64`. The JSON parse of the CDP message (rapidjson, C) also copies the base64 string once; I did not measure it.
- **On-device benchmark recipe.** Run the same LuaJIT loop under the device's KOReader:
  - `tj3Init(1)` once, then loop `tj3Decompress8` over a saved real screencast frame for each TJPF/TJPARAM combination
  - time `mime.unb64`
  - time `bb:blitFrom` for RGB24/BB8/RGB32 into RGB32

### Gaps
- No published Cortex-A53/armhf libjpeg-turbo throughput figures were found, so the device timings are extrapolated.
- I did not verify that the device's turbojpeg exports the scaling/crop symbols. It is very likely, since they belong to the base TURBOJPEG_3 version.
- The typical size of a real 1072x604 screencast frame at q58–72 was not measured. The 100–240 KB base64 figure applies to my test image only.

## 3. Pre-processing for legibility on Kaleido 3 (saturation, contrast/gamma, sharpening); Chromium vs CPU

### Takeaway
- Kaleido 3 colour is muted and only 150 ppi. Boost saturation to about +50% in total, up to +75% at most; beyond that "starts actively murdering content" and ruins contrast.
- The CFA "G2" flag that kt_youtube already ORs into colour updates "roughly matches a 50% HSP sat boost" on its own.
- The app's `COLOR_CSS saturate(1.45)` therefore **stacks on top of G2**. The result is probably about 2x, past the range NiLuJe found safe.
- Recommendations:
  - `saturate(1.0–1.2)` when G2 is on.
  - About 1.45 only if CFA post-processing is off.
  - Do all filtering in Chromium, not in a Lua per-pixel pass.
- Note that CFA processing runs **on the CPU in kernel threads** on this device, so it is not free.

### Cited Findings
- **CFA flag values, from FBInk's MTK header:**
  - `HWTCON_FLAG_CFA_EINK_G1 0x100` "Standard behavior (e.g., same results as no flags)"
  - `G0 0x500` "Desaturate"
  - `G2 0x600` "Boosts saturation without being too destructive"
  - `AIE_S4/S7/S9` (0x200/0x300/0x400): "The 'S' variants appear to affect more things than plain saturation (contrast? intensity? levels in general?)… They... rarely look good, but they *do* technically lead to the most vibrant colors"
  - `CFA_SKIP 0x8000` "Disables CFA processing, leading to B&W rendering"
  - "Generally speaking you'll want to keep to the defaults and implement a saturation boost yourself, or play with G2, as it's the least destructive option, and roughly matches a 50% HSP sat boost."
  - — [FBInk eink/mtk-kobo.h](https://raw.githubusercontent.com/NiLuJe/FBInk/master/eink/mtk-kobo.h)
- **CFA processing runs on the CPU.** "on a color panel @ 32bpp, unless you explicitly request CFA_SKIP, *every* refresh implies CFA processing… if the two CPU cores are online, the CFA processing is spread across two kernel threads, but the performance impact is hard to measure with the naked eye". Also: "Dithering is handled as part of the image processing pass by the MDP." — [FBInk fbink.c](https://raw.githubusercontent.com/NiLuJe/FBInk/master/fbink.c)
- **KOReader's use of the flags.** KOReader promotes dithered REAGL → `GLRC16` and GC16 → `GCC16` on Kaleido devices, and ORs in `CFA_PROCESSING_FLAG` ("Boost saturation for CFA modes"). That flag is `HWTCON_FLAG_CFA_EINK_G2` unless the user turned CFA post-processing off. — local `harness/lib/koreader/ffi/framebuffer_mxcfb.lua:362-385, 1055-1062`
- **Do not use CFA_SKIP on A2/DU at 32bpp.** KOReader's commented-out attempt notes: "interesting... results when used @ 32bpp... The driver seems to have trouble choosing the right working buffer". — local `ffi/framebuffer_mxcfb.lua:722-731`
- **NiLuJe on saturation, in [koreader/koreader#11756](https://github.com/koreader/koreader/issues/11756):**
  - "the effect is fairly subtle at +50%, and starts actively murdering content" on most covers; a few covers improved at +75%.
  - "boosting the sat too much very easily ruins contrast."
  - "Looks like G2 roughly matches a 50% sat boost."
  - "reds don't appear to be Kaleido's strong suit"; greens are somewhat salvageable, blue weaker.
- **KOReader commit on the boost.** The commit "Kobo: Boost saturation for CFA refreshes (and add a dev setting to disable it) (#11883)" calls the boost "a somewhat destructive process". — [KOReader commit graph mirror](https://git.blob42.xyz/Archives/koreader/commits/commit/d9e4376e3594b7df97841fe70e94d03e5ff9382e/frontend/device) (search-result snippet only)
- **Kaleido 3 panel figures.** E Ink says Kaleido 3 has 30% more saturation than Kaleido Plus and shows 4,096 colours. Colour resolution is 150 ppi, against 300 ppi for black and white. — [CNX Software](https://www.cnx-software.com/2022/04/08/e-ink-kaleido-3-color-e-paper-display-increases-color-saturation-by-30-percent-reduces-blue-light-reflections/); [Liliputing](https://liliputing.com/2022/04/e-inks-kaleido-3-bring-more-saturation-to-color-epaper-displays.html)
- **Reviews.** Reviewers still call Kaleido colour washed out and blame the stacked layers and the filter. — [Good e-Reader](https://goodereader.com/blog/commentary/what-is-the-future-of-e-readers-black-and-white-or-color-screens); [Kurotime cross-review](https://kurotimedesign.blogspot.com/2024/05/kobo-libra-colour-vs-pocketbook-inkpad.html)

### Inferences
- **Changes against the current CSS** (all inferences, to be tested by eye on the device):
  - **GLRC16/GCC16 with `cfa=true`:** change `COLOR_CSS` from `saturate(1.45) contrast(1.06)` to about `saturate(1.1–1.2) contrast(1.08–1.12)`. CSS `saturate()` is linear-RGB-ish and not the same as HSP, so the stacking is approximate. A/B G2 + 1.0 against G2 + 1.2 against G1 + 1.45.
  - **DU + Y1 dither with `cfa=true`:** colour comes only from which CFA sub-pixels are driven black or white, so the stronger `FAST_CSS saturate(1.8)` is more defensible here. Even so, A/B against 1.4 to keep contrast.
  - **GREY_CSS** (`contrast(1.35) brightness(1.05)`) is plausible for 1-bit output. For dark scenes, lift the midtones with the existing SVG gamma filter (exponent about 0.8). Darks dither to solid black on e-ink, whose black is only dark grey.
- **Sharpening.** An SVG `feConvolveMatrix` (3x3 unsharp kernel, k ≈ 0.15–0.3) before 1-bit dithering keeps edges. It runs in software Skia in headless-shell and may cost more fps than it gains, so measure.
- **Where to process.** Prefer Chromium. Its filters run inside the compositor pass that already scales and rotates. A LuaJIT pass would add about 12–25 ms per frame (estimated from the PC 1.25–1.5 ms × 8–15) on the same 2 cores.
- **CFA processing CPU cost.** It runs on both cores, competing with Chromium and decode. If a mode looks fine without colour, a GC16/GL16 grey path with `grayscale(1)` may be faster overall than a colour waveform, quite apart from the waveform timing. Unmeasured.

### Gaps
- No video-specific quantitative study of saturation or contrast on Kaleido 3 was found. The ±50/75% guidance comes from book covers.
- The CPU cost of kernel CFA processing per update and the cost of CSS/SVG filters in chromium-headless-shell on armhf were not measured.

## 4. Dithering for video: ordered (Bayer / blue noise) vs Floyd–Steinberg; temporal stability; HW vs SW

### Takeaway
For motion, use a frame-independent **ordered** dither, which keeps static areas identical from frame to frame. Per-frame error diffusion re-shuffles dots across static areas ("crawl"/shimmer), and on e-ink every flipped pixel is a waveform transition plus ghosting.

**The app currently uses the hardware `_S` dither** (`0x302` Y8→Y1 and `0x102` Y8→Y4). FBInk labels the `_S` family **"Floyd-Steinberg?"** and the `_B` family **"Bayer? (i.e., Ordered)"**. FBInk's own `HWD_ORDERED` option maps to `Y8_Y4_B`, and it adds 0x200 for A2/DU.

**Concrete change to test:** `DITHER_Y1 = 0x301` (`Y8_Y1_B`) and `DITHER_Y4 = 0x101` (`Y8_Y4_B`) for the moving-video modes. Keep `_S` for single stills (paused frame, settled tiles), where error diffusion looks better. The hardware dither costs no CPU; a software ordered dither in LuaJIT would cost an estimated 12–25 ms per frame.

### Cited Findings
- **MTK dither enum.** FBInk's annotated `enum hwtcon_dithering_mode`:
  - `// Quantize only?` → `Y8_Y4_Q 0x100`, `Y8_Y2_Q 0x200`, `Y8_Y1_Q 0x300`, …
  - `// Bayer? (i.e., Ordered)` → `Y8_Y4_B 0x101`, `Y8_Y2_B 0x201`, `Y8_Y1_B 0x301`, …
  - `// Floyd-Steinberg?` → `Y8_Y4_S 0x102` ("Default, matches Kindle"), `Y8_Y2_S 0x202`, `Y8_Y1_S 0x302`, …

  The question marks are FBInk's own: the labels are inferred, not vendor-documented. — [FBInk eink/mtk-kobo.h](https://raw.githubusercontent.com/NiLuJe/FBInk/master/eink/mtk-kobo.h)
- **FBInk's mapping.** `HWD_QUANT_ONLY → Y8_Y4_Q`, `HWD_ORDERED → Y8_Y4_B`, `HWD_FLOYD_STEINBERG` (and default) `→ Y8_Y4_S`. "It's easy enough to swap from Y4 targets to Y1 targets: just add 0x200" for A2/DU. — [FBInk fbink.c](https://raw.githubusercontent.com/NiLuJe/FBInk/master/fbink.c)
- **KOReader's choice.** KOReader on Kobo MTK uses `Y8_Y1_S` for DU and `Y8_Y4_S` otherwise; `canHWDither` is true on MTK. — local `ffi/framebuffer_mxcfb.lua:707-721`, `frontend/device/kobo/device.lua:793-801`
- **Ordered dither and animation.** In ordered dither one pixel's result does not affect its neighbours, "especially useful when the dithered image is used in an animation sequence". Error diffusion's advantage is that it can choose from any colour map. — [Riemersma dither, CompuPhase](https://compuphase.com/riemer.htm)
- **Error diffusion and animation.** Error diffusion is "more sensitive in animation or real-time rendering"; its pattern changes from frame to frame (shimmer). — [barbe generative diary](https://barbegenerativediary.com/en/tutorials/error-diffusionfloydsteinberg-atkinsonin/) (blog, secondary)
- **Video halftoning research.** A UT Austin demo compares frame-independent ordered dither (void-and-cluster), frame-independent Floyd–Steinberg, and frame-dependent Floyd–Steinberg, to study flicker. The page states no numeric conclusions. — [UT Austin Video Halftoning Demo](https://users.ece.utexas.edu/~bevans/papers/2011/video/halftones/index.html)
- **Temporal error diffusion.** One approach is 3-D error diffusion, where error is carried into the next frame to shape spatiotemporal noise. — [NASA Ames SPIE'93 (archived)](https://webarchive.library.unt.edu/eot2008/20080923033628/http://vision.arc.nasa.gov/publications/spie93.pdf); [US 7542620](https://image-ppubs.uspto.gov/dirsearch-public/print/downloadPdf/7542620)
- **Modos / Glider** (open-source e-ink controller, Wenting Zhang):
  - "Hardware bayer dithering, blue-noise dithering, and error-diffusion dithering with no additional latency".
  - "Hybrid automatic binary and 16-level grayscale driving mode": "When the input image is changed, it switches to binary mode and does the update", then re-renders in grey once the image is stable.
  - Per-pixel update regions with "early cancellation".
  - — [Modos-Labs/Glider](https://github.com/Modos-Labs/Glider)
- **Modos blog.** "All existing products use error-diffusion dithering as they yield the best result for displaying images", but "moving objects would introduce transitions on static pixels". They were evaluating "patterned dithering". Their "Video mode" runs at about 15 fps with 1-bit dithering, and "Contrast ratio is reduced to increase frame rate." — [Modos blog](https://www.modos.tech/blog/modos-paper-monitor)
- **NiLuJe on dithering colour content.** He chose a Floyd–Steinberg error-diffusion dither for colour content and noted the 8x8 ordered dither makes the CFA grid pattern too visible. These quotes are paraphrased in the fetched summary, and the context (software dithering of stills) is not fully clear. — [koreader/koreader#11756](https://github.com/koreader/koreader/issues/11756)
- **KOReader's software dither.** The only software dither in KOReader's blitbuffer is an 8x8 ordered dither to 16 levels (`dither_o8x8`, BB8 only; C `BB_dither_blit_to`). — local `ffi/blitbuffer.lua:132-142, 230-321`

### Inferences
- **Hardware `_B` vs `_S` A/B test.** Play a talking-head clip with a static background in DU-whole and A2-whole modes, once with 0x302 and once with 0x301.
  - If `_S` really is error diffusion, the static background will shimmer and ghost more with 0x302.
  - `_B` may beat against the Kaleido CFA grid in DU+CFA mode, per NiLuJe's remark about 8x8 ordered dither.
  - Pick per mode: likely `_B` for A2 grey (cfa=false), and test both for DU+CFA.
  - `_Q` (quantise only, no dither) is worth a try for very high-contrast content (cartoons, slides).
- **Software dithering**, only if neither hardware option is acceptable:
  - Use a fixed 64x64 blue-noise threshold mask anchored to **screen** coordinates. Unchanged input pixels then produce identical output, so e-ink flips only pixels that really changed.
  - Add hysteresis: flip only if `|Y - threshold| > h`, with h ≈ 8–16, otherwise keep the previous bit. This suppresses JPEG-noise flicker.
  - Cost is one LuaJIT pass, an estimated 12–25 ms on the A53.
- **Colour stills** (paused frame, settled tile in GLRC16) can keep `_S` / error diffusion. It is a one-off refresh, so temporal stability does not matter.
- **The existing tiles hybrid** (DU while moving, GLRC16 once settled) is the Glider hybrid idea applied per tile rather than per pixel.

### Gaps
- No vendor documentation of the `_Q/_B/_S` hardware dither algorithms exists in the sources found. FBInk's labels carry question marks.
- No quantitative e-ink-specific flicker comparison was found; the UT Austin page has videos but no stated results.
- I did not search Dasung or Boox "fast mode" documentation.

## 5. Frame scheduling: latest-frame-wins, overlapping decode with the panel update, double buffering, not blocking the UI loop

### Takeaway
Two parts of this are already in place: latest-frame-wins dropping (`S.frame` overwrite) and gating on a per-mode interval (`Engine:ready`).

What is new:
- **Decode ahead:** decode the newest frame into a back buffer while the previous panel update runs. Today decode happens only once `ready()` is true, so its cost adds directly to every frame interval.
- **Time-shifted ack** (§1).
- Optionally, gating on the **actual** marker completion instead of a fixed `interval`.

### Cited Findings
- **How Glider schedules updates.** Glider's README explains that controllers with a single global counter accept a new image only after the previous update finishes, so an update of about 100 ms limits intake to about 10 Hz. Glider avoids this by treating every pixel as its own update region with early cancellation. — [Modos-Labs/Glider](https://github.com/Modos-Labs/Glider)
- **Chromium side.** Screencast encoding runs on a ThreadPool thread. Without `sendLastFrame`, the next frame is captured only after an ack frees a slot (§1). — [page_handler.cc](https://raw.githubusercontent.com/chromium/chromium/main/content/browser/devtools/protocol/page_handler.cc)
- **Current scheduling code** (local, `apps/kt_youtube.koplugin/ktyt_eink.lua:118-170, 353-357`):
  - `Engine:ready(mode)` is `now() - self.last_present >= mode.interval`, divided by the band count for "bands".
  - `rawSubmit` issues `HWTCON_SEND_UPDATE`, then `mech_wait_update_submission`, described as "fast, ~ms".
  - `waitMarker` uses the blocking `mech_wait_update_complete`.
  - `waitIdle` waits on all markers and is used for pause and flash.
- **Panel timings in the app's comments:** A2 about 120 ms, DU about 260 ms. Mode intervals are 0.12–0.46 s. — local `ktyt_eink.lua:5-7, 53-86`
- **KOReader's MTK ioctls.** `HWTCON_WAIT_FOR_UPDATE_SUBMISSION` / `_COMPLETE` are blocking ioctls keyed by marker. — local `ffi/framebuffer_mxcfb.lua:191-257`

### Inferences
- **Proposed loop:**
  1. On receiving a frame, store it, overwriting any older one (as now).
  2. On each poll tick, if a new encoded frame exists and is not yet decoded, decode it immediately into back buffer B, even when `ready()` is false: `unb64` → `tj3Decompress8` into a persistent RGB32/BB8 buffer. That is an estimated 15–40 ms on the device, hidden behind a 120–420 ms panel update.
  3. When `ready()` turns true: blit B into `Screen.bb` (memcpy speed for matching types), submit, ack (or ack earlier, per §1), and swap A↔B. A becomes `prev` for the tiles diff.
  4. If a newer frame arrives after B was decoded but before ready, decoding it as well wastes CPU. Allow at most one re-decode, or simply show B. Prefer showing B when the time to ready is shorter than the decode time.
- **Estimated gain.** Without overlap, fps ≈ 1/(decode + blit + panel). With overlap, fps ≈ 1/max(panel, decode). Example for A2 whole: 1/(30 + 8 + 120 ms) ≈ 6.3 fps without overlap, against ≈ 8 fps with it. These numbers are estimates.
- **Interval vs markers.** A fixed `interval` must be set conservatively (worst case). A **non-blocking** completion check would let each frame go out as soon as the panel is free. KOReader has no non-blocking query, and `WAIT_FOR_UPDATE_COMPLETE` blocks, so one would need either a timeout variant of the ioctl or an adaptive interval: measure the actual completion time occasionally (e.g. one blocking wait every N frames when idle) and set `interval` to that plus a margin.
- **Keep blocking waits off the per-frame path.** Use them only for flash, pause and layout changes, as now, so input stays responsive. A poll tick of ≥ 100 ms is needed for these fps; the AGENTS.md "no timers faster than 1 s" rule is necessarily relaxed for the player. Stop ticking while paused.
- **CPU contention is the real limit.** Chromium (H.264 software decode, compositing, JPEG encode), kernel CFA processing (§3) and KOReader decode share 2 A53 cores.
  - Smaller source frames, q ≤ 70, grey decode for grey modes, and no wasted frames all leave more CPU for Chromium's video decode.
  - Lower YouTube quality (144p/240p) is enough for 1-bit modes (inference).
- **Periodic flash.** Keep the periodic flashing GCC16/GC16 reset for Kaleido drift and ghosting; the app defaults to every 120 frames. Every 40–120 frames is a reasonable range (inference).

### Gaps
- Not documented in the sources I found: how the HWTCON driver handles overlapping updates on disjoint regions while another update is in flight. The tiles mode suggests it works, but measure.
- A timeout or non-blocking variant of `HWTCON_WAIT_FOR_UPDATE_COMPLETE` was not researched.
