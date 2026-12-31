# Panel-ready prerendered video (KTVR): prototype, measurements, verdict

Question: the PC is far faster than the Kobo, so could the PC do every per-frame step ahead of time
and hand the Kobo a "panel-ready" video? Frames would already be scaled to the video rectangle,
colour-boosted, dithered to what the waveform shows and taken at the panel's real rate, with each
frame's changed rectangles worked out, so the Kobo only decompresses into the framebuffer and sends
the update.

Short answer: it works, and it is by far the cheapest path for the Kobo's CPU. A 1-bit frame costs
about 0.7 M A53 cycles. Today's Native path (ktvdec decode + convert) costs about 16.7 M cycles per
shown frame, before the Lua stages. But the Kobo's CPU is not what limits fps: the panel is. The price
is file size. 1-bit video at 8 fps is 0.9–8x the size of the H.264 it came from (LZ4), and
full-size colour is 2–47x. So it is
worth it as an **optional B&W / offline mode on top of the PC bridge**, not as the default.

Everything here was measured on the PC. Kobo-side numbers are ARM instruction counts under
`qemu-arm-static` (`native/ktvdec/icount.py`, whose cycle model is only a guess) and qemu wall times,
which are a rough relative guide only. **Nothing was run on a Kobo.**

## What was built (all new files)
- `tools/ktv-prerender.py` (Python 3 + numpy + ffmpeg), the encoder, a reference decoder and the measuring tools:
  - `encode IN OUT.ktvr --profile bw|bwfast|grey|color|colorhalf|fastcolor` with options `--width 1072`, `--fps`,
    `--dither bayer|blue`, `--hyst`, `--thresh`, `--key`, `--codec lz4|raw` and `--rot`
  - `decode` writes PGM/PPM frames, `info` prints statistics, `format` prints the spec
  - `eval` measures picture quality against an emulation of the live path
  - `selftest` checks LZ4 round trips, encodes and decodes every profile, and compares the C decoder's
    picture byte for byte with the Python decoder (49 checks, 0 failed)
- `native/ktvdec/ktv_raw.c`, the reference decoder: a small library (`ktvr_open`, `ktvr_frame`, `ktvr_draw`,
  `ktvr_key_before`) plus a test program built with `-DKTV_RAW_MAIN` (`--bench`, `--dump`). It uses only libc,
  has NEON for RGB565, and is built with
  `arm-linux-gnueabihf-gcc -O2 -mcpu=cortex-a53 -mfpu=neon-fp-armv8 -mfloat-abi=hard -static -DKTV_RAW_MAIN`.
  - Its output is bit-exact with the Python decoder for every pixel format, on x86 and under qemu-arm.
  - 400 randomly corrupted files under ASan+UBSan produced no errors; 369 of them were rejected cleanly.
  - It is not wired into ktvdec.c or the player (see "How it would plug in").

### Encoder steps
1. ffmpeg decodes the source at the profile's panel rate and scales it straight to the video rectangle
   (1072 wide, aspect kept; `area` filter).
2. kt_youtube's colour curve for the mode is applied: the same CSS strings and the same folding as
   `E.parseCSS`/`E.makeFX` in `ktyt_eink.lua` (saturation about Rec.709 luma, then one brightness/contrast line).
3. The frame is quantised:
   - **1 bit** (A2): an 8x8 Bayer matrix or a 64x64 void-and-cluster blue-noise matrix, anchored to the screen.
   - **16 greys** (GLR16): the same matrices.
   - **RGB565** (GLRC16 / DU+CFA): optionally stored at half size, since Kaleido colour is 150 ppi.
   - Optional dither hysteresis: a pixel keeps its old value while the input stays within `hyst`/255 of
     one level step from its threshold.
4. 16-px blocks (the EPDC alignment) are compared against **what the panel shows**, not against the
   previous source frame, the same way the Flow mode works. Colour uses a max-channel-difference
   threshold. Changed blocks are merged into rectangles (runs per row, then equal runs below them),
   with at most 40 rectangles a frame (`maxrects` of the Flow modes).
5. Each frame's rectangles are packed and LZ4-compressed (block format; the encoder is pure Python).
   A key frame (every block) is written every 10 s for seeking.

Profiles (panel rates taken from the `ktyt_eink.lua` mode intervals):

| profile | pixels | waveform | fps | look (CSS) |
|---|---|---|---|---|
| bw | 1 bit | A2 partial, no HW dither | 8 | GREY_CSS |
| bwfast | 1 bit | A2 partial | 12 | GREY_CSS |
| grey | 4 bit | GLR16 full | 2.5 | grayscale(1) contrast(1.1) |
| color | RGB565 | GLRC16 full + CFA G2 | 2.5 | COLOR_CSS |
| colorhalf | RGB565, half size | GLRC16 full + CFA G2 | 2.5 | COLOR_CSS |
| fastcolor | RGB565 | DU + HW Y8→Y1 dither + CFA | 4 | FAST_CSS |

## KTVR v1 format
All fields are little endian. `tools/ktv-prerender.py format` prints the same text.

```
File header (64 bytes):
   0 'KTVR'   4 u16 version 1   6 u16 header size 64   8 u16 width   10 u16 height (fb orientation)
  12 u8 pixfmt: 1 = 1 bit (MSB = leftmost, 1 = white), 4 = 4-bit grey (high nibble left, level v = 17*v),
                16 = RGB565 (u16 LE)
  13 u8 block (16)   14 u8 codec (0 stored, 1 LZ4 block)   15 u8 flags (bit0: picture stored at half size)
  16 u32 fps num   20 u32 fps den   24 u32 frame count   28 u32 offset of the frame index (u32 per frame)
  32 u8 default waveform (HWTCON number)   33 u8 update mode (0 partial, 1 full)   34 u16 dither_mode to send
  36 u32 extra hwtcon flags (0x600 = CFA_EINK_G2 for colour)   40 u32 key-frame interval (frames)
  44 u16 source width, u16 source height   48..63 reserved
Frame record:
   0 u32 record size (header included)   4 u32 pts ms   8 u16 rectangle count
  10 u8 flags (bit0 key frame)   11 u8 codec of this record (0 stored, 1 LZ4)   12 u32 decompressed size
  16 rectangles, 12 bytes each: u16 x, y, w, h (picture px, 16-aligned except at the right/bottom edge),
     u8 waveform, u8 update mode, u16 dither_mode
  payload: each rectangle's rows, top to bottom, packed at the rectangle's width
     (1 bit: ceil(w/8) bytes; 4 bit: ceil(w/2); RGB565: 2*w, or 2*ceil(w/2) per stored row at half size,
     each stored row covering 2 picture rows)
```

Details:
- A frame with 0 rectangles changes nothing.
- Records carry their own size, so a reader can walk a file that is still downloading from the start.
  The index at the end is needed only for seeking.
- A seek draws the key frame at or before the target and every frame after it, at most 79 frames at
  8 fps and about 0.4 ms each for 1 bit.
- Each rectangle carries its own waveform. The hybrid scheme (A2 while moving, GLRC16 once settled)
  fits the format, but the encoder does not emit it yet.

## Test material
All three clips are 60 s at 854x480, 30 fps, H.264 CRF 26 (veryfast). They are deliberately low
bitrate; real YouTube 360p/480p streams are about 0.5–1 Mbit/s.
- **camera**: the first 60 s of `docs/media/youtube-on-kobo.mp4`, real hand-held phone footage (noisy, dim).
  1.95 MB/min.
- **synth**: `media/h264_480p.mp4` (testsrc2-style flat colours, moving bar) looped 6 times. 5.28 MB/min.
- **pan**: a slow zoom and pan over a detailed painting (`cc_dragon.jpg` from the epdiy examples), the
  worst case for deltas because every pixel moves every frame. 1.71 MB/min.

## Results

### 1. File size (MB per minute, 60 s clips, encoder defaults)
Defaults: Bayer dither with hysteresis 4 for 1 bit and grey; colour block threshold 12. "zstd" is the
same per-frame payloads recompressed with zstd -19 through the PC's libzstd: an estimate for a
possible codec 2, not implemented.

| profile (fps) | camera LZ4 / zstd | synth LZ4 / zstd | pan LZ4 / zstd |
|---|---|---|---|
| bw (8) | **4.32** / 1.98 | 4.60 / 2.25 | 14.18 / 8.64 |
| bwfast (12) | 6.29 | 6.43 | 20.03 |
| grey (2.5) | 14.11 / 5.12 | 5.82 / 2.90 | 25.04 / 13.71 |
| color (2.5) | 24.70 / 10.37 | 11.82 / 7.96 | 80.83 |
| colorhalf (2.5) | 9.65 / 4.71 | 3.95 / 2.76 | 25.05 / 15.86 |
| fastcolor (4) | 37.39 / 16.34 | 17.27 | 132.28 |
| *source H.264 480p (as streamed)* | 1.95 | 5.28 | 1.71 |
| *PC-transcoded H.264, 1072x602 grey, 8 fps, `-tune fastdecode`, CRF 24* | 2.99 | 2.85 | 3.11 |

Other figures:
- Changed area per frame for bw: 22% (camera), 20% (synth), 36% (pan).
- Grey at 2.5 fps changes about 87% of blocks on camera and pan: the 16-level dither of noisy video
  moves almost everywhere.
- Encode speed on this PC (one core, pure-Python LZ4): bw takes 11–13 s per minute of video (about
  5x real time); the colour profiles take 9–50 s per minute.
- Bit rates: bw at 8 fps needs 0.58–1.9 Mbit/s with LZ4 (0.26–1.15 with zstd), which Wi-Fi can stream.
  Full-resolution colour needs up to 10.8 Mbit/s (pan) and fastcolor up to 17.6 Mbit/s, so download
  ahead, don't stream.

### 2. Dither choice: Bayer vs blue noise, hysteresis (bw, 8 fps)
Columns:
- *changed*: share of 16-px blocks sent per frame.
- *flips*: share of pixels that change per frame (every flip is an e-ink transition plus ghosting).
- *PSNR*: against the ideal picture after a σ = 1 px blur.

| clip | dither, hysteresis | MB/min (LZ4) | changed | flips | PSNR dB |
|---|---|---|---|---|---|
| camera | live path (half-size + 2x, Bayer 8x8, emulated) | – | – | 1.17% | 33.63 |
| camera | blue noise, 0 | 8.28 | 0.289 | 1.19% | 33.66 |
| camera | blue noise, 12 | 7.64 | 0.158 | 0.75% | 28.56 |
| camera | Bayer, 0 | 4.58 | 0.287 | 1.19% | 33.91 |
| camera | **Bayer, 4 (default)** | 4.22 | 0.207 | 0.97% | 31.34 |
| camera | Bayer, 12 | 3.71–3.78 | 0.154–0.159 | 0.75% | 28.66 |
| pan | live path (emulated) | – | – | 0.34% | 28.02 |
| pan | blue noise, 0 | 21.24 | 0.365 | 0.40% | 28.08 |
| pan | Bayer, 4 (default) | 12.66 | 0.249 | 0.25% | 27.95 |
| pan | Bayer, 12 | 11.33–11.62 | 0.19–0.21 | 0.17% | 26.64 |

Size rows are from 20 s and 30 s runs; ranges show both. PSNR and flips are from the first 20 s.

Findings:
- **Bayer makes the file a third to a half smaller than blue noise** (LZ4 finds Bayer's repeating
  patterns) at the same blurred PSNR. It is also what the panel's HW dither does in "auto" for the B&W modes.
- **Hysteresis is a trade-off, not a free win.**
  - It cuts flips and changed blocks by roughly 35–55% (hysteresis 12 against 0), so there are fewer transitions, less ghosting and
    smaller rectangles.
  - It costs PSNR, because held pixels lag brightness changes by up to `hyst`/255. That is −2.3 dB at
    hysteresis 4 and −5 dB at 12 on the noisy camera clip, and −0.1 dB at 4 on the clean pan.
  - Ghosting is not in the PSNR, so only the device can say which looks better. Default: 4.
- Pre-dithering at full resolution does not beat the live half-size picture on blurred PSNR (33.9 vs
  33.6 dB). At σ = 1 px the eye-model blur hides most of the resolution gain.
- One step I first expected to help backfired. Blue noise with hysteresis 12 kept the blue-noise file
  2x larger than Bayer and still lost 5 dB.

### 3. Picture quality, other modes (camera / pan, first 20 s)
Grey frames are compared after the σ = 1 px blur; colour frames are compared directly, with no dither.

| mode | live path (emulated) | prerendered |
|---|---|---|
| grey, Bayer, hysteresis 0 / 4 | 47.69 dB, 19.0% flips | 49.67 / 49.27 dB, 19.0 / 17.9% flips |
| color, threshold 12 / 4 | camera 39.61, pan 32.18 | camera 38.30 / 38.87, pan 35.43 / 35.40 |
| colorhalf, threshold 12 / 4 | camera 39.61, pan 32.18 | camera 36.09 / 36.42, pan 30.91 |

Findings:
- Full-resolution colour wins on detailed content (pan, +3.2 dB). It loses about 1 dB on the soft
  camera clip, where RGB565 rounding (R and B steps of 8) and the block threshold cost more than the
  missing detail.
- Kaleido 3 shows about 16 levels per channel (4096 colours), so the RGB565 error is below what the
  panel can show anyway.
- The colour threshold barely matters for PSNR, but threshold 4 makes files 18% bigger (camera
  29.1 MB/min).

How the live path was emulated: ffmpeg's bilinear filter stands in for ktv_conv, the Lua colour
curve is the same, the upscale is 2x nearest, and an 8x8 Bayer matrix stands in for the MTK hardware
ordered dither, whose real matrix is unknown. That emulation is the "what ktyt_eink would show" side.
Its colour has no CFA, waveform or ghosting.

### 4. Kobo-side cost per shown frame
These are ARM instructions counted under qemu with `native/ktvdec/icount.py`. The A53 cycles are that
script's cost model; "ms" assumes 1.8 GHz and is a guess.
- The camera clip was used for every count: a 4 s excerpt for ktvdec, the first 10 s for KTVR, and all
  60 s for the default bw row.
- The KTVR counts cover the whole `ktv_raw --bench` run (startup included), divided by the frame count.

| what the Kobo runs | insns / frame | est. cycles | ~ms @1.8 GHz | qemu wall ms (median of 3) |
|---|---|---|---|---|
| Native today: ktvdec, H.264 854x480 → 536x302 BGRX, `--fps 8` (decode + convert) | 19.2 M | 16.7 M | 9.3 | 13.6 + 4.1 |
| … at `--fps 4` / `--fps 2.5` (all reference frames still decoded) | – | – | – | 26.9 + 4.2 / 40.6 + 4.2 |
| ktvdec playing a PC-transcoded 1072x602 grey 8 fps fastdecode H.264, `-f y8` | 7.8 M | 7.3 M | 4.1 | 10.1 + 0.4 |
| **KTVR bw** (60 s, defaults; 238K px written per frame) | **0.84 M** | **0.70 M** | **0.39** | 0.35 |
| KTVR grey (10 s; 608K px per frame) | 4.9 M | 3.7 M | 2.1 | 2.4 |
| KTVR colorhalf (10 s) | 2.6 M | 2.3 M | 1.3 | 2.0 |
| KTVR color, full size (10 s) | 6.9 M | 6.2 M | 3.5 | 5.6 |

Other costs:
- The Native path also runs Lua stages per frame (x86 LuaJIT, `bench_eink.lua`, median of 3): applyFX
  0.32 ms, 2x upscale 0.13 ms, and Flow or colour present 0.18 ms. ktv_raw does the whole bw frame in
  0.073 ms on the same x86 (colour: 1.55 ms).
- In KTVR the LZ4 decode is the largest part for grey and colour (`ktvr_lz4` is 50–60% of the
  instructions). On x86, libzstd -19 decoded the same payloads as fast or faster than this simple LZ4
  decoder: bw 0.064 vs 0.058 ms, grey 0.25 vs 0.37 ms, colour 0.54 vs 0.90 ms. A zstd codec would
  halve the files at about the same decode cost.
  - KOReader's own `ffi/zstd.lua` (koreader-base) loads `libzstd.so.1`. I did not check that the
    Kobo's KOReader build ships it.
- Per second of video at 8 fps:
  - ktvdec: about 144 M instructions, about 125 M cycles, roughly 7% of one core at 1.8 GHz.
  - KTVR bw: about 6.7 M instructions, about 0.3% of a core.

So the Kobo saves roughly 7% of one core of decode, plus the Lua colour, upscale and diff work. That
is about 24x less CPU per frame than the Native path, and about 10x less than decoding a
panel-ready H.264.

## How it would plug into the player (not implemented)
1. **The PC bridge** (the download-ahead helper's work) fetches the stream.
   - It runs `ktv-prerender.py encode` with the profile of the mode the user picked and the player's
     video rectangle (`--width`, plus `--rot` for the rotated layouts).
   - It serves the `.ktvr` file plus the audio track as its own file (Opus/AAC, unchanged).
   - At about 5x real time on a desktop, playback can start once the first seconds are encoded.
     Frames are self-delimiting, so the Kobo can read a file that is still growing.
2. **ktvdec hook** (ktvdec.c is not edited here). In `main()`, if the input file starts with `KTVR`, ktvdec
   runs a `raw_loop()` instead of opening FFmpeg for the video:
   - mmap the file (or read records as they arrive) and `ktvr_open`;
   - pace on the existing clock (`clock_now()`: the audio from `--audio` / `--pcm`, played by the
     existing audio thread, or the wall clock);
   - for each due frame, `ktvr_draw` into the shm picture (`-f bgrx` or `y8`, the picture at 0,0) inside
     the existing seqlock;
   - also publish the frame's rectangle list in a shm v3 header extension: count plus up to 40 × {x, y, w,
     h, waveform, update mode, dither};
   - late frames are still drawn, since deltas must not be skipped, but they can be drawn back to back
     and published once.
   - Seek: `ktvr_key_before(target)`, then draw forward.
3. **Lua side** (`kt_video` / `ktyt_eink`). When the shm says "raw", the engine skips applyFX, sharpen,
   upscale and its own block diff, blits the picture and calls `Engine:rawSubmit` once per published
   rectangle with the stored waveform, update mode and dither.
   - The update scheduling (wait-for-submission and per-region busy times) stays as it is today.
   - With dither_mode 0 the 1-bit data goes out as it is. Sending 0x301 on already-binary Y8 should
     also be a no-op, but that is **untested**.
4. A pure-LuaJIT reader is possible too (LZ4 or libzstd through FFI, plus a LUT expand), but the C path
   inside ktvdec reuses the clock, audio and shm code that already work.

## Verdict
- **Kobo CPU.** Yes, a large factor: about 24x fewer cycles per B&W frame than the Native path's
  decode + convert, and the Lua stages disappear too. The colour profiles cost 1.3–3.5 ms per frame.
- **fps.** Probably not higher. The Kobo was not CPU-bound at these sizes: the Native path's decode is
  about 7% of a core at 8 fps (estimate). The panel sets the pace (A2 about 120 ms; 6.7 fps measured
  on the device with "Wait for panel", commit 98d5ef2). Expected gains:
  - steadier pacing, since every frame is ready the instant the panel is free;
  - more headroom when Wi-Fi, Bluetooth audio and kernel CFA processing compete for the 2 cores;
  - battery and heat.
- **Quality.**
  - The PC can afford full-resolution scaling, a screen-anchored ordered dither with optional
    hysteresis, and perfect per-block change detection. Measured: grey +2 dB, detailed colour +3 dB.
  - B&W comes out about equal on blurred PSNR.
  - Hysteresis may reduce ghosting, but only at the cost of a measurable brightness lag; it needs eyes
    on the device.
- **Cost.**
  - File size is the catch: B&W at 8 fps is 4.3–14 MB/min with LZ4 (2–8.6 with zstd), against
    1.7–5.3 MB/min for the streamed H.264.
  - Colour is 4–132 MB/min depending on the mode and the content.
  - It needs the PC bridge, and this prototype gives no picture until the PC has encoded the frames.
- **Recommendation.**
  1. For download-ahead, the better default is the middle option measured above. The PC transcodes to
     the exact panel size and fps as H.264 (`-tune fastdecode`, grey for grey modes). That is about
     3 MB/min, needs no new Kobo code (ktvdec already plays it), and halves the Kobo's decode cost
     against today's stream (7.3 M vs 16.7 M cycles per frame).
  2. KTVR is worth adding afterwards as a **"B&W offline / battery" mode** (bw/bwfast, zstd codec).
     Precomputed rectangles plus PC-side dithering give the smallest possible Kobo work. It is also the
     natural place for a precomputed hybrid schedule (A2 rectangles while moving, GLRC16 rectangles
     once settled) that no live path can plan as well.
  3. Full-resolution colour KTVR is not worth its size. If colour is wanted, use colorhalf + zstd
     (2.8–16 MB/min).
- **Prior art agrees.** geekmaster's Kindle player pre-dithered frames on the PC and only unpacked them
  on the device. gmplay-next's advice is to transcode on the PC to the panel's size and fps with
  `-tune fastdecode`. Both are described in `prior_art.md`.

## Open questions (device only)
- Whether A2/DU with dither_mode 0 on pre-dithered 32bpp 0x00/0xFF data looks the same as the HW
  dither path, and whether CFA processing still runs (it should not for cfa=false).
- Real ARM speed of `ktv_raw` and of libzstd on the A53 in 32-bit mode: run `ktv_raw --bench FILE`
  on the device, the same way as `native/ktvdec/device-bench.sh`.
- Whether hysteresis visibly reduces ghosting enough to justify its lag.
- Whether the 40-rectangle cap holds up with GLRC16 full updates for colour.

## Reproduce
Scratch paths are in `/tmp`.
```
python3 tools/ktv-prerender.py selftest                       # 49 checks
python3 tools/ktv-prerender.py encode camera.mp4 c.ktvr --profile bw
python3 tools/ktv-prerender.py info c.ktvr
python3 tools/ktv-prerender.py eval camera.mp4 --ktvr c.ktvr --profile bw --seconds 20
arm-linux-gnueabihf-gcc -O2 -mcpu=cortex-a53 -mfpu=neon-fp-armv8 -mfloat-abi=hard -static -DKTV_RAW_MAIN \
    native/ktvdec/ktv_raw.c -o /tmp/ktv_raw
qemu-arm-static /tmp/ktv_raw --bench c.ktvr --loops 3
python3 native/ktvdec/icount.py /tmp/ktv_raw '.' -- --bench c.ktvr
qemu-arm-static /tmp/ktvdec --bench -t 1 --fps 8 -w 536 -h 302 -f bgrx cam4.mp4   # the live path
```
