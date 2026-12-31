#!/usr/bin/env python3
"""ktv-prerender: turn a video into a "panel-ready" KTVR file for the Kobo Clara Colour (PC side).

Idea: the PC is much faster than the Kobo, so do every per-frame step ahead of time. Frames are scaled
to the exact video rectangle, colour-corrected like kt_youtube's modes, dithered to what the waveform
shows (1 bit for A2/DU, 16 greys for GL16/GLR16, RGB565 for the colour modes), taken at the panel's
real update rate, diffed against what the panel already shows (16-px blocks, the EPDC's alignment),
and the changed rectangles are stored LZ4-compressed. The Kobo only decompresses into the framebuffer
and sends the precomputed update rectangles (reference decoder: native/ktvdec/ktv_raw.c).

  ktv-prerender.py encode IN OUT.ktvr [--profile bw|bwfast|grey|color|colorhalf|fastcolor]
                   [--width 1072] [--fps F] [--seconds S] [--dither bayer|blue] [--hyst H] [--key SEC]
                   [--thresh T] [--codec lz4|raw] [--rot 0|90|270] [--stream] [--progress]
      IN "-": raw RGB24 frames on stdin, --raw-size WxH (already at the output size and --fps; cc-bridge.py
      pipes ffmpeg's frames in). --stream: header first with frame count 0 ("unknown"), each record written
      and flushed at once, no index (a reader walks the records; the file can be played while it grows).
      --progress: "t=<seconds>" on stdout after each frame.
  ktv-prerender.py index STREAM.ktvr OUT.ktvr               (a --stream file with its frame count and index)
  ktv-prerender.py decode FILE.ktvr OUTDIR [--frames N]     (reference decoder in Python: PGM/PPM frames)
  ktv-prerender.py info FILE.ktvr                           (header + size statistics)
  ktv-prerender.py eval IN --ktvr F --profile P [--seconds S]  (picture quality: prerender vs the live path)
  ktv-prerender.py selftest                                 (LZ4, every profile, C decoder == Python decoder)
  ktv-prerender.py format                                   (prints the file format)

Needs ffmpeg/ffprobe (PATH or /usr/local/bin) and numpy. Format: see FORMAT below and
research_notes/Kobo eink video quality and fps/prerender_panel_ready.md.
"""
import argparse, json, math, os, shutil, struct, subprocess, sys, time

import numpy as np

FORMAT = """
KTVR v1, little endian.
File header (64 bytes):
   0 char[4] 'KTVR'          4 u16 version (1)       6 u16 header size (64)
   8 u16 width               10 u16 height           (picture size, already rotated to the fb's orientation)
  12 u8  pixfmt: 1 = 1 bit/px (MSB = leftmost pixel, 1 = white), 4 = 4 bit grey (high nibble = left pixel,
         level v shows as 17*v), 16 = RGB565 (u16 LE per pixel)
  13 u8  block (16: rectangle alignment in picture pixels)
  14 u8  codec of frame payloads: 0 stored, 1 LZ4 block format (a frame may still be stored, see below)
  15 u8  flags: bit0 = picture stored at half size (decoder doubles each pixel; colour profiles)
  16 u32 fps numerator       20 u32 fps denominator  24 u32 frame count
  28 u32 offset of the frame index (u32 file offset of every frame record, frame count entries)
  32 u8  default waveform (HWTCON number: 1 DU, 3 GL16, 4 GLR16, 6 A2, 11 GLRC16)
  33 u8  default update mode (0 partial, 1 full)   34 u16 dither_mode to send (0: already dithered)
  36 u32 extra hwtcon flags (e.g. 0x600 CFA_EINK_G2 for the colour waveforms)
  40 u32 key frame interval (frames)               44 u32 picture width/height of the source (u16 each)
  48..63 reserved (0)
Frame record:
   0 u32 record size (bytes, this header included)  4 u32 pts (ms)
   8 u16 rectangle count     10 u8 flags (bit0 key frame: every block sent)  11 u8 codec (0 stored, 1 LZ4)
  12 u32 payload size once decompressed
  16 rectangles, 12 bytes each: u16 x, y, w, h (picture pixels, multiples of `block` except at the right/
     bottom edge), u8 waveform, u8 update mode, u16 dither_mode
  then the payload: for each rectangle in order, its rows top to bottom, each row packed at the rectangle's
  width in pixfmt (1 bit: ceil(w/8) bytes, 4 bit: ceil(w/2) bytes, RGB565: 2*w bytes; half-size pictures:
  the rectangle is stored at half size, x/y/w/h stay in full-size pixels and are even).
A frame with 0 rectangles changes nothing (the panel keeps the previous picture).
"""

MAGIC = b"KTVR"
HDR = 64
W_DU, W_GL16, W_GLR16, W_A2, W_GLRC16 = 1, 3, 4, 6, 11
CFA_G2 = 0x600

# Colour looks: kt_youtube's mode CSS (ktyt_eink.lua), applied here with the same maths as E.makeFX
COLOR_CSS = "brightness(1.1) saturate(1.2) contrast(1.06)"
FAST_CSS = "brightness(1.15) saturate(1.4) contrast(1.08)"
GREY_CSS = "grayscale(1) contrast(1.35) brightness(1.05)"

# profile -> how the Kobo shows it. fps = the panel's real rate for that waveform (ktyt_eink intervals)
PROFILES = {
    "bw":        dict(pixfmt=1, wfm=W_A2, full=0, fps=8.0, css=GREY_CSS, cfa=0,
                      about="1-bit, A2 (Black & white mode, ~0.12 s/update)"),
    "bwfast":    dict(pixfmt=1, wfm=W_A2, full=0, fps=12.0, css=GREY_CSS, cfa=0,
                      about="1-bit, A2 at 12 fps (upper bound of what A2 could take)"),
    "grey":      dict(pixfmt=4, wfm=W_GLR16, full=1, fps=2.5, css="grayscale(1) contrast(1.1)", cfa=0,
                      about="16 greys, GLR16 (Greyscale mode, ~0.42 s/update)"),
    "color":     dict(pixfmt=16, wfm=W_GLRC16, full=1, fps=2.5, css=COLOR_CSS, cfa=CFA_G2,
                      about="RGB565, GLRC16 + CFA G2 (Colour mode, ~0.42 s/update)"),
    "colorhalf": dict(pixfmt=16, wfm=W_GLRC16, full=1, fps=2.5, css=COLOR_CSS, cfa=CFA_G2, half=True,
                      about="RGB565 at half size (Kaleido colour is 150 ppi), GLRC16 + CFA G2"),
    "fastcolor": dict(pixfmt=16, wfm=W_DU, full=0, fps=4.0, css=FAST_CSS, cfa=CFA_G2, dither=0x302,
                      about="RGB565 on DU + HW Y8->Y1 dither + CFA (Fast colour mode, ~0.25 s/update)"),
}
for _k, _p in PROFILES.items():
    _p.setdefault("half", False)
    _p.setdefault("dither", 0)


def tool(name):
    for d in os.environ.get("PATH", "").split(os.pathsep) + ["/usr/local/bin", "/usr/bin"]:
        p = os.path.join(d, name)
        if os.path.isfile(p) and os.access(p, os.X_OK):
            return p
    sys.exit("ktv-prerender: %s not found" % name)


# ------------------------------------------------------------------------------------------------ LZ4
def lz4_compress(src):
    """LZ4 block format (no frame header), greedy, 4-byte hash. Pure Python: ~1-3 MB/s, plenty here."""
    src = bytes(src)
    n = len(src)
    out = bytearray()

    def seq(lit_from, lit_to, off, mlen):
        ll = lit_to - lit_from
        tok_l = 15 if ll >= 15 else ll
        if mlen is None:
            tok_m = 0
        else:
            ml = mlen - 4
            tok_m = 15 if ml >= 15 else ml
        out.append((tok_l << 4) | tok_m)
        if ll >= 15:
            r = ll - 15
            while r >= 255:
                out.append(255); r -= 255
            out.append(r)
        out.extend(src[lit_from:lit_to])
        if mlen is not None:
            out.append(off & 255); out.append(off >> 8)
            if ml >= 15:
                r = ml - 15
                while r >= 255:
                    out.append(255); r -= 255
                out.append(r)

    if n < 13:
        seq(0, n, 0, None)
        return bytes(out)
    table = {}
    i = anchor = 0
    mflimit = n - 12          # a match may not start after this (LZ4 rule)
    mend = n - 5              # the last 5 bytes are always literals
    misses = 0
    while i < mflimit:
        k = src[i:i + 4]
        j = table.get(k)
        table[k] = i
        if j is None or i - j > 65535:
            misses += 1
            i += 1 + (misses >> 6)
            continue
        misses = 0
        m = 4
        maxm = mend - i
        while m + 32 <= maxm and src[i + m:i + m + 32] == src[j + m:j + m + 32]:
            m += 32
        while m < maxm and src[i + m] == src[j + m]:
            m += 1
        seq(anchor, i, i - j, m)
        i += m
        anchor = i
        if i < mflimit:
            table[src[i - 2:i + 2]] = i - 2
    seq(anchor, n, 0, None)
    return bytes(out)


def lz4_decompress(src, n):
    out = bytearray()
    i = 0
    L = len(src)
    while i < L:
        t = src[i]; i += 1
        ll = t >> 4
        if ll == 15:
            while True:
                b = src[i]; i += 1; ll += b
                if b != 255:
                    break
        out += src[i:i + ll]; i += ll
        if i >= L:
            break
        off = src[i] | (src[i + 1] << 8); i += 2
        ml = t & 15
        if ml == 15:
            while True:
                b = src[i]; i += 1; ml += b
                if b != 255:
                    break
        ml += 4
        s = len(out) - off
        for q in range(ml):
            out.append(out[s + q])
    if len(out) != n:
        raise ValueError("lz4: got %d bytes, want %d" % (len(out), n))
    return bytes(out)


# ------------------------------------------------------------------------------------------------ colour
def parse_css(css):
    """same folding as ktyt_eink.lua E.parseCSS: saturation s, and v' = A*v + D on 0..1"""
    import re
    sat, A, D = 1.0, 1.0, 0.0
    for fn, arg in re.findall(r"([a-z\-]+)\(([^)]*)\)", css or ""):
        v = float(arg.rstrip("%")) / (100 if arg.endswith("%") else 1)
        if fn == "brightness":
            A, D = A * v, D * v
        elif fn == "contrast":
            A, D = A * v, (D - 0.5) * v + 0.5
        elif fn == "saturate":
            sat *= v
        elif fn == "grayscale":
            sat *= 1 - min(1.0, v)
    return sat, A, D


def apply_fx(rgb, css):
    """rgb float32 HxWx3 in 0..255 -> same, after the mode's saturation and brightness/contrast curve"""
    sat, A, D = parse_css(css)
    if abs(sat - 1) > 1e-6:
        y = rgb[..., 0] * (54 / 256) + rgb[..., 1] * (183 / 256) + rgb[..., 2] * (19 / 256)
        rgb = sat * rgb + (1 - sat) * y[..., None]
    rgb = 255 * (A * (rgb / 255) + D)
    return np.clip(rgb, 0, 255)


def luma(rgb):
    return rgb[..., 0] * (54 / 256) + rgb[..., 1] * (183 / 256) + rgb[..., 2] * (19 / 256)


# ------------------------------------------------------------------------------------------------ dither
def bayer(n):
    m = np.array([[0, 2], [3, 1]])
    while m.shape[0] < n:
        k = m.shape[0]
        m = np.block([[4 * m, 4 * m + 2], [4 * m + 3, 4 * m + 1]])
    return (m + 0.5) / (n * n)


_BLUE = None


def blue_noise(n=64, seed=7):
    """void-and-cluster blue-noise threshold map, n x n, values in (0,1). Deterministic, ~1-2 s once."""
    global _BLUE
    if _BLUE is not None and _BLUE.shape[0] == n:
        return _BLUE
    rng = np.random.default_rng(seed)
    sigma = 1.5
    fy = np.fft.fftfreq(n)[:, None]
    fx = np.fft.fftfreq(n)[None, :]
    G = np.exp(-2 * (np.pi ** 2) * (sigma ** 2) * (fx ** 2 + fy ** 2))  # FFT of a Gaussian (toroidal blur)

    def blur(a):
        return np.real(np.fft.ifft2(np.fft.fft2(a) * G))
    total = n * n
    pat = rng.random((n, n)) < 0.1
    # initial pattern: move points from the tightest cluster to the largest void until stable
    for _ in range(total):
        e = blur(pat.astype(float))
        c = np.argmax(np.where(pat, e, -1e9))
        pat.flat[c] = False
        e = blur(pat.astype(float))
        v = np.argmin(np.where(pat, 1e9, e))
        pat.flat[v] = True
        if v == c:
            break
    rank = np.zeros(n * n, dtype=np.int64)
    ones = int(pat.sum())
    p = pat.copy()
    for r in range(ones - 1, -1, -1):          # phase 1: remove from clusters
        e = blur(p.astype(float))
        c = np.argmax(np.where(p, e, -1e9))
        p.flat[c] = False
        rank[c] = r
    p = pat.copy()
    for r in range(ones, total):               # phase 2/3: fill voids
        e = blur(p.astype(float))
        v = np.argmin(np.where(p, 1e9, e))
        p.flat[v] = True
        rank[v] = r
    _BLUE = (rank.reshape(n, n) + 0.5) / total
    return _BLUE


def threshold_map(kind, h, w):
    t = bayer(8) if kind == "bayer" else blue_noise(64)
    reps = (h // t.shape[0] + 1, w // t.shape[1] + 1)
    return np.tile(t, reps)[:h, :w].astype(np.float32)


class Ditherer:
    """screen-anchored ordered dither with hysteresis: a pixel keeps its previous value unless the
    picture moved clearly past its threshold, so decoder noise and slow fades don't make static areas
    crawl (each flipped e-ink pixel is a transition + ghosting). hyst is in 1/255ths of one level step
    (the same share of a step for 1 bit and for 16 greys): 1 bit, hyst 12 = a dead band of +-12/255."""

    def __init__(self, kind, levels, hyst, h, w):
        self.T = threshold_map(kind, h, w)
        self.levels = levels
        self.hyst = hyst / 255.0
        self.prev = None

    def __call__(self, y):  # y: float 0..255 -> int 0..levels-1
        q = self.levels - 1
        v = y / 255.0 * q                       # 0..q
        base = np.floor(v)
        frac = v - base
        out = base + (frac > self.T)
        out = np.clip(out, 0, q)
        if self.prev is not None and self.hyst > 0:
            # keep the previous level when the input is within `hyst` of the decision point between the
            # two (neighbouring levels only: a bigger jump always goes through)
            boundary = np.minimum(out, self.prev) + self.T
            keep = (np.abs(out - self.prev) == 1) & (np.abs(v - boundary) < self.hyst)
            out = np.where(keep, self.prev, out)
        self.prev = out
        return out.astype(np.uint8)


# ------------------------------------------------------------------------------------------------ packing
def pack(img, pixfmt):
    """img: uint8 levels (1 bit: 0/1, 4 bit: 0..15) HxW, or uint16 RGB565 HxW -> bytes, row-packed"""
    if pixfmt == 1:
        return np.packbits(img.astype(np.uint8), axis=1).tobytes()
    if pixfmt == 4:
        h, w = img.shape
        if w % 2:
            img = np.pad(img, ((0, 0), (0, 1)))
        return ((img[:, 0::2] << 4) | img[:, 1::2]).astype(np.uint8).tobytes()
    return img.astype("<u2").tobytes()


def to565(rgb):
    r = (rgb[..., 0] + 4) // 8
    g = (rgb[..., 1] + 2) // 4
    b = (rgb[..., 2] + 4) // 8
    r, g, b = [np.clip(c, 0, m).astype(np.uint16) for c, m in ((r, 31), (g, 63), (b, 31))]
    return (r << 11) | (g << 5) | b


def from565(v):
    r = (v >> 11) & 31
    g = (v >> 5) & 63
    b = v & 31
    return np.stack([(r * 527 + 23) >> 6, (g * 259 + 33) >> 6, (b * 527 + 23) >> 6], -1).astype(np.uint8)


# ------------------------------------------------------------------------------------------------ input
def probe(path):
    out = subprocess.run([tool("ffprobe"), "-v", "error", "-select_streams", "v:0", "-show_entries",
                          "stream=width,height,r_frame_rate:format=duration", "-of", "json", path],
                         capture_output=True, text=True, check=True).stdout
    j = json.loads(out)
    s = j["streams"][0]
    return int(s["width"]), int(s["height"]), float(j["format"].get("duration", 0) or 0)


def frames(path, w, h, fps, seconds, scale_flags="area"):
    """yield RGB uint8 HxWx3 frames at `fps`, scaled to w x h (aspect already decided by the caller)"""
    vf = "fps=%g,scale=%d:%d:flags=%s,format=rgb24" % (fps, w, h, scale_flags)
    cmd = [tool("ffmpeg"), "-v", "error", "-nostdin", "-i", path]
    if seconds:
        cmd += ["-t", "%g" % seconds]
    cmd += ["-an", "-vf", vf, "-f", "rawvideo", "-"]
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE)
    n = w * h * 3
    try:
        while True:
            b = p.stdout.read(n)
            if len(b) < n:
                break
            yield np.frombuffer(b, np.uint8).reshape(h, w, 3)
    finally:
        p.stdout.close()
        p.wait()


def raw_frames(f, w, h):
    """RGB24 frames of w x h read from a binary stream (stdin) until it ends"""
    n = w * h * 3
    while True:
        b = f.read(n)
        if len(b) < n:
            break
        yield np.frombuffer(b, np.uint8).reshape(h, w, 3)


def fit(sw, sh, width):
    h = int(round(width * sh / sw / 2)) * 2
    return width, h


# ------------------------------------------------------------------------------------------------ encoder
def changed_blocks(cur, shown, blk, colour_thresh):
    """bool grid of blocks whose content differs from what the panel shows"""
    h, w = cur.shape[:2]
    nr, nc = (h + blk - 1) // blk, (w + blk - 1) // blk
    ph, pw = nr * blk - h, nc * blk - w
    if cur.ndim == 3:   # RGB uint8: biggest per-channel difference > thresh
        d = np.abs(cur.astype(np.int16) - shown.astype(np.int16)).max(axis=2)
        d = d > colour_thresh
    else:
        d = cur != shown
    d = np.pad(d, ((0, ph), (0, pw)))
    return d.reshape(nr, blk, nc, blk).any(axis=(1, 3))


def rects_from_blocks(grid, blk, w, h, maxrects):
    """merge changed blocks into rectangles: runs per block row, then identical runs of the rows below"""
    nr, nc = grid.shape
    runs = []
    for r in range(nr):
        row = grid[r]
        c = 0
        while c < nc:
            if row[c]:
                c0 = c
                while c < nc and row[c]:
                    c += 1
                runs.append([r, c0, c, 1])
            else:
                c += 1
    merged = []
    open_ = {}
    for r, c0, c1, _ in runs:
        k = (c0, c1)
        m = open_.get(k)
        if m is not None and m[0] + m[3] == r:
            m[3] += 1
        else:
            m = [r, c0, c1, 1]
            merged.append(m)
            open_[k] = m
    if len(merged) > maxrects:   # too many updates for the EPDC: one rectangle per band of rows
        rows = np.nonzero(grid.any(axis=1))[0]
        merged = []
        for r in rows:
            cols = np.nonzero(grid[r])[0]
            merged.append([r, cols[0], cols[-1] + 1, 1])
        if len(merged) > maxrects:
            cols = np.nonzero(grid.any(axis=0))[0]
            merged = [[rows[0], cols[0], cols[-1] + 1, rows[-1] - rows[0] + 1]]
    out = []
    for r, c0, c1, nrows in merged:
        x, y = c0 * blk, r * blk
        out.append((x, y, min(w, c1 * blk) - x, min(h, (r + nrows) * blk) - y))
    return out


def encode(args):
    prof = dict(PROFILES[args.profile])
    stream, progress = getattr(args, "stream", False), getattr(args, "progress", False)
    if args.input == "-":
        try:
            sw, sh = (int(x) for x in (getattr(args, "raw_size", "") or "").lower().split("x"))
        except ValueError:
            sys.exit("ktv-prerender: input - needs --raw-size WxH")
        W, H = sw, sh
        src_frames = raw_frames(sys.stdin.buffer, W, H)
    else:
        sw, sh, dur = probe(args.input)
        W, H = fit(sw, sh, args.width)
        src_frames = None
    fps = args.fps or prof["fps"]
    pixfmt = prof["pixfmt"]
    half = prof["half"]
    blk = 16
    key_every = max(1, int(round((args.key or 10) * fps)))
    t0 = time.time()
    if pixfmt in (1, 4):
        dith = Ditherer(args.dither, 2 if pixfmt == 1 else 16, args.hyst, H, W)
    rot = args.rot
    PW, PH = (H, W) if rot in (90, 270) else (W, H)
    out = open(args.output, "wb")
    fpsn, fpsd = int(round(fps * 1000)), 1000

    def header(count, idx_off):
        return struct.pack("<4sHHHHBBBBIIIIBBHIIHH", MAGIC, 1, HDR, PW, PH, pixfmt, blk,
                           1 if args.codec == "lz4" else 0, 1 if half else 0, fpsn, fpsd, count, idx_off, prof["wfm"],
                           prof["full"], prof["dither"], prof["cfa"], key_every, sw, sh).ljust(HDR, b"\0")
    # a stream: the real header first (frame count 0 = unknown, no index), so a reader can start at once
    out.write(header(0, 0) if stream else b"\0" * HDR)
    if stream:
        out.flush()
    index = []
    shown = None
    stats = dict(frames=0, rects=0, raw=0, payload=0, stored=0, blocks_changed=0, blocks=0, t_lz4=0.0)
    for n, rgb in enumerate(src_frames or frames(args.input, W, H, fps, args.seconds, args.scale)):
        f = apply_fx(rgb.astype(np.float32), prof["css"])
        if pixfmt in (1, 4):
            img = dith(luma(f))
        else:
            img = np.round(f).astype(np.uint8)
        if rot == 90:
            img = np.rot90(img, 3)
        elif rot == 180:
            img = np.rot90(img, 2)
        elif rot == 270:
            img = np.rot90(img, 1)
        img = np.ascontiguousarray(img)
        key = n % key_every == 0 or shown is None
        if key:
            grid = np.ones(((PH + blk - 1) // blk, (PW + blk - 1) // blk), bool)
        else:
            grid = changed_blocks(img, shown, blk, args.thresh)
        if pixfmt == 16:
            img565 = to565(img.astype(np.int32))
            # what the panel will show: the quantised picture, for changed blocks only
            panel = from565(img565)
        rects = rects_from_blocks(grid, blk, PW, PH, args.maxrects) if grid.any() else []
        if shown is None:
            shown = (panel if pixfmt == 16 else img).copy()
        payload = bytearray()
        rect_bytes = bytearray()
        for (x, y, w, h) in rects:
            if pixfmt == 16:
                src = img565
                if half:
                    sub = img565[y:y + h:2, x:x + w:2]  # (block-aligned, so x, y even)
                    # average the 2x2 cell in RGB, not just the top-left pixel
                    cell = img[y:y + h, x:x + w].astype(np.uint16)
                    hh, ww = (h + 1) // 2, (w + 1) // 2
                    cell = np.pad(cell, ((0, hh * 2 - h), (0, ww * 2 - w), (0, 0)), mode="edge")
                    avg = (cell.reshape(hh, 2, ww, 2, 3).sum(axis=(1, 3)) + 2) // 4
                    sub = to565(avg.astype(np.int32))
                    payload += pack(sub, 16)
                    up = np.repeat(np.repeat(from565(sub), 2, 0), 2, 1)[:h, :w]
                    shown[y:y + h, x:x + w] = up
                else:
                    payload += pack(src[y:y + h, x:x + w], 16)
                    shown[y:y + h, x:x + w] = panel[y:y + h, x:x + w]
            else:
                payload += pack(img[y:y + h, x:x + w], pixfmt)
                shown[y:y + h, x:x + w] = img[y:y + h, x:x + w]
            rect_bytes += struct.pack("<HHHHBBH", x, y, w, h, prof["wfm"], prof["full"], prof["dither"])
        codec = 0
        data = bytes(payload)
        if args.codec == "lz4" and payload:
            t1 = time.time()
            c = lz4_compress(payload)
            stats["t_lz4"] += time.time() - t1
            if len(c) < len(payload):
                data, codec = c, 1
        pts = int(round(n * 1000 / fps))
        rec = struct.pack("<IIHBBI", 16 + len(rect_bytes) + len(data), pts, len(rects), 1 if key else 0, codec,
                          len(payload)) + rect_bytes + data
        index.append(out.tell())
        out.write(rec)
        if stream:
            out.flush()
        if progress:
            sys.stdout.write("t=%.3f\n" % ((n + 1) / fps))
            sys.stdout.flush()
        stats["frames"] += 1
        stats["rects"] += len(rects)
        stats["raw"] += len(payload)
        stats["payload"] += len(rec)
        stats["blocks_changed"] += int(grid.sum())
        stats["blocks"] += grid.size
    if not stream:
        idx_off = out.tell()
        out.write(struct.pack("<%dI" % len(index), *index))
        out.seek(0)
        out.write(header(len(index), idx_off))
    out.close()
    size = os.path.getsize(args.output)
    secs = stats["frames"] / fps if stats["frames"] else 0
    stats.update(profile=args.profile, width=PW, height=PH, fps=fps, seconds=round(secs, 2), bytes=size,
                 mb_per_min=round(size / 1e6 / secs * 60, 2) if secs else 0,
                 kbit_s=round(size * 8 / 1000 / secs, 1) if secs else 0,
                 changed_share=round(stats["blocks_changed"] / max(1, stats["blocks"]), 3),
                 rects_per_frame=round(stats["rects"] / max(1, stats["frames"]), 1),
                 lz4_ratio=round(stats["raw"] / max(1, stats["payload"]), 2),
                 encode_s=round(time.time() - t0, 1), dither=args.dither if pixfmt in (1, 4) else None,
                 hyst=args.hyst if pixfmt in (1, 4) else None)
    stats["t_lz4"] = round(stats["t_lz4"], 1)
    print(json.dumps(stats))
    return stats


# ------------------------------------------------------------------------------------------------ decoder
class Reader:
    def __init__(self, path):
        self.buf = open(path, "rb").read()
        (magic, ver, hsz, self.w, self.h, self.pixfmt, self.blk, self.codec, self.flags, fn, fd, self.n, idx,
         self.wfm, self.full, self.dither, self.cfa, self.key, self.sw, self.sh) = struct.unpack_from(
            "<4sHHHHBBBBIIIIBBHIIHH", self.buf, 0)
        if magic != MAGIC or ver != 1:
            raise ValueError("not a KTVR v1 file")
        self.fps = fn / fd
        self.half = bool(self.flags & 1)
        if self.n == 0 and idx == 0:  # a stream (--stream): walk the records
            self.index = walk_records(self.buf, hsz)
            self.n = len(self.index)
        else:
            self.index = struct.unpack_from("<%dI" % self.n, self.buf, idx)

    def frame(self, i):
        o = self.index[i]
        size, pts, nr, fl, codec, raw = struct.unpack_from("<IIHBBI", self.buf, o)
        rects = [struct.unpack_from("<HHHHBBH", self.buf, o + 16 + 12 * k) for k in range(nr)]
        data = self.buf[o + 16 + 12 * nr:o + size]
        if codec == 1:
            data = lz4_decompress(data, raw)
        return pts, fl, rects, data

    def apply(self, canvas, rects, data):
        """canvas: HxW uint8 (grey 0..255) or HxWx3 uint8; writes the rectangles in"""
        p = 0
        for (x, y, w, h, wfm, full, dm) in rects:
            if self.pixfmt == 1:
                rb = (w + 7) // 8
                a = np.frombuffer(data, np.uint8, rb * h, p).reshape(h, rb)
                canvas[y:y + h, x:x + w] = np.unpackbits(a, axis=1)[:, :w] * 255
                p += rb * h
            elif self.pixfmt == 4:
                rb = (w + 1) // 2
                a = np.frombuffer(data, np.uint8, rb * h, p).reshape(h, rb)
                v = np.empty((h, rb * 2), np.uint8)
                v[:, 0::2], v[:, 1::2] = a >> 4, a & 15
                canvas[y:y + h, x:x + w] = v[:, :w] * 17
                p += rb * h
            else:
                sw, sh = ((w + 1) // 2, (h + 1) // 2) if self.half else (w, h)
                a = np.frombuffer(data, "<u2", sw * sh, p).reshape(sh, sw)
                rgb = from565(a)
                if self.half:
                    rgb = np.repeat(np.repeat(rgb, 2, 0), 2, 1)[:h, :w]
                canvas[y:y + h, x:x + w] = rgb
                p += 2 * sw * sh
        if p != len(data):
            raise ValueError("payload size mismatch %d != %d" % (p, len(data)))


def walk_records(buf, at=HDR):
    """offsets of the whole records of a stream (a partly written last record is left out)"""
    out = []
    while at + 16 <= len(buf):
        size = struct.unpack_from("<I", buf, at)[0]
        if size < 16 or at + size > len(buf):
            break
        out.append(at)
        at += size
    return out


def cmd_index(args):
    """a --stream file -> the same records with the frame count and index (seekable; what the bridge keeps)"""
    buf = open(args.file, "rb").read()
    if buf[:4] != MAGIC or len(buf) < HDR:
        sys.exit("ktv-prerender: not a KTVR file")
    hsz = struct.unpack_from("<H", buf, 6)[0]
    n, idx = struct.unpack_from("<II", buf, 24)
    offs = walk_records(buf, hsz) if not (n and idx) else list(struct.unpack_from("<%dI" % n, buf, idx))
    end = offs[-1] + struct.unpack_from("<I", buf, offs[-1])[0] if offs else hsz
    hdr = bytearray(buf[:hsz])
    struct.pack_into("<II", hdr, 24, len(offs), end)
    with open(args.output, "wb") as f:
        f.write(bytes(hdr) + buf[hsz:end] + struct.pack("<%dI" % len(offs), *offs))
    print(json.dumps(dict(frames=len(offs), bytes=end + 4 * len(offs))))


def decode_all(path):
    r = Reader(path)
    canvas = np.zeros((r.h, r.w, 3) if r.pixfmt == 16 else (r.h, r.w), np.uint8)
    for i in range(r.n):
        pts, fl, rects, data = r.frame(i)
        r.apply(canvas, rects, data)
        yield i, pts, rects, canvas


def write_pnm(path, img):
    with open(path, "wb") as f:
        if img.ndim == 2:
            f.write(b"P5 %d %d 255\n" % (img.shape[1], img.shape[0]))
        else:
            f.write(b"P6 %d %d 255\n" % (img.shape[1], img.shape[0]))
        f.write(np.ascontiguousarray(img).tobytes())


def cmd_decode(args):
    os.makedirs(args.outdir, exist_ok=True)
    for i, pts, rects, canvas in decode_all(args.file):
        if args.frames and i >= args.frames:
            break
        write_pnm(os.path.join(args.outdir, "f%05d.%s" % (i, "ppm" if canvas.ndim == 3 else "pgm")), canvas)


def cmd_info(args):
    r = Reader(args.file)
    sizes = []
    nrects = []
    for i in range(r.n):
        o = r.index[i]
        size, pts, nr, fl, codec, raw = struct.unpack_from("<IIHBBI", r.buf, o)
        sizes.append(size)
        nrects.append(nr)
    secs = r.n / r.fps
    print(json.dumps(dict(width=r.w, height=r.h, pixfmt=r.pixfmt, fps=r.fps, frames=r.n, half=r.half,
                          waveform=r.wfm, full=r.full, dither=r.dither, cfa=hex(r.cfa), bytes=len(r.buf),
                          mb_per_min=round(len(r.buf) / 1e6 / secs * 60, 2) if secs else 0,
                          frame_bytes_median=int(np.median(sizes)), frame_bytes_max=max(sizes),
                          rects_median=int(np.median(nrects)), rects_max=max(nrects))))


# ------------------------------------------------------------------------------------------------ eval
def gauss_blur(img, sigma):
    """separable Gaussian (reflect edges), float32; approximates the eye/viewing low-pass for halftones"""
    r = int(math.ceil(3 * sigma))
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k = (k / k.sum()).astype(np.float32)
    a = img.astype(np.float32)
    for axis in (0, 1):
        pad = [(0, 0)] * a.ndim
        pad[axis] = (r, r)
        p = np.pad(a, pad, mode="reflect")
        acc = np.zeros_like(a)
        for i, kv in enumerate(k):
            sl = [slice(None)] * a.ndim
            sl[axis] = slice(i, i + a.shape[axis])
            acc += kv * p[tuple(sl)]
        a = acc
    return a


def psnr(a, b):
    mse = float(np.mean((a.astype(np.float64) - b.astype(np.float64)) ** 2))
    return 99.0 if mse <= 1e-12 else 10 * math.log10(255 * 255 / mse)


def cmd_eval(args):
    """Picture quality of the prerendered file against the live (native engine) path, both compared with an
    ideal picture (source scaled with Lanczos straight to the video rectangle, the mode's colour curve, no
    quantisation). Live path emulated as kt_youtube's Native engine draws it today: ktvdec scales to half
    size (bilinear), Lua applies the same colour curve, upscales 2x nearest; for the 1-bit / 16-grey modes
    the panel's hardware ordered dither is emulated with an 8x8 Bayer matrix (the MTK matrix is unknown).
    Dithered pictures are compared after a Gaussian blur (sigma 1.0 px at 300 ppi, ~0.08 mm) as a stand-in
    for the eye. Also counts pixel flips per frame (e-ink transitions = ghosting + update area)."""
    prof = PROFILES[args.profile]
    sw, sh, dur = probe(args.input)
    W, H = fit(sw, sh, args.width)
    fps = args.fps or prof["fps"]
    pixfmt = prof["pixfmt"]
    tmp = args.ktvr
    if not tmp:
        sys.exit("eval needs --ktvr FILE (encoded from the same input, same --seconds)")
    hw, hh = W // 2, H // 2
    ideal = frames(args.input, W, H, fps, args.seconds, "lanczos")
    live_src = frames(args.input, hw, hh, fps, args.seconds, "bilinear")
    pre = decode_all(tmp)
    live_d = Ditherer("bayer", 2 if pixfmt == 1 else 16, 0, H, W) if pixfmt in (1, 4) else None
    res = dict(live=[], pre=[], live_flips=[], pre_flips=[])
    prev_live = prev_pre = None
    for k, (ide, liv, (i, pts, rects, canvas)) in enumerate(zip(ideal, live_src, pre)):
        f_ide = apply_fx(ide.astype(np.float32), prof["css"])
        f_liv = apply_fx(liv.astype(np.float32), prof["css"])
        f_liv = np.repeat(np.repeat(f_liv, 2, 0), 2, 1)
        if f_liv.shape[0] < H:
            f_liv = np.pad(f_liv, ((0, H - f_liv.shape[0]), (0, 0), (0, 0)), mode="edge")
        f_liv = f_liv[:H, :W]
        if pixfmt in (1, 4):
            q = 1 if pixfmt == 1 else 15
            ref = gauss_blur(luma(f_ide), args.sigma)
            lv = live_d(luma(f_liv)).astype(np.float32) * (255 / q)
            pr = canvas.astype(np.float32)
            res["live"].append(psnr(ref, gauss_blur(lv, args.sigma)))
            res["pre"].append(psnr(ref, gauss_blur(pr, args.sigma)))
            if prev_live is not None:
                res["live_flips"].append(float(np.mean(lv != prev_live)))
                res["pre_flips"].append(float(np.mean(pr != prev_pre)))
            prev_live, prev_pre = lv, pr.copy()
        else:
            ref = np.round(f_ide)
            lv = np.round(f_liv)
            res["live"].append(psnr(ref, lv))
            res["pre"].append(psnr(ref, canvas))
    out = dict(profile=args.profile, frames=len(res["live"]), sigma=args.sigma if pixfmt in (1, 4) else None,
               psnr_live=round(float(np.mean(res["live"])), 2), psnr_pre=round(float(np.mean(res["pre"])), 2))
    if res["live_flips"]:
        out["flips_live_pct"] = round(100 * float(np.mean(res["live_flips"])), 2)
        out["flips_pre_pct"] = round(100 * float(np.mean(res["pre_flips"])), 2)
    print(json.dumps(out))


def cmd_selftest(args):
    """LZ4 round trips, every profile encoded + decoded on a 2 s test pattern, and (if a C compiler is
    there) native/ktvdec/ktv_raw.c's picture compared byte for byte with this file's decoder."""
    import random
    import tempfile
    checks = fails = 0

    def check(ok, what):
        nonlocal checks, fails
        checks += 1
        if not ok:
            fails += 1
            print("FAIL", what)
    rnd = random.Random(5)
    for n in (0, 1, 12, 13, 100, 5000, 70000):
        for kind in ("rand", "rep", "mix"):
            if kind == "rand":
                b = bytes(rnd.randrange(256) for _ in range(n))
            elif kind == "rep":
                b = (b"\x55\xaa\x00" * (n // 3 + 1))[:n]
            else:
                b = bytes((i * 7 // 300) & 255 if (i // 997) % 2 else rnd.randrange(4) for i in range(n))
            check(lz4_decompress(lz4_compress(b), n) == b, "lz4 %s %d" % (kind, n))
    tmp = tempfile.mkdtemp(prefix="ktvr-selftest-")
    src = os.path.join(tmp, "src.mp4")
    subprocess.run([tool("ffmpeg"), "-v", "error", "-nostdin", "-f", "lavfi", "-i", "testsrc2=size=426x240:rate=30",
                    "-t", "2", "-c:v", "libx264", "-pix_fmt", "yuv420p", src], check=True)
    here = os.path.dirname(os.path.abspath(__file__))
    csrc = os.path.join(here, "..", "native", "ktvdec", "ktv_raw.c")
    cc = shutil.which("cc") or shutil.which("gcc")
    exe = os.path.join(tmp, "ktv_raw")
    if cc:
        r = subprocess.run([cc, "-O2", "-DKTV_RAW_MAIN", csrc, "-o", exe])
        check(r.returncode == 0, "build ktv_raw.c")
    for prof, width in [(p, 320) for p in sorted(PROFILES)] + [("grey", 331), ("colorhalf", 331), ("bw", 331)]:
        out = os.path.join(tmp, prof + ".ktvr")
        ns = argparse.Namespace(input=src, output=out, profile=prof, width=width, fps=0, seconds=0, dither="bayer",
                                hyst=4, thresh=12, key=1, codec="lz4", maxrects=40, scale="area", rot=0)
        import contextlib, io
        with contextlib.redirect_stdout(io.StringIO()):
            st = encode(ns)
        r = Reader(out)
        check(r.n == st["frames"] and r.n >= 4, "%s %d frame count" % (prof, width))
        last = None
        for i, pts, rects, canvas in decode_all(out):
            last = canvas.copy()
        check(last is not None and last.shape[:2] == (r.h, r.w), "%s %d decode" % (prof, width))
        if cc and os.path.exists(exe):
            pnm = os.path.join(tmp, prof + ".pnm")
            rr = subprocess.run([exe, "--dump", out, str(r.n - 1), pnm])
            ok = rr.returncode == 0 and os.path.exists(pnm)
            if ok:
                data = open(pnm, "rb").read()
                body = data[data.index(b"255\n") + 4:]
                ok = body == np.ascontiguousarray(last).tobytes()
            check(ok, "%s %d ktv_raw.c picture == Python decoder" % (prof, width))
    # --stream: raw RGB frames on stdin (as cc-bridge.py pipes them), header first, no index; `index` adds it
    W, H = 320, 180
    raw = subprocess.run([tool("ffmpeg"), "-v", "error", "-nostdin", "-i", src, "-vf",
                          "fps=8,scale=%d:%d:flags=area,format=rgb24" % (W, H), "-f", "rawvideo", "-"],
                         capture_output=True, check=True).stdout
    me = os.path.abspath(__file__)
    st_out, ix_out, ref_out = (os.path.join(tmp, n) for n in ("s.ktvr", "s-indexed.ktvr", "ref.ktvr"))
    r1 = subprocess.run([sys.executable, me, "encode", "-", st_out, "--stream", "--progress", "--profile", "bw",
                         "--raw-size", "%dx%d" % (W, H), "--fps", "8", "--key", "1"], input=raw, capture_output=True)
    ts = [ln for ln in r1.stdout.decode().splitlines() if ln.startswith("t=")]
    nfr = len(raw) // (W * H * 3)
    check(r1.returncode == 0 and len(ts) == nfr and ts[-1] == "t=%.3f" % (nfr / 8), "stream: one t= line per frame")
    sb = open(st_out, "rb").read()
    n0, i0 = struct.unpack_from("<II", sb, 24)
    check(sb[:4] == MAGIC and n0 == 0 and i0 == 0, "stream: header first, frame count 0, no index")
    rs = Reader(st_out)
    check(rs.n == nfr and rs.w == W and rs.h == H, "stream: a reader walks %d records (%d)" % (nfr, rs.n))
    check(len(walk_records(sb[:len(sb) - 5])) == nfr - 1, "stream cut inside the last record: that record waits")
    r2 = subprocess.run([sys.executable, me, "index", st_out, ix_out], capture_output=True)
    ri = Reader(ix_out)
    check(r2.returncode == 0 and ri.n == nfr, "index: frame count and index written")
    check(open(ix_out, "rb").read()[64:64 + len(sb) - 64] == sb[64:], "index: the same records, byte for byte")
    with open(os.path.join(tmp, "src.rgb"), "wb") as f:
        f.write(raw)
    rr = subprocess.run([sys.executable, me, "encode", "-", ref_out, "--profile", "bw", "--raw-size", "%dx%d" % (W, H),
                         "--fps", "8", "--key", "1"], stdin=open(os.path.join(tmp, "src.rgb"), "rb"), capture_output=True)
    check(rr.returncode == 0 and open(ref_out, "rb").read() == open(ix_out, "rb").read(),
          "stream + index == the same frames encoded as a whole file")
    last_s = last_i = None
    for _i, _p, _r, cv in decode_all(st_out):
        last_s = cv.copy()
    for _i, _p, _r, cv in decode_all(ix_out):
        last_i = cv.copy()
    check(last_s is not None and np.array_equal(last_s, last_i), "stream and indexed file: same last picture")
    if cc and os.path.exists(exe):
        pnm = os.path.join(tmp, "s.pnm")
        rr = subprocess.run([exe, "--dump", ix_out, str(nfr - 1), pnm])
        ok = rr.returncode == 0 and os.path.exists(pnm)
        if ok:
            data = open(pnm, "rb").read()
            ok = data[data.index(b"255\n") + 4:] == np.ascontiguousarray(last_i).tobytes()
        check(ok, "indexed stream: ktv_raw.c picture == Python decoder")
    shutil.rmtree(tmp, ignore_errors=True)
    print("%d checks, %d failed" % (checks, fails))
    sys.exit(1 if fails else 0)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    e = sub.add_parser("encode")
    e.add_argument("input")
    e.add_argument("output")
    e.add_argument("--profile", default="bw", choices=sorted(PROFILES))
    e.add_argument("--width", type=int, default=1072)
    e.add_argument("--fps", type=float, default=0)
    e.add_argument("--seconds", type=float, default=0)
    e.add_argument("--dither", default="bayer", choices=["bayer", "blue"])
    e.add_argument("--hyst", type=float, default=4, help="dither hysteresis, 1/255ths of a level step (0: off)")
    e.add_argument("--thresh", type=int, default=12, help="colour: block counts as changed above this")
    e.add_argument("--key", type=float, default=10, help="seconds between key frames (seek points)")
    e.add_argument("--codec", default="lz4", choices=["lz4", "raw"])
    e.add_argument("--maxrects", type=int, default=40)
    e.add_argument("--scale", default="area", help="ffmpeg scale flags (area, lanczos, bilinear)")
    e.add_argument("--rot", type=int, default=0, choices=[0, 90, 180, 270])
    e.add_argument("--raw-size", default="", help="input -: size of the raw RGB24 frames on stdin, WxH")
    e.add_argument("--stream", action="store_true", help="header first, no index (playable while written)")
    e.add_argument("--progress", action="store_true", help='"t=<seconds>" on stdout after each frame')
    x = sub.add_parser("index")
    x.add_argument("file")
    x.add_argument("output")
    d = sub.add_parser("decode")
    d.add_argument("file")
    d.add_argument("outdir")
    d.add_argument("--frames", type=int, default=0)
    i = sub.add_parser("info")
    i.add_argument("file")
    v = sub.add_parser("eval")
    v.add_argument("input")
    v.add_argument("--ktvr", required=True)
    v.add_argument("--profile", default="bw", choices=sorted(PROFILES))
    v.add_argument("--width", type=int, default=1072)
    v.add_argument("--fps", type=float, default=0)
    v.add_argument("--seconds", type=float, default=0)
    v.add_argument("--sigma", type=float, default=1.0)
    sub.add_parser("format")
    sub.add_parser("selftest")
    a = ap.parse_args()
    if a.cmd == "encode":
        encode(a)
    elif a.cmd == "decode":
        cmd_decode(a)
    elif a.cmd == "index":
        cmd_index(a)
    elif a.cmd == "info":
        cmd_info(a)
    elif a.cmd == "eval":
        cmd_eval(a)
    elif a.cmd == "selftest":
        cmd_selftest(a)
    else:
        print(FORMAT)


if __name__ == "__main__":
    main()
