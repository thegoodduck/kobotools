# Frame-to-frame stability of 1-bit dithers for e-ink video (PC simulation, no device).
# Usage: python3 -I dither_flip_sim.py CLIP[@JPEGQ] ...   prints markdown tables (flips/frame, changed 32-px blocks, blurred PSNR)
import numpy as np, subprocess, sys, io
from PIL import Image
W, H, EVERY = 536, 302, 4

def frames(path, jpeg_q=None):
    p = subprocess.run(["/usr/local/bin/ffmpeg", "-v", "error", "-i", path, "-vf",
        f"select=not(mod(n\\,{EVERY})),scale={W}:{H}:flags=bilinear,format=gray", "-vsync", "0",
        "-f", "rawvideo", "-"], capture_output=True, check=True).stdout
    a = np.frombuffer(p, np.uint8).reshape(-1, H, W)
    if jpeg_q:
        out = []
        for f in a:
            b = io.BytesIO(); Image.fromarray(f).save(b, "JPEG", quality=jpeg_q); b.seek(0)
            out.append(np.asarray(Image.open(b).convert("L")))
        a = np.stack(out)
    return a.astype(np.float32)

def gauss_kernel(n, s):
    y, x = np.mgrid[0:n, 0:n]; y = np.minimum(y, n - y); x = np.minimum(x, n - x)
    return np.exp(-(x*x + y*y) / (2 * s * s))

def void_and_cluster(n=64, s=1.5, seed=0):
    rng = np.random.default_rng(seed); K = gauss_kernel(n, s)
    def energy(bits): return np.real(np.fft.ifft2(np.fft.fft2(bits) * np.fft.fft2(K)))
    bits = np.zeros((n, n), bool); bits.flat[rng.choice(n*n, n*n//10, replace=False)] = True
    while True:  # make initial pattern well spread
        e = energy(bits); c = np.unravel_index(np.where(bits, e, -1e9).argmax(), e.shape); bits[c] = False
        e = energy(bits); v = np.unravel_index(np.where(~bits, e, 1e9).argmin(), e.shape)
        if v == c: bits[c] = True; break
        bits[v] = True
    rank = np.zeros((n, n), int); ones = int(bits.sum()); b = bits.copy(); e = energy(b)
    for r in range(ones - 1, -1, -1):
        c = np.unravel_index(np.where(b, e, -1e9).argmax(), e.shape); b[c] = False; rank[c] = r
        e -= np.roll(np.roll(K, c[0], 0), c[1], 1)
    b = bits.copy(); e = energy(b)
    for r in range(ones, n*n):
        v = np.unravel_index(np.where(~b, e, 1e9).argmin(), e.shape); b[v] = True; rank[v] = r
        e += np.roll(np.roll(K, v[0], 0), v[1], 1)
    return (rank + 0.5) / (n*n) * 255

def bayer(n):
    m = np.array([[0]])
    while m.shape[0] < n: m = np.block([[4*m, 4*m+2], [4*m+3, 4*m+1]])
    return (m + 0.5) / (n*n) * 255

def tile(mask):
    n = mask.shape[0]; return np.tile(mask, (H // n + 1, W // n + 1))[:H, :W]

def fs(img):
    a = img.copy(); out = np.zeros_like(a, bool)
    for y in range(H):
        row, nxt = a[y], a[y+1] if y + 1 < H else None
        for x in range(W):
            o = row[x] >= 128; out[y, x] = o; e = row[x] - (255.0 if o else 0.0)
            if x + 1 < W: row[x+1] += e * 7/16
            if nxt is not None:
                if x > 0: nxt[x-1] += e * 3/16
                nxt[x] += e * 5/16
                if x + 1 < W: nxt[x+1] += e * 1/16
    return out

def blur(a, s=1.2):
    k = np.exp(-np.arange(-4, 5)**2 / (2*s*s)); k /= k.sum()
    a = np.apply_along_axis(lambda r: np.convolve(r, k, "same"), 1, a)
    return np.apply_along_axis(lambda c: np.convolve(c, k, "same"), 0, a)

def run(fr, method, T):
    prev = None; prev_in = None; flips = []; blocks = []; psnr = []
    for f in fr:
        src = f
        if method.startswith("dz"):  # per-pixel deadband on the input
            d = float(method.split("+")[0][2:])
            if prev_in is not None: f = np.where(np.abs(f - prev_in) < d, prev_in, f)
            prev_in = f
        if method == "fs": out = fs(f)
        else:
            t = T[method.split("+")[-1].split("_")[0]]
            out = f >= t
            if "_h" in method and prev is not None:
                h = float(method.split("_h")[1]); keep = np.abs(f - t) < h; out = np.where(keep, prev, out)
        if prev is not None:
            ch = out != prev; flips.append(ch.mean())
            bb = ch[:H//32*32, :W//32*32].reshape(H//32, 32, W//32, 32).mean(axis=(1, 3))
            blocks.append((bb > 0.02).mean())
        mse = ((blur(out * 255.0) - blur(src))**2).mean(); psnr.append(10 * np.log10(255**2 / mse))
        prev = out
    return 100*np.mean(flips), 100*np.mean(blocks), np.mean(psnr)

if __name__ == "__main__":
    T = {"bayer4": tile(bayer(4)), "bayer8": tile(bayer(8)), "bn": tile(void_and_cluster())}
    methods = ["fs", "bayer4", "bayer8", "bn", "bn_h8", "bn_h16", "dz6+bn", "dz10+bn", "dz6+bn_h8"]
    for clip in sys.argv[1:]:
        path, q = (clip.split("@") + [None])[:2]
        fr = frames(path, int(q) if q else None)
        print(f"## {clip}: {len(fr)} frames at {W}x{H}, every {EVERY}th source frame")
        print("| method | pixels flipped / frame % | 32px blocks with >2% flipped % | blurred PSNR dB |")
        print("|---|---|---|---|")
        for m in methods:
            a, b, c = run(fr, m, T); print(f"| {m} | {a:.2f} | {b:.1f} | {c:.2f} |", flush=True)
