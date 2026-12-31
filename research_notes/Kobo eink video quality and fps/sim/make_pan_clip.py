# make a synthetic 'natural' panning clip: 1/f noise texture + film grain, raw grey frames piped to ffmpeg
# Usage: python3 -I make_pan_clip.py OUT.mp4   (synthetic 1/f-noise camera pan, 10 s, 854x480, x264 CRF 30)
import numpy as np, subprocess, sys
rng = np.random.default_rng(1)
H, W = 1200, 2400
f = np.fft.fftfreq(H)[:, None]; g = np.fft.fftfreq(W)[None, :]
r = np.sqrt(f*f + g*g); r[0, 0] = 1
spec = (rng.normal(size=(H, W)) + 1j*rng.normal(size=(H, W))) / r**1.0
tex = np.real(np.fft.ifft2(spec)); tex = (tex - tex.min()) / (tex.max() - tex.min())
tex = np.clip((tex - 0.5) * 1.6 + 0.5, 0, 1) * 255
out = sys.argv[1]
p = subprocess.Popen(["/usr/local/bin/ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "gray", "-s", "854x480",
    "-r", "30", "-i", "-", "-c:v", "libx264", "-crf", "30", "-pix_fmt", "yuv420p", out], stdin=subprocess.PIPE)
for i in range(300):
    x = int(4 * i + 20 * np.sin(i / 15)); y = int(1.5 * i)
    fr = tex[y:y+480, x:x+854] + rng.normal(0, 4, (480, 854))
    p.stdin.write(np.clip(fr, 0, 255).astype(np.uint8).tobytes())
p.stdin.close(); p.wait()
