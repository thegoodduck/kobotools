# Native video player for the Kobo (spike, then implementation)

Written 2026-12-18; implementation notes added 2026-12-19 (see "Built" at the end). Question: would a
player of our own (no browser) make kt_youtube faster and smoother? It is now built: kt_youtube's
Settings → Engine → Native, and Old Reddit's videos.

## Short answer

Yes, but the gain is not mainly in frames per second. The panel's fast refresh (A2, ~120 ms) caps
playback at ~8 fps whatever feeds it; today we get 6.7. A native decoder would bring:

- **Even frame timing.** Frames come from the decoder with timestamps instead of Chromium's
  screencast, whose capture time varies frame to frame (the micro-stutters).
- **More resolution.** 360p (maybe 480p) becomes affordable; today Chromium is the bottleneck at 240p.
- **Less CPU, RAM and battery, faster start.** No page compositing, screen capture, JPEG encode, base64
  over the debugging pipe, JSON, base64 decode and JPEG decode for every frame.

The blocker is getting the stream addresses, not decoding them (below). The workable design is a
**hybrid**: Chromium keeps asking YouTube for the stream addresses (it already does, and that works),
and a small native decoder plays them.

## Today's frame path (for comparison)

Chromium decodes the video → draws the page → screencast captures it → JPEG encode → base64 over CDP →
Lua: JSON, base64 decode, JPEG decode → colour/sharpen → 2x upscale → panel. Device numbers
(2026-12-06, 240p Turbo colour): 6.7 fps; Kobo-side work ~22 ms of a ~150 ms frame; the rest of the
limit is Chromium.

## Findings

### 1. Stream addresses: blocked outside Chromium

`/youtubei/v1/player` called the way `ktyt_player.lua` calls it (same clients `ios_producer` and
`visionos`, same body and headers), but from Python and from curl instead of from Chromium:

| client | result (3 videos, incl. two the app played in Chromium the same day) |
|---|---|
| ios_producer | `LOGIN_REQUIRED` "Sign in to confirm you're not a bot" |
| visionos (with visitorData) | `LOGIN_REQUIRED`, or `UNPLAYABLE` |

From the app's Chromium, on the same network about an hour earlier, `ios_producer` returned streams
(itag 133) for one of these videos (`visionos` was refused there too, as it often is), so
YouTube tells the two apart (TLS fingerprint and/or Chromium's cookies). We are not working around
YouTube's bot check. So the native player should **not** fetch the addresses itself: Chromium keeps
doing the `/player` call (unchanged code path), and hands the chosen addresses to the decoder.

**Still unknown (needs one test on the device):** whether the googlevideo stream addresses Chromium
got can then be downloaded by a non-Chromium client (yt-dlp does this for these clients, and the
addresses are usually tied to IP and client, not to the browser). If they can't, this whole design
falls back to today's path.

### 2. Decoding is cheap

`native/ktvdec/ktvdec.c` (FFmpeg: demux, decode, swscale). Test clips: YouTube-like DASH renditions
(fragmented MP4 H.264 main profile, WebM VP9, 30 fps, 60 s). PC, one thread:

| clip | decode / frame | convert to BGRX / shown frame |
|---|---|---|
| H.264 240p (426x240, like itag 133) | 0.22 ms | 0.04 ms |
| VP9 240p (like itag 242) | 0.21 ms | 0.04 ms |
| AV1 240p (dav1d, PC only) | 0.19 ms | 0.04 ms |
| H.264 360p (640x360, like itag 134) | 0.46 ms | 0.07 ms |
| VP9 360p (like itag 243) | 0.45 ms | 0.07 ms |
| H.264 240p scaled to 1072x604 by swscale | 0.21 ms | 0.59 ms |

Estimate for the Kobo's Cortex-A53 (32-bit, NEON), typically 10-20x slower than this PC per thread:
**~2-5 ms per 240p frame, ~5-10 ms per 360p frame.** Every frame must be decoded (30/s, not just the
~8 shown), so 240p costs roughly 6-15% of one core, 360p 15-30%. Compare: one JPEG decode alone is
6.6 ms on the device today, plus everything Chromium does. **Not measured on the device yet**: run
`device-bench.sh` (below).

AV1 needs dav1d (FFmpeg's own AV1 decoder is hardware-only); not worth it at first, since H.264 is
what `ios_producer`, the reliable client, returns anyway.

### 3. It builds for the Kobo

`native/ktvdec/build-arm.sh`: minimal static FFmpeg 7.1.1 (H.264 + VP9 decoders, MP4 + WebM
demuxers, swscale, NEON on, no network) and ktvdec against it, with Ubuntu's `arm-linux-gnueabihf`
cross compiler. Result: one static ARM binary, **3.1 MB**. (FFmpeg 7.1 quirk: the h264 decoder links
`aom_film_grain.o`, which is only built with an HEVC component, hence `--enable-parser=hevc`.)

### 4. Handing frames to KOReader: shared memory, newest frame wins

`ktvdec --shm PATH` decodes in real time (paced by frame timestamps, late frames skipped) and writes
each picture into a memory-mapped file guarded by a sequence counter (seqlock; layout in the source
header). The player reads it whenever the panel can take a frame, so there is no pipe to block and
it always gets the newest picture. `apps/kt_video.koplugin/ktvideo.lua` is the KOReader side (LuaJIT FFI,
mmap). PC test, reading every 0.12 s like Turbo colour:

- 49 frames in 6 s (~8/s), copy **0.045 ms** per 426x240 BGRX frame;
- timestamps between shown frames: median 0.133 s, max 0.133 s, so **exactly every 4th video frame,
  no jitter at all** (the screencast can't promise that);
- decoder dropped 0 frames.

## Design if we build it

1. **Addresses:** unchanged. The page in Chromium asks `/player` (`kt.fetchD` / `kt.useD` in
   `ktyt_player.lua`) and picks the formats (`kt.pick`). New: instead of `v.src = ...`, it reports the
   chosen video and audio addresses (plus expiry) to Lua. Chromium then needs no screencast, no
   `<video>` and almost no CPU; it could even be closed after each video to give its RAM back
   (start-up cost on the next video: the trade-off to measure).
2. **Download:** ktvdec reads HTTPS itself (FFmpeg http + mbedTLS, ~0.5 MB more) in ~10 MB byte ranges,
   like yt-dlp, which also makes seeking a plain new range. (Alternative: a Lua/LuaSec downloader writing
   into a pipe; simpler binary, more Lua.)
3. **Video:** `ktvdec --shm`, picture at the stream's own size (convert cost stays tiny). In
   `PlayerView:frameTick` the decoded-frame step becomes "copy the newest frame from shared memory"
   into the decoder's buffer, then today's chain: `E.applyFX` (colour), `E.sharpen`, `E.upscale`
   (2x; 360p needs the generic scaler or a 1.5x path), `Engine:present`. Everything from there
   (refresh modes, dithering, info line) is unchanged.
4. **Sound:** ktvdec also decodes the audio stream (AAC from `ios_producer`, Opus from others) with
   swresample to S16LE 48 kHz stereo, and writes it into the existing FIFO of `ktyt_audio.lua`
   (Bluetooth via GStreamer, unchanged). The FIFO's blocking writes then pace playback; video frames
   follow the audio clock (samples written minus a measured sink latency) instead of the wall clock,
   which also gives real lip sync.
5. **Controls:** pause/seek/quit as single-letter commands on ktvdec's stdin; position and state back
   in the shared-memory header (replacing the page's status messages).
6. **Fallback:** live streams and videos whose addresses don't download stay on today's Chromium path
   (the embed / `<video>` + screencast), so nothing is lost.

## Risks

- **Addresses refused outside Chromium** (finding 1). Must be tested first; it decides everything.
- **Address expiry and YouTube changes:** addresses expire (~6 h); recovery means asking Chromium again.
  The client table (`P.CLIENTS`) needs the same upkeep as today.
- **Device decode speed**: measured 2026-12-18 (fine).
- **Memory:** ktvdec at 360p is a few MB; the real saving depends on closing Chromium between videos.
- **Effort:** roughly 3-5 working sessions: HTTPS + audio in ktvdec and its build (1-2), player
  integration and controls (1-2), device tuning and fallback (1).

## Built (2026-12-19, not yet tried on the Kobo)

**ktvdec v2** (`native/ktvdec/ktvdec.c`, static ARM build by `build-arm.sh` into
`apps/kt_video.koplugin/bin/ktvdec`, 4.3 MB):
- Plays a file or http(s) URL (MP4, WebM, HLS; H.264, VP9) plus an optional separate audio URL
  (AAC, Opus), resampled to S16LE 48 kHz stereo into kt_youtube's Bluetooth FIFO.
- HTTPS through a static mbedTLS 3.6 (FFmpeg then needs `--enable-version3`). Certificates are checked
  against KOReader's `data/ca-bundle.crt`. `ktv_dns.c` replaces glibc's getaddrinfo: a static glibc
  would need the Kobo's NSS modules.
- Clock: the wall clock, or with sound a wall clock that follows the audio written to the FIFO gently.
  The FIFO is drained 64 KB (0.33 s) at a time, and following it directly dropped every other frame.
- Picture: aspect-fit, optional 90/270 rotation, bgrx/rgbx/y8. Shared-memory layout v2 is described at
  the top of the file; a seqlock protects it and the newest frame always wins. `--maxh` picks the HLS
  rendition (Reddit).
- Commands on stdin: `p`, `r`, `s SEC`, `v VOL`, `q`. Every 10 s it writes a stats line (position,
  fps shown, dropped) to `/tmp/kt-video.log`.

**kt_video** (`apps/kt_video.koplugin/ktvideo.lua`): `V.start{url, audio, pcm, w, h, fmt, rot, start,
vol, maxh}`, then `h:status()`, `h:take(bb)`, `h:pause()`, `h:resume()`, `h:seek()`, `h:volume()` and
`h:stop()`. It runs a copy of the binary from /tmp. `KT_VIDEO_BIN` points it at a PC build for the
harness.

**kt_youtube, Engine → Native** (Chromium stays the default):
- The page still asks YouTube for the streams, then publishes them as `status.nat` instead of playing
  them. Lua starts ktvdec at the capture size, stops the screencast, and routes play, pause, seek and
  volume to it.
- Captions: the page fetches and parses the VTT; Lua draws the current cue on the picture.
- Any engine error hands that video back to Chromium's `<video>` (`kt.natFail`).
- The iOS client is asked first. On the PC its addresses downloaded outside Chromium, while
  visionos' addresses were sometimes refused (403); Chromium then took over as designed.

**Old Reddit**: videos play natively (HLS, ≤480p, no sound). The PC bridge is the fallback.
`KTOR_VIDEO=<url>` opens the player at start for tests.

**PC harness results:**

| Case | Result |
|---|---|
| YouTube, no sound | 8.2 fps (the panel's limit); pause, ±10 s, full screen (rotated) all work |
| YouTube with sound | the engine draws 30 fps steadily, the panel shows 8.1-8.2 fps, 0 frames dropped after start-up |
| Fallback to Chromium | works for a broken engine and for a 403 |
| Old Reddit viewer | a public multi-rendition HLS test stream played at 480p with 0 frames dropped |

Reddit itself could not be reached from the PC to test a real post.

**Unknowns for the device:**
- Whether googlevideo addresses download from the Kobo.
- The sound start-up. On the PC, the stand-in sink played the first ~30 s of sound late, all at once,
  so the video jumped ahead; the Bluetooth sink may not do this.
- Lip sync: `--alat` is 0.45 s plus the A/V delay setting.

`apps/kt_ytbench.koplugin` was only the decode benchmark; it can go.

## Next steps

1. ~~Decode benchmark on the device~~: done 2026-12-18 (240p 2.4 ms, 360p 5.7 ms per frame).
2. On the device: Updates, then YouTube → Settings → Engine → Native; play a video, with and without
   headphones. `tools/kobo-link.py log` shows `kt_youtube native:` lines and ktvdec's 10-second stats.
3. Old Reddit: open a video post.

## Files

- `native/ktvdec/ktvdec.c`: the player (`--shm` mode) and decode bench (`--bench`)
- `native/ktvdec/ktv_dns.c`: hostname lookup for the static build
- `native/ktvdec/build-arm.sh`: static mbedTLS + FFmpeg + ktvdec for the Kobo
  (`CROSS_TC=arm-linux-gnueabihf`), copied into `apps/kt_video.koplugin/bin/`
- `apps/kt_video.koplugin/ktvideo.lua`: the KOReader side
- `native/ktvdec/out/` (not in git): build output and test clips
