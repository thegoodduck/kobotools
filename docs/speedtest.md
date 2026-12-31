# Kobo video speed test

One test on the Kobo answers the open questions about the YouTube app's Native video engine (ktvdec):
which picture converter is faster, 1 or 2 decoder threads, whether to show 10 pictures a second
instead of 15, H.264 or VP9, colour or grey, big or half size, how much the PC transcode helps, how
fast the Wi-Fi is from the PC, and how fast the Kobo writes to its storage.
It takes about 3–5 minutes, changes no settings, does not touch Nickel or the screen, and deletes
everything it made except one small results file. That file has no serial number, no password or
token, and no network names or addresses.
For what the YouTube app's speed settings do and how to set up PC transcode, see
[YouTube: faster video](guide.md#youtube-faster-video) in the guide.

## 5 steps

1. **Make the test videos on the PC.** Plug the Kobo in by USB (so it shows up as a drive), then in
   the kobotools folder on the PC run:

   ```
   python3 tools/speedtest-report.py make-clips /run/media/$USER/KOBOeReader/.kobotools/speedtest
   ```

   It needs ffmpeg (`sudo apt install ffmpeg`). It writes four short videos and the test script
   to the Kobo. Optional: add `--source some-video.mp4` to cut them from a real video you have
   instead of a test pattern; real videos give more realistic numbers.

2. **Unplug the Kobo** (eject it first). Keep it charging if you like.

3. **Open a command line on the Kobo**: KOReader's Terminal emulator (in KOReader's Tools menu), or
   SSH from the PC if KOReader's SSH server is on (`ssh -p 2222 root@<the Kobo's address>`).

4. **Run the test** and wait until it prints the results file (about 3–5 minutes; keep the
   Terminal open, don't let the Kobo go to sleep):

   ```
   sh /mnt/onboard/.kobotools/speedtest/device-speedtest.sh
   ```

   The last line is the file, e.g. `/mnt/onboard/.kobotools/speedtest/results-20270102-181500.txt`.
   If the PC bridge (`cc-bridge.py`) is running, the test also measures the Wi-Fi speed from it;
   if not, that part is skipped.

5. **Read or send the result.** Plug the Kobo into the PC again. The file is in the hidden
   `.kobotools/speedtest` folder on the Kobo drive (Ctrl+H shows hidden folders). Send that file
   back, or read it yourself:

   ```
   python3 tools/speedtest-report.py report /run/media/$USER/KOBOeReader/.kobotools/speedtest/results-*.txt
   ```

   It prints a short table and the decisions the numbers imply. When you are done, the whole
   `.kobotools/speedtest` folder can be deleted.

## What the report means

- **x real**: how many seconds of video ktvdec gets through per second, running flat out.
  1 or more keeps up; about 1.3 or more leaves time for KOReader to draw on the screen.
- **CPU %**: CPU time per second of video; 100 is one whole core (the Clara Colour has two).
- **conv ms**: CPU time to turn one decoded picture into the screen's format.
- **dec ms**: time per source frame spent reading and decoding.
- Each number is the median of 3 runs. "spread" after a line means the 3 runs differed a lot
  (something else was busy): run the test again.

## Notes for developers

- Tests, in the order they run (later ones are skipped if the time budget of 270 s runs out):
  `base` (what the player runs today: H.264 480p to 1072x604 colour, `-t 2 --fps 15`), `sws`, `t1`,
  `fps10`, `vp9`, `grey`, `pc`, `half`, `fast1`, `vp9t1`, `greysws`, `pchalf`, `pcgrey`, `pct1`,
  `halfsws`, `rot`, `rotsws`. Each is 3 runs of `ktvdec --bench` on a 6 s clip.
- The `pc_*.mp4` clips are made with cc-bridge.py's own `/api/yt` ffmpeg command (imported from it),
  so they match what the PC transcode sends.
- Wi-Fi: 5 pings, then 3 downloads of the largest file in the bridge's update manifest (usually
  ktvdec, ~4 MB) into a byte counter (nothing is stored). Flash: 3 x 8 MB written with `sync` in
  `.kobotools/speedtest`, deleted at once.
- `python3 tools/speedtest-report.py selftest [--quick]` checks the decision rules on made-up
  results, then runs the script under busybox ash or dash with a fake Kobo root, the ARM ktvdec under
  qemu-arm-static and the real cc-bridge handler on 127.0.0.1. qemu timings say nothing about the
  Kobo (qemu emulates NEON slowly, so it even makes swscale look faster than ktv_conv).
