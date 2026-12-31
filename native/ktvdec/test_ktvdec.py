#!/usr/bin/env python3
"""End-to-end checks of the ARM ktvdec under qemu-arm-static, through its shared memory (what ktvideo.lua reads):
  - the dithered formats (-f y8d / y8d16 / y1) against tools/ktv-prerender.py's own Ditherer, on a still picture
    placed off-centre (the dither is anchored to the shared picture);
  - KTVR playback (prerendered files from tools/ktv-prerender.py encode): the last picture, a seek while paused
    and the colour path, against the prerenderer's own Python decoder.
Run by native/ktvdec/test-ktvdec.sh:  test_ktvdec.py KTVDEC_ARM SCRATCH_DIR
Prints "<N> checks, <M> failed" and exits 1 on a failure."""
import importlib.util, os, struct, subprocess, sys, time
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
spec = importlib.util.spec_from_file_location("ktvpre", os.path.join(ROOT, "tools", "ktv-prerender.py"))
P = importlib.util.module_from_spec(spec)
spec.loader.exec_module(P)

ktvdec, tmp = sys.argv[1], sys.argv[2]
n = bad = 0


def check(ok, what):
    global n, bad
    n += 1
    if not ok:
        bad += 1
        print("FAIL " + what)


def ff(*args):
    subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y"] + list(args), check=True)


class Run:
    """ktvdec --shm under qemu; read its header and picture"""

    def __init__(self, url, w, h, fmt, extra=()):
        self.shm = os.path.join(tmp, "t.shm")
        if os.path.exists(self.shm):
            os.remove(self.shm)
        self.p = subprocess.Popen(["qemu-arm-static", ktvdec, "--shm", self.shm, "-w", str(w), "-h", str(h), "-f", fmt, "--conv", "ktv"]
                                  + list(extra) + [url], stdin=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self.w, self.h = w, h

    def hdr(self):
        try:
            with open(self.shm, "rb") as f:
                b = f.read(128)
        except OSError:
            return None
        if len(b) < 128 or b[:4] != b"KTVF":
            return None
        u = struct.unpack_from("<11I", b, 0)
        return {"w": u[2], "h": u[3], "stride": u[4], "fmt": u[5], "seq": u[6], "pts": struct.unpack_from("<q", b, 32)[0],
                "eof": u[10], "state": struct.unpack_from("<I", b, 44)[0], "err": b[80:128].split(b"\0")[0].decode()}

    def wait(self, cond, timeout=30):
        t = time.time()
        while time.time() - t < timeout:
            h = self.hdr()
            if h and h["seq"] % 2 == 0 and cond(h):
                return h
            time.sleep(0.05)
        return None

    def picture(self):
        h = self.hdr()
        with open(self.shm, "rb") as f:
            f.seek(128)
            data = f.read(h["stride"] * h["h"])
        return np.frombuffer(data, np.uint8).reshape(h["h"], h["stride"])

    def cmd(self, s):
        self.p.stdin.write((s + "\n").encode())
        self.p.stdin.flush()

    def stop(self):
        try:
            self.cmd("q")
            self.p.stdin.close()
        except OSError:
            pass
        try:
            self.p.wait(10)
        except subprocess.TimeoutExpired:
            self.p.kill()


# ------------------------------------------------------------------ dithered formats
W, H = 320, 176
rng = np.random.default_rng(3)
yy, xx = np.mgrid[0:H, 0:W]
img = np.clip(xx * 255.0 / W + 25 * np.sin(yy / 9.0) + rng.normal(0, 6, (H, W)), 0, 255).astype(np.uint8)
pgm = os.path.join(tmp, "still.pgm")
P.write_pnm(pgm, img)
still = os.path.join(tmp, "still.mp4")
# lossless, so every decoded frame is the same picture (then hysteresis cannot change anything)
ff("-loop", "1", "-r", "10", "-i", pgm, "-t", "1.5", "-c:v", "libx264", "-qp", "0", "-pix_fmt", "yuv420p", still)
raw = subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-i", still, "-frames:v", "1", "-f", "rawvideo",
                      "-pix_fmt", "yuv420p", "-"], capture_output=True, check=True).stdout
Y = np.frombuffer(raw[:W * H], np.uint8).reshape(H, W).astype(np.int32)
grey = np.clip(((np.maximum(Y - 16, 0)) * 149 + 64) >> 7, 0, 255).astype(np.float64)  # ktv_conv's limited -> full

OW = 330  # 5 px bars left and right: the picture sits at x = 5
for fmt, levels in (("y8d", 2), ("y8d16", 16), ("y1", 2)):
    for hyst in (0, 4):
        x0 = 0 if fmt == "y1" else 5   # y1 puts the picture on a byte
        canvas = np.zeros((H, OW))
        canvas[:, x0:x0 + W] = grey
        want = P.Ditherer("bayer", levels, 0, H, OW)(canvas)[:, x0:x0 + W]
        r = Run(still, OW, H, fmt, ["--hyst", str(hyst)])
        h = r.wait(lambda h: h["state"] == 4)
        check(h is not None, "%s hyst %d: played to the end" % (fmt, hyst))
        if h:
            check(h["fmt"] == {"y8d": 3, "y8d16": 4, "y1": 5}[fmt], "%s: format number in the header" % fmt)
            pic = r.picture()
            if fmt == "y1":
                check(h["stride"] == 48, "y1: stride = bytes of bits, rounded to 16 (%d)" % h["stride"])
                got = np.unpackbits(pic, axis=1)[:, x0:x0 + W]
                check(np.array_equal(got, want), "y1 hyst %d = ktv-prerender's Ditherer (%d px differ)" % (hyst, int((got != want).sum())))
            else:
                got = pic[:, x0:x0 + W]
                ref = want.astype(np.uint8) * (255 // (levels - 1))
                check(np.array_equal(got, ref), "%s hyst %d = ktv-prerender's Ditherer (%d px differ)" % (fmt, hyst, int((got != ref).sum())))
                check(not pic[:, :x0].any() and not pic[:, x0 + W:OW].any(), "%s: bars stay black" % fmt)
        r.stop()

# the grey curve (--curve A,D, a mode's contrast / brightness) comes before the dither
sa, sd = "%.4f" % (1.35 * 1.05), "%.4f" % (((0 - 0.5) * 1.35 + 0.5) * 1.05)  # GREY_CSS: contrast(1.35) brightness(1.05)
A, D = float(sa), float(sd)
qa, qd = int(A * 64 + 0.5), int(np.sign(D) * np.floor(abs(D) * 255 * 64 + 0.5))
curved = np.clip((np.clip(grey.astype(np.int64) * qa + qd, 0, 65535) + 32) >> 6, 0, 255).astype(np.float64)
canvas = np.zeros((H, OW))
canvas[:, 5:5 + W] = curved
want = P.Ditherer("bayer", 2, 0, H, OW)(canvas)[:, 5:5 + W].astype(np.uint8) * 255
r = Run(still, OW, H, "y8d", ["--curve", sa + "," + sd])
h = r.wait(lambda h: h["state"] == 4)
got = r.picture()[:, 5:5 + W] if h else None
check(h is not None and np.array_equal(got, want), "y8d --curve: curve then dither")
r.stop()

# ------------------------------------------------------------------ KTVR playback
clip = os.path.join(tmp, "clip.mp4")
ff("-f", "lavfi", "-i", "testsrc2=s=480x270:r=30:d=3", "-c:v", "libx264", "-preset", "veryfast", "-pix_fmt", "yuv420p", clip)
for prof, fmt in (("bw", "y8"), ("bw", "bgrx"), ("colorhalf", "bgrx"), ("grey", "y8d16")):
    kv = os.path.join(tmp, "c_%s.ktvr" % prof)
    if not os.path.exists(kv):
        subprocess.run([sys.executable, os.path.join(ROOT, "tools", "ktv-prerender.py"), "encode", clip, kv, "--profile", prof,
                        "--width", "400", "--key", "1"], check=True, capture_output=True)
    rd = P.Reader(kv)
    frames = list((i, pts, c.copy()) for i, pts, rects, c in P.decode_all(kv))
    OWK, OHK = 420, 240
    x0, y0 = (OWK - rd.w) // 2, (OHK - rd.h) // 2

    def view(pic):
        if fmt == "bgrx":
            px = pic[:, :OWK * 4].reshape(OHK, OWK, 4)[y0:y0 + rd.h, x0:x0 + rd.w]
            return px[..., 2::-1] if True else px  # BGRX -> RGB
        return pic[y0:y0 + rd.h, x0:x0 + rd.w]

    def ref(k):
        c = frames[k][2]
        if fmt != "bgrx" and c.ndim == 3:
            return ((c[..., 0].astype(int) * 54 + c[..., 1].astype(int) * 183 + c[..., 2].astype(int) * 19) >> 8).astype(np.uint8)
        if fmt == "bgrx" and c.ndim == 2:
            return np.repeat(c[..., None], 3, 2)
        return c

    r = Run(kv, OWK, OHK, fmt)
    h = r.wait(lambda h: h["state"] == 4)
    check(h is not None, "KTVR %s -> %s: played to the end" % (prof, fmt))
    if h:
        got, want = view(r.picture()), ref(len(frames) - 1)
        check(np.array_equal(got, want), "KTVR %s -> %s: last picture = Python decoder (%d px differ)" % (prof, fmt, int((got != want).any(axis=-1).sum() if got.ndim == 3 else (got != want).sum())))
        check(abs(h["pts"] / 1000 - frames[-1][1]) < 1, "KTVR %s: last pts %d ms" % (prof, h["pts"] // 1000))
        # seek while paused: the picture of the frame at or before the target, drawn from its key frame
        r.cmd("p")
        tgt = 1.6
        k = max(i for i, pts, c in frames if pts <= tgt * 1000)
        r.cmd("s %.3f" % tgt)
        h2 = r.wait(lambda h: h["state"] == 2 and abs(h["pts"] / 1000 - frames[k][1]) < 1, 20)
        check(h2 is not None, "KTVR %s: seek while paused shows frame %d (pts %d)" % (prof, k, frames[k][1]))
        if h2:
            got, want = view(r.picture()), ref(k)
            check(np.array_equal(got, want), "KTVR %s: picture after the seek = Python decoder, frame %d" % (prof, k))
    r.stop()

# a picture larger than the output is refused with an error (not drawn out of bounds)
r = Run(os.path.join(tmp, "c_bw.ktvr"), 200, 100, "y8")
h = r.wait(lambda h: h["state"] == 5, 15)
check(h is not None and "larger" in h["err"], "KTVR larger than the output: error state")
r.stop()

print("%d checks, %d failed" % (n, bad))
sys.exit(1 if bad else 0)
