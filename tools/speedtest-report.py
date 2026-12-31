#!/usr/bin/env python3
"""speedtest-report: the PC side of tools/device-speedtest.sh (the Kobo's video engine speed test).

  python3 tools/speedtest-report.py make-clips OUTDIR [--source VIDEO] [--seconds 6]
      Makes the test clips with this PC's ffmpeg into OUTDIR/clips and copies device-speedtest.sh to
      OUTDIR. Point OUTDIR at the Kobo: <KOBO>/.kobotools/speedtest (e.g. /run/media/$USER/KOBOeReader/...).
      Clips: h264_480p.mp4 and vp9_480p.webm (like YouTube's 480p streams), pc_1072x604.mp4 and
      pc_536x302.mp4 (made with exactly the ffmpeg settings of cc-bridge.py's /api/yt transcode).
      Without --source the picture is ffmpeg's moving test pattern with grain; --source takes the first
      seconds of any video you have (a real video gives more realistic numbers).
  python3 tools/speedtest-report.py report RESULTS.txt
      A short table (medians of the runs) and the decisions the numbers imply.
  python3 tools/speedtest-report.py selftest [--quick]
      Offline test: the decision rules on made-up results, then make-clips + device-speedtest.sh under
      busybox ash with a fake Kobo root, the ARM ktvdec under qemu-arm-static and the real cc-bridge handler
      on 127.0.0.1, then the report on that output. qemu numbers mean nothing for the Kobo.

Stdlib only. ffmpeg (and ffprobe) are needed for make-clips only.
"""
import argparse
import importlib.util
import json
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import threading

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
SCRIPT = os.path.join(HERE, "device-speedtest.sh")
SECONDS = 6

# ------------------------------------------------------------------ make-clips


def load_bridge():
    """cc-bridge.py as a module (its /api/yt ffmpeg settings, and its HTTP handler for the self-test)."""
    spec = importlib.util.spec_from_file_location("ccbridge_for_speedtest", os.path.join(HERE, "cc-bridge.py"))
    B = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(B)
    return B


def run(cmd, what):
    r = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    if r.returncode != 0:
        sys.exit("%s failed: %s" % (what, r.stderr.decode("utf-8", "replace")[-400:]))


def probe(ffprobe, path):
    info = {}
    if ffprobe:
        r = subprocess.run([ffprobe, "-v", "error", "-select_streams", "v:0", "-show_entries",
                            "stream=codec_name,profile,width,height,r_frame_rate:format=duration", "-of", "json", path],
                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        try:
            j = json.loads(r.stdout.decode() or "{}")
            s = (j.get("streams") or [{}])[0]
            num, _, den = (s.get("r_frame_rate") or "0/1").partition("/")
            info = {"codec": s.get("codec_name"), "profile": (s.get("profile") or "").replace(" ", "_"),
                    "w": s.get("width"), "h": s.get("height"),
                    "fps": round(float(num) / float(den or 1), 2) if float(den or 1) else 0,
                    "dur": round(float((j.get("format") or {}).get("duration") or 0), 2)}
        except (ValueError, ZeroDivisionError):
            info = {}
    return info


def make_clips(outdir, source=None, seconds=SECONDS, ffmpeg=None):
    ff = ffmpeg or shutil.which(os.environ.get("KT_FFMPEG", "ffmpeg"))
    if not ff:
        sys.exit("ffmpeg is not installed on this PC (e.g. sudo apt install ffmpeg)")
    ffprobe = shutil.which(os.path.join(os.path.dirname(ff), "ffprobe")) or shutil.which("ffprobe")
    enc = subprocess.run([ff, "-hide_banner", "-encoders"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout.decode()
    for e in ("libx264", "libvpx-vp9"):
        if e not in enc:
            sys.exit("this ffmpeg has no %s encoder" % e)
    clips = os.path.join(outdir, "clips")
    os.makedirs(clips, exist_ok=True)
    B = load_bridge()
    q = ["-nostdin", "-hide_banner", "-loglevel", "error", "-y"]
    with tempfile.TemporaryDirectory(prefix="kt-clips-") as tmp:
        # the "YouTube source": 720p30, nearly lossless, so every clip below is encoded from the same picture
        master = os.path.join(tmp, "master.mkv")
        vf = "scale=w=1280:h=720:force_original_aspect_ratio=decrease:force_divisible_by=2,fps=30,format=yuv420p"
        if source:
            inp = ["-i", source, "-t", str(seconds)]
            src_name = "file"
        else:
            # moving test pattern + film-like grain (flat synthetic pictures decode unrealistically fast)
            inp = ["-f", "lavfi", "-i", "testsrc2=size=1280x720:rate=30:duration=%d" % seconds]
            vf = "noise=alls=10:allf=t+u," + vf
            src_name = "testsrc2+grain"
        print("master (%s, %d s)" % (src_name, seconds))
        run([ff] + q + inp + ["-an", "-vf", vf, "-c:v", "libx264", "-preset", "ultrafast", "-crf", "10", master], "master")
        made = []
        # like YouTube's itag 135 (avc1 Main, 854x480 ~1 Mbit/s, B-frames) and itag 244 (VP9 ~0.7 Mbit/s)
        h264 = os.path.join(clips, "h264_480p.mp4")
        print("h264_480p.mp4")
        run([ff] + q + ["-i", master, "-vf", "scale=-2:480", "-c:v", "libx264", "-profile:v", "main", "-preset", "medium",
                        "-b:v", "1000k", "-maxrate", "1400k", "-bufsize", "2000k", "-g", "60", "-bf", "3",
                        "-pix_fmt", "yuv420p", "-an", "-movflags", "+faststart", h264], "H.264 clip")
        made.append(("h264_480p.mp4", "h264"))
        vp9 = os.path.join(clips, "vp9_480p.webm")
        print("vp9_480p.webm")
        run([ff] + q + ["-i", master, "-vf", "scale=-2:480", "-c:v", "libvpx-vp9", "-b:v", "700k", "-minrate", "350k",
                        "-maxrate", "1000k", "-g", "60", "-deadline", "good", "-cpu-used", "2", "-row-mt", "1",
                        "-tile-columns", "1", "-pix_fmt", "yuv420p", "-an", vp9], "VP9 clip")
        made.append(("vp9_480p.webm", "vp9"))
        # the PC bridge's transcode, with cc-bridge.py's own command (the app asks for its player size, fps 10)
        for w, h in ((1072, 604), (536, 302)):
            name = "pc_%dx%d.mp4" % (w, h)
            print(name)
            p = B.yt_profile({"w": w, "h": h, "fps": 10})
            cmd = B.yt_ffmpeg_args(ff, [(master, {})], p, os.path.join(clips, name), None)
            cmd = [c for c in cmd if c not in ("-progress", "pipe:1", "-nostats")]
            run(cmd, name)
            made.append((name, "pc%d" % h))
    with open(os.path.join(clips, "clips.txt"), "w") as f:
        f.write("# made by tools/speedtest-report.py make-clips; source: %s\n" % src_name)
        for name, kind in made:
            path = os.path.join(clips, name)
            i = probe(ffprobe, path)
            f.write("name=%s kind=%s codec=%s profile=%s w=%s h=%s fps=%s dur=%s bytes=%d source=%s\n" % (
                name, kind, i.get("codec", "?"), i.get("profile") or "-", i.get("w", "?"), i.get("h", "?"),
                i.get("fps", "?"), i.get("dur", "?"), os.path.getsize(path), src_name))
    shutil.copy(SCRIPT, os.path.join(outdir, "device-speedtest.sh"))
    print("wrote %s (%d clips) and %s" % (clips, len(made), os.path.join(outdir, "device-speedtest.sh")))
    return clips


# ------------------------------------------------------------------ results file


NUM = r"([0-9]+(?:\.[0-9]+)?)"
RX = {
    "frames": re.compile(r"frames " + r"([0-9]+)"),
    "decode": re.compile(r"decode " + NUM + " ms/frame"),
    "convert": re.compile(r"convert " + NUM + r" ms/frame \(([0-9]+) converted\)"),
    "decoded": re.compile(r"decoded ([0-9]+)"),
    "read": re.compile(r"read " + NUM + " ms/frame"),
    "cpu": re.compile(r"cpu " + NUM + " s"),
    "ccpu": re.compile(r"; convert " + NUM + " ms per converted frame"),
}


def kv(s):
    return dict(m.groups() for m in re.finditer(r"([A-Za-z_.]+)=(\S*)", s))


def parse(text):
    R = {"dev": {}, "tests": {}, "order": [], "runs": {}, "skips": {}, "clips": {}, "wifi": {"dl": []},
         "flash": [], "complete": False, "aborted": False, "info": {}}
    for line in text.splitlines():
        line = line.rstrip("\n")
        if line.startswith("dev.") or line.startswith("ktvdec.") or line.startswith("clips.") or \
                line.startswith("started=") or line.startswith("elapsed_s=") or line.startswith("bench.elapsed_s="):
            k, _, v = line.partition("=")
            (R["dev"] if k.startswith("dev.") else R["info"])[k.replace("dev.", "", 1)] = v
        elif line.startswith("clip "):
            c = kv(line[5:])
            if c.get("name"):
                R["clips"][c["name"]] = c
        elif line.startswith("test "):
            head, _, what = line[5:].partition(" | ")
            m = re.match(r"id=(\S+) clip=(\S+) args=(.*)$", head)
            if m:
                R["tests"][m.group(1)] = {"clip": m.group(2), "args": m.group(3), "what": what}
                R["order"].append(m.group(1))
        elif line.startswith("run "):
            head, _, body = line[4:].partition(" | ")
            h = kv(head)
            r = {"rc": int(h.get("rc", "1") or 1)}
            for k, rx in RX.items():
                m = rx.search(body)
                if m:
                    r[k] = float(m.group(1))
                    if k == "convert":
                        r["nc"] = int(m.group(2))
            if r["rc"] == 0 and "frames" in r and "cpu" in r:
                R["runs"].setdefault(h.get("id"), []).append(r)
            else:
                R["runs"].setdefault(h.get("id"), [])
                R["skips"].setdefault(h.get("id"), "failed: " + body[:120])
        elif line.startswith("skip "):
            m = re.match(r"skip id=(\S+) reason=(.*)$", line)
            if m:
                R["skips"][m.group(1)] = m.group(2)
        elif line.startswith("wifi."):
            if line.startswith("wifi.dl "):
                d = kv(line)
                b, cs = int(d.get("bytes") or 0), int(d.get("cs") or 0)
                if b > 0 and cs > 0:
                    R["wifi"]["dl"].append((b, cs / 100.0))
            elif line.startswith("wifi.ping "):
                d = kv(line)
                R["wifi"]["ping_ms"] = int(d.get("cs") or 0) * 10.0 / max(1, int(d.get("ok") or 1))
            else:
                k, _, v = line.partition("=")
                R["wifi"][k[5:]] = v
        elif line.startswith("flash.write "):
            d = kv(line)
            b, cs = int(d.get("bytes") or 0), int(d.get("cs") or 0)
            if b > 0:
                R["flash"].append((b, max(cs, 1) / 100.0))
        elif line == "end":
            R["complete"] = True
        elif line == "aborted":
            R["aborted"] = True
    return R


def med(vals):
    vals = [v for v in vals if v is not None]
    return statistics.median(vals) if vals else None


def clip_dur(R, clip, runs):
    c = R["clips"].get(clip) or {}
    try:
        d = float(c.get("dur"))
        if d > 0:
            return d
    except (TypeError, ValueError):
        pass
    try:
        fps = float(c.get("fps"))
    except (TypeError, ValueError):
        fps = 10.0 if clip.startswith("pc_") else 30.0
    f = med([r.get("frames") for r in runs])
    return f / fps if f and fps else None


def summarize(R):
    """per test: medians. work = time ktvdec spent reading + decoding + converting (s, without start-up),
    rt = clip seconds / work (x real time, flat out), cpu = CPU seconds per clip second x 100 (% of one core)."""
    S = {}
    for tid in R["order"]:
        runs = R["runs"].get(tid) or []
        t = R["tests"][tid]
        if not runs:
            S[tid] = {"skip": R["skips"].get(tid, "no runs"), "what": t["what"]}
            continue
        works = [r["frames"] * (r.get("read", 0) + r.get("decode", 0)) / 1000 + r.get("nc", 0) * r.get("convert", 0) / 1000
                 for r in runs]
        dur = clip_dur(R, t["clip"], runs)
        work = med(works)
        cpu = med([r["cpu"] for r in runs])
        S[tid] = {"what": t["what"], "n": len(runs), "work": work, "cpu_s": cpu, "dur": dur,
                  "rt": dur / work if dur and work else None, "cpu": cpu / dur * 100 if dur and cpu is not None else None,
                  "dec": med([r.get("decode") for r in runs]), "conv": med([r.get("ccpu") for r in runs]),
                  "convw": med([r.get("convert") for r in runs]), "nc": med([r.get("nc") for r in runs]),
                  "frames": med([r.get("frames") for r in runs]),
                  "spread": (max(works) - min(works)) / work if work and len(works) > 1 else 0.0}
    return S


def ok(S, *ids):
    return all(i in S and "skip" not in S[i] for i in ids)


def pct(a, b):
    """how much less a is than b, in % of b"""
    return (1 - a / b) * 100 if b else 0.0


COMFORT = 1.3  # x real time with room left for KOReader's drawing and the e-ink updates


def decide(R, S):
    out = []
    # 1. picture converter
    pairs = [(a, b) for a, b in (("base", "sws"), ("grey", "greysws"), ("half", "halfsws"), ("rot", "rotsws")) if ok(S, a, b)]
    if pairs:
        worse = [(a, b) for a, b in pairs if S[a]["conv"] > S[b]["conv"] * 1.05]
        lab = {"base": "colour 1072x604", "grey": "grey 1072x604", "half": "colour 536x302", "rot": "full screen turned"}
        txt = ", ".join("%s %.1f vs %.1f ms" % (lab[a], S[a]["conv"], S[b]["conv"]) for a, b in pairs)
        if not worse:
            out.append(("converter", "keep ktv_conv (the default): CPU per converted frame, ktv vs sws: %s" % txt))
        elif len(worse) == len(pairs):
            out.append(("converter", "SWITCH the default to --conv sws: swscale is faster on this Kobo in every case (%s); "
                                      "look at ktv_conv's NEON path" % txt))
        else:
            out.append(("converter", "mixed: keep ktv_conv but use --conv sws for %s (%s)" %
                        (", ".join(lab[a] for a, _ in worse), txt)))
    # 2. threads
    tp = [(a, b) for a, b in (("base", "t1"), ("vp9", "vp9t1"), ("pc", "pct1")) if ok(S, a, b)]
    if tp:
        gains = [(a, pct(S[a]["work"], S[b]["work"]), S[a]["cpu"] - S[b]["cpu"]) for a, b in tp]
        txt = ", ".join("%s: 2 threads %.0f%% %s, %+.0f%% CPU" % (a, abs(g), "faster" if g >= 0 else "slower", c)
                        for a, g, c in gains)
        g0 = gains[0][1]  # the player's own case first (H.264 480p), when it ran
        t1 = S.get(tp[0][1], {})
        if g0 >= 15:
            out.append(("threads", "keep 2 decoder threads (%s)" % txt))
        elif (t1.get("rt") or 0) >= COMFORT:
            out.append(("threads", "use 1 thread: 2 threads gain under 15%% and 1 thread keeps up (%.1fx real time); "
                                    "the second core stays free for KOReader (%s)" % (t1["rt"], txt)))
        else:
            out.append(("threads", "keep 2 threads: they gain little (%s) but 1 thread does not keep up comfortably" % txt))
    # 3. fps cap
    if ok(S, "base", "fps10"):
        b, t = S["base"], S["fps10"]
        save = pct(t["cpu"], b["cpu"])
        if b["rt"] < 1.0:
            out.append(("fps cap", "LOWER the cap 15 -> 10: at 15 it can't keep up (%.2fx real time; 10: %.2fx)%s" % (
                b["rt"], t["rt"], "" if t["rt"] >= 1.0 else "; still too slow at 10, see PC transcode / 536x302")))
        elif b["rt"] < COMFORT and save > 3:
            out.append(("fps cap", "lower the cap 15 -> 10: 15 runs at only %.2fx real time; 10 saves %.0f%% CPU (%.2fx); "
                                    "the panel shows ~8 fps anyway" % (b["rt"], save, t["rt"])))
        elif save >= 15:
            out.append(("fps cap", "lower the cap 15 -> 10: saves %.0f%% CPU (the panel shows ~8 fps anyway)" % save))
        else:
            out.append(("fps cap", "keep 15: 10 saves only %.0f%% CPU, and 15 keeps up (%.2fx real time)" % (save, b["rt"])))
    # 4. codec
    if ok(S, "base", "vp9"):
        h, v = S["base"]["cpu"], S["vp9"]["cpu"]
        if v > h * 1.15:
            out.append(("codec", "prefer H.264 (avc1) for Native: VP9 needs %.0f%% more CPU (%.0f vs %.0f%% of a core); "
                                  "today codec=auto tries VP9 first" % ((v / h - 1) * 100, v, h)))
        elif h > v * 1.15:
            out.append(("codec", "prefer VP9 (today's codec=auto order): H.264 needs %.0f%% more CPU (%.0f vs %.0f%%)" % (
                (h / v - 1) * 100, h, v)))
        else:
            out.append(("codec", "either: H.264 and VP9 within 15%% (%.0f vs %.0f%% of a core); keep codec=auto" % (h, v)))
    # 5. --fast 1
    if ok(S, "base", "fast1"):
        save = pct(S["fast1"]["cpu"], S["base"]["cpu"])
        if S["base"]["rt"] < 1.0 and S["fast1"]["rt"] >= 1.0:
            out.append(("--fast", "offer --fast 1 as an option: it makes 480p H.264 keep up (%.2fx -> %.2fx), at the cost of a "
                                   "softer picture" % (S["base"]["rt"], S["fast1"]["rt"])))
        else:
            out.append(("--fast", "keep --fast 0 (default): --fast 1 %s and changes the picture" % (
                "saves %.0f%% CPU" % save if save >= 1 else "saves no CPU here")))
    # 6. PC transcode
    if ok(S, "base", "pc"):
        f = S["base"]["cpu"] / S["pc"]["cpu"] if S["pc"]["cpu"] else 0
        out.append(("PC transcode", "turn on yt_pc_transcode when the PC bridge runs: %.1fx less CPU at 1072x604 (%.0f%% -> %.0f%% "
                                     "of a core, %.1fx real time)" % (f, S["base"]["cpu"], S["pc"]["cpu"], S["pc"]["rt"])))
    if ok(S, "half", "pchalf"):
        out.append(("PC transcode 536x302", "%.1fx less CPU than the direct stream at 536x302 (%.0f%% -> %.0f%%)" % (
            S["half"]["cpu"] / S["pchalf"]["cpu"] if S["pchalf"]["cpu"] else 0, S["half"]["cpu"], S["pchalf"]["cpu"])))
    # 7. size and grey
    if ok(S, "base", "half"):
        out.append(("size", "536x302 needs %.0f%% less CPU than 1072x604 (%.0f vs %.0f%%)%s" % (
            pct(S["half"]["cpu"], S["base"]["cpu"]), S["half"]["cpu"], S["base"]["cpu"],
            "; 1072x604 can't keep up, 536x302 can: use it as the Native default" if S["base"]["rt"] < 1.0 <= S["half"]["rt"] else "")))
    if ok(S, "base", "grey"):
        out.append(("grey", "grey output needs %.0f%% less CPU than colour (convert %.1f vs %.1f ms/frame)" % (
            pct(S["grey"]["cpu"], S["base"]["cpu"]), S["grey"]["conv"], S["base"]["conv"])))
    if ok(S, "rot"):
        out.append(("full screen", "full screen turned 90 degrees (816x1448): %.2fx real time, convert %.1f ms/frame" % (
            S["rot"]["rt"], S["rot"]["conv"])))
    # 8. Wi-Fi and flash
    w = R["wifi"]
    mbps = None
    if w["dl"]:
        mbps = med([b * 8 / s / 1e6 for b, s in w["dl"]])
        need = []
        for name in ("pc_1072x604.mp4", "h264_480p.mp4"):
            c = R["clips"].get(name) or {}
            try:
                need.append((name, int(c["bytes"]) * 8 / float(c["dur"]) / 1e6))
            except (KeyError, ValueError, ZeroDivisionError):
                pass
        txt = "; ".join("%.1fx the bitrate of %s (%.2f Mbit/s)" % (mbps / n, name, n) for name, n in need if n)
        out.append(("Wi-Fi", "%.1f Mbit/s from the PC bridge%s%s" % (mbps, " (ping %.0f ms)" % w["ping_ms"] if w.get("ping_ms") else "",
                                                                     ": " + txt if txt else "")))
    else:
        out.append(("Wi-Fi", "not measured: %s" % w.get("skip", "no download")))
    if R["flash"]:
        fw = med([b / s / 1e6 for b, s in R["flash"]])
        note = ""
        if mbps:
            note = "; %s" % ("not a bottleneck for the download-ahead cache" if fw * 8 >= 2 * mbps else
                             "SLOWER than 2x the Wi-Fi: the cache's writes may hold back downloading")
        out.append(("flash", "writes %.1f MB/s in .kobotools%s" % (fw, note)))
    return out


def fmt(v, f="%.2f"):
    return "-" if v is None else f % v


def report(text, file=sys.stdout):
    R = parse(text)
    S = summarize(R)
    d = R["dev"]
    p = lambda *a: print(*a, file=file)
    p("Kobo speed test %s" % R["info"].get("started", ""))
    p("  device: model %s, firmware %s, kernel %s (%s)" % (d.get("model_id", "?"), d.get("fw", "?"), d.get("kernel", "?"), d.get("arch", "?")))
    p("  CPU: %s %s, %s cores (online %s), part %s, NEON %s" % (
        d.get("hardware", ""), d.get("cpu_model", ""), d.get("cores", "?"), d.get("cpus_online", "?"), d.get("cpu_part", "?"),
        "yes" if "neon" in d.get("cpu_features", "").split() else "no"))
    try:
        fr = "%d MHz (min %d, max %d)" % (int(d["freq_cur_khz"]) // 1000, int(d["freq_min_khz"]) // 1000, int(d["freq_max_khz"]) // 1000)
    except (KeyError, ValueError):
        fr = "?"
    p("  governor %s at %s; RAM %s MB (%s MB free); hwtcon %s; Nickel running %s, KOReader running %s" % (
        d.get("governor", "?"), fr, int(d.get("mem_total_kb") or 0) // 1024, int(d.get("mem_avail_kb") or 0) // 1024,
        d.get("hwtcon", "?"), d.get("nickel_running", "?"), d.get("koreader_running", "?")))
    if R["clips"]:
        c = next(iter(R["clips"].values()))
        p("  clips: %s, %s s each" % (c.get("source", "?"), c.get("dur", "?")))
    p("")
    p("%-8s %-52s %7s %7s %8s %8s %5s" % ("test", "what", "x real", "CPU %", "conv ms", "dec ms", "runs"))
    for tid in R["order"]:
        s = S[tid]
        if "skip" in s:
            p("%-8s %-52s skipped: %s" % (tid, s["what"][:52], s["skip"]))
            continue
        warn = " (spread %.0f%%)" % (s["spread"] * 100) if s["spread"] > 0.25 else ""
        p("%-8s %-52s %7s %7s %8s %8s %5d%s" % (tid, s["what"][:52], fmt(s["rt"]), fmt(s["cpu"], "%.0f"), fmt(s["conv"], "%.1f"),
                                               fmt(s["dec"], "%.2f"), s["n"], warn))
    p("  x real = clip seconds per second of ktvdec work, flat out (>= 1 keeps up; ~%.1f leaves room for drawing)" % COMFORT)
    p("  CPU % = CPU time per clip second (100 = one full core); conv ms = CPU per converted picture; dec ms = per source frame")
    p("")
    p("Decisions:")
    for k, v in decide(R, S):
        p("  - %s: %s" % (k, v))
    if R["aborted"] or not R["complete"]:
        p("  ! the test did not finish (%s): numbers above are partial" % ("stopped" if R["aborted"] else "no end line"))
    if d.get("governor") and d.get("governor") not in ("performance", "interactive", "schedutil", "ondemand"):
        p("  ! CPU governor '%s' may hold the clock down; numbers depend on it" % d.get("governor"))
    if d.get("nickel_running") == "yes":
        p("  ! Nickel was running during the test (normal over SSH); kt_youtube runs without it, so it may be a bit faster there")
    return R, S


# ------------------------------------------------------------------ self-test


class Checks:
    def __init__(self):
        self.n = self.bad = 0

    def __call__(self, cond, what):
        self.n += 1
        if not cond:
            self.bad += 1
            print("FAIL:", what)


def fake_results(base_ms, sws_ms, t1_factor, fps10_save, vp9_factor, wifi=None, aborted=False):
    """made-up results file text: base_ms = decode ms per source frame (2 threads) of the 480p H.264 clip."""
    L = ["kobotools-speedtest 1", "started=2026-12-31 10:00:00", "dev.model_id=390", "dev.governor=interactive",
         "dev.cpu_features=half thumb fastmult vfp edsp neon vfpv3 tls vfpv4 idiva idivt vfpd32 lpae",
         "clip name=h264_480p.mp4 kind=h264 codec=h264 w=854 h=480 fps=30 dur=6.00 bytes=750000 source=x",
         "clip name=vp9_480p.webm kind=vp9 codec=vp9 w=854 h=480 fps=30 dur=6.00 bytes=520000 source=x",
         "clip name=pc_1072x604.mp4 kind=pc604 codec=h264 w=1072 h=604 fps=10 dur=6.00 bytes=600000 source=x"]

    def test(tid, clip, dec, conv, frames=180, nc=90, cpu_extra=1.0):
        L.append("test id=%s clip=%s args=-x | %s" % (tid, clip, tid))
        for rep in (1, 2, 3):
            j = 1 + (rep - 2) * 0.02
            cpu = (frames * dec + nc * conv) / 1000 * cpu_extra * j
            L.append("run id=%s rep=%d rc=0 | frames %d, decode %.2f ms/frame, convert %.2f ms/frame (%d converted), dropped 0, "
                     "wall 9.9 s|decoded %d, left undecoded 0, read 0.10 ms/frame|cpu %.2f s: read+decode 1 ms per source frame, "
                     "1 ms per converted frame; convert %.2f ms per converted frame" % (tid, rep, frames, dec * j, conv * j, nc, frames,
                                                                                       cpu, conv * j))
    test("base", "h264_480p.mp4", base_ms, 6.0, cpu_extra=1.3)
    test("sws", "h264_480p.mp4", base_ms, sws_ms, cpu_extra=1.3)
    test("t1", "h264_480p.mp4", base_ms * t1_factor, 6.0, cpu_extra=1.0)
    test("fps10", "h264_480p.mp4", base_ms * (1 - fps10_save), 6.0, nc=60, cpu_extra=1.3)
    test("vp9", "vp9_480p.webm", base_ms * vp9_factor, 6.0, cpu_extra=1.3)
    test("pc", "pc_1072x604.mp4", base_ms * 2, 0.5, frames=60, nc=60, cpu_extra=1.3)
    L.append("test id=rot clip=h264_480p.mp4 args=-x | rot")
    L.append("skip id=rot reason=time budget (270 s) used")
    if wifi:
        L += ["wifi.ping ok=5 cs=10", "wifi.file_bytes=4000000"] + ["wifi.dl rep=%d bytes=4000000 cs=%d" % (r, wifi) for r in (1, 2, 3)]
    else:
        L.append("wifi.skip=no PC bridge settings (ccremote settings.lua / bridge.txt)")
    L += ["flash.write rep=%d bytes=8388608 cs=150" % r for r in (1, 2, 3)]
    L.append("aborted" if aborted else "end")
    return "\n".join(L) + "\n"


def selftest_rules(check):
    import io
    # a fast Kobo: everything keeps up; ktv converter faster; 2 threads 40% faster; fps10 saves little; VP9 30% dearer
    t = fake_results(base_ms=6.0, sws_ms=30.0, t1_factor=1.7, fps10_save=0.05, vp9_factor=1.3, wifi=320)
    R, S = report(t, io.StringIO())
    D = dict(decide(R, S))
    check(S["base"]["n"] == 3 and abs(S["base"]["dur"] - 6.0) < 1e-9, "medians over 3 runs, clip length from clips.txt")
    check(abs(S["base"]["rt"] - 6.0 / (180 * 6.1 / 1000 + 90 * 6 / 1000)) < 1e-6, "x real time = clip s / work")
    check(D["converter"].startswith("keep ktv_conv"), "converter: ktv kept when faster: " + D["converter"])
    check(D["threads"].startswith("keep 2"), "threads: 2 kept when 40% faster: " + D["threads"])
    check(D["fps cap"].startswith("keep 15"), "fps: keep 15 when 10 saves little: " + D["fps cap"])
    check(D["codec"].startswith("prefer H.264"), "codec: VP9 30% dearer -> H.264: " + D["codec"])
    check("Mbit/s" in D["Wi-Fi"] and "x the bitrate" in D["Wi-Fi"], "Wi-Fi speed and bitrate ratio: " + D["Wi-Fi"])
    check(abs(med([b * 8 / s / 1e6 for b, s in R["wifi"]["dl"]]) - 10.0) < 1e-9, "Wi-Fi 4 MB in 3.2 s = 10 Mbit/s")
    check("not a bottleneck" in D["flash"], "flash 5.6 MB/s vs 10 Mbit/s: not a bottleneck: " + D["flash"])
    check(S["rot"].get("skip", "").startswith("time budget"), "skipped test reported with its reason")
    check("PC transcode" in D and "less CPU" in D["PC transcode"], "PC transcode ratio")
    # a slow Kobo: base can't keep up; sws faster (NEON path broken?); threads gain nothing; fps 10 saves 30%; VP9 cheaper
    t = fake_results(base_ms=40.0, sws_ms=4.0, t1_factor=1.05, fps10_save=0.3, vp9_factor=0.7, aborted=True)
    out = io.StringIO()
    R, S = report(t, out)
    D = dict(decide(R, S))
    check(D["converter"].startswith("SWITCH"), "converter: sws faster everywhere -> switch: " + D["converter"])
    check(D["threads"].startswith("keep 2 threads: they gain little"), "threads: little gain but 1 thread too slow: " + D["threads"])
    check(D["fps cap"].startswith("LOWER"), "fps: can't keep up -> lower to 10: " + D["fps cap"])
    check(D["codec"].startswith("prefer VP9"), "codec: H.264 dearer -> VP9: " + D["codec"])
    check(D["Wi-Fi"].startswith("not measured: no PC bridge"), "Wi-Fi skipped with the reason: " + D["Wi-Fi"])
    check("did not finish" in out.getvalue(), "aborted run flagged as partial")
    # middle: 1 thread enough, 10 saves 20%
    t = fake_results(base_ms=8.0, sws_ms=8.2, t1_factor=1.1, fps10_save=0.2, vp9_factor=1.0)
    R, S = report(t, io.StringIO())
    D = dict(decide(R, S))
    check(D["threads"].startswith("use 1 thread"), "threads: <15% gain and 1 thread comfortable -> 1: " + D["threads"])
    check(D["converter"].startswith("keep ktv_conv"), "converter: within 5% -> keep ktv: " + D["converter"])
    check(D["codec"].startswith("either"), "codec: equal -> either: " + D["codec"])
    check(D["fps cap"].startswith("lower the cap 15 -> 10: saves"), "fps: saves 20% -> lower: " + D["fps cap"])
    # parse robustness: a failed run and garbage lines
    R = parse("test id=base clip=h264_480p.mp4 args=-x | base\nrun id=base rep=1 rc=139 | error: Segmentation fault\nnoise\n")
    S = summarize(R)
    check("skip" in S["base"] and "failed" in S["base"]["skip"], "a crashed run shows as failed")


FAKE_CPUINFO = """processor\t: 0
model name\t: ARMv7 Processor rev 4 (v7l)
BogoMIPS\t: 26.00
Features\t: half thumb fastmult vfp edsp neon vfpv3 tls vfpv4 idiva idivt vfpd32 lpae evtstrm aes pmull sha1 sha2 crc32
CPU implementer\t: 0x41
CPU architecture: 7
CPU variant\t: 0x0
CPU part\t: 0xd03
CPU revision\t: 4

processor\t: 1
model name\t: ARMv7 Processor rev 4 (v7l)
CPU part\t: 0xd03

Hardware\t: MT8113 (fake, for the self-test)
Revision\t: 0000
Serial\t\t: 0000000000000000
"""


def selftest_device(check, quick):
    qemu = shutil.which("qemu-arm-static")
    ktv = os.path.join(REPO, "apps", "kt_video.koplugin", "bin", "ktvdec")
    shells = [s for s in (os.environ.get("KT_ST_SHELL"), shutil.which("busybox"), shutil.which("dash"), "/bin/sh") if s]
    sh = shells[0]
    shcmd = [sh, "sh"] if os.path.basename(sh) == "busybox" else [sh]
    if not qemu or not os.path.isfile(ktv) or not shutil.which("ffmpeg"):
        print("skipped the device run (needs qemu-arm-static, %s and ffmpeg)" % ktv)
        return
    secret, serial = "tok-%s" % os.urandom(6).hex(), "N3670SERIAL42"
    B = load_bridge()
    B.Handler.conf = {"token": secret, "port": 0}
    srv = B.ThreadingHTTPServer(("127.0.0.1", 0), B.Handler)
    srv.verbose = False
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        with tempfile.TemporaryDirectory(prefix="kt-st-root-") as root:
            onb, proc, sysd = (os.path.join(root, x) for x in ("onboard", "proc", "sys"))
            plug = os.path.join(onb, ".adds", "koreader-kobo-v2025.08", "koreader", "plugins", "kt_video.koplugin", "bin")
            for d in (plug, os.path.join(onb, ".kobo"), os.path.join(onb, ".kobotools", "ccremote"), os.path.join(proc, "hwtcon"),
                      os.path.join(sysd, "devices", "system", "cpu", "cpu0", "cpufreq")):
                os.makedirs(d, exist_ok=True)
            shutil.copy(ktv, os.path.join(plug, "ktvdec"))  # (as on the FAT partition: copied, run from /tmp)
            w = lambda p, s: open(p, "w").write(s)
            w(os.path.join(onb, ".kobo", "version"), "%s,4.9.77,4.38.21908,4.9.77,4.9.77,00000000-0000-0000-0000-000000000390\n" % serial)
            w(os.path.join(onb, ".kobotools", "ccremote", "bridge.txt"), "host=127.0.0.1\nport=%d\ntoken=%s\n" % (srv.server_address[1], secret))
            w(os.path.join(proc, "cpuinfo"), FAKE_CPUINFO)
            w(os.path.join(proc, "meminfo"), "MemTotal:         505000 kB\nMemFree:          100000 kB\nMemAvailable:     300000 kB\n")
            w(os.path.join(proc, "loadavg"), "0.42 0.30 0.20 1/90 1234\n")
            cpu = os.path.join(sysd, "devices", "system", "cpu")
            w(os.path.join(cpu, "online"), "0-1\n")
            for k, v in (("scaling_governor", "interactive"), ("scaling_available_governors", "interactive userspace performance"),
                         ("scaling_cur_freq", "1500000"), ("scaling_min_freq", "500000"), ("scaling_max_freq", "1500000"),
                         ("scaling_available_frequencies", "500000 1000000 1500000")):
                w(os.path.join(cpu, "cpu0", "cpufreq", k), v + "\n")
            st = os.path.join(onb, ".kobotools", "speedtest")
            src = "/home/claude/kt-swarm/media/h264_480p.mp4"
            make_clips(st, source=src if os.path.isfile(src) and not os.environ.get("KT_ST_SYNTH") else None, seconds=3 if quick else SECONDS)
            check(os.path.isfile(os.path.join(st, "device-speedtest.sh")), "make-clips copies the script")
            lines = open(os.path.join(st, "clips", "clips.txt")).read().splitlines()[1:]
            check(len(lines) == 4, "4 clips listed")
            info = {kv(l)["name"]: kv(l) for l in lines}
            pc = info.get("pc_1072x604.mp4", {})
            check(pc.get("w") == "1072" and pc.get("h") == "604" and pc.get("fps") == "10.0" and pc.get("profile") == "Constrained_Baseline",
                  "PC clip is 1072x604, 10 fps, Constrained Baseline like /api/yt: %s" % pc)
            check(info.get("vp9_480p.webm", {}).get("codec") == "vp9" and info.get("h264_480p.mp4", {}).get("h") == "480", "480p H.264 + VP9 clips")
            before = set(os.listdir("/tmp"))
            env = dict(os.environ, KT_ST_ONBOARD=onb, KT_ST_PROC=proc, KT_ST_SYS=sysd, KT_ST_RUN=qemu,
                       KT_ST_REPS="2" if quick else "3")
            if quick:
                env["KT_ST_TESTS"] = "base sws t1 fps10 vp9 pc half"
            print("running device-speedtest.sh with %s (qemu: numbers mean nothing for the Kobo)..." % " ".join(shcmd))
            r = subprocess.run(shcmd + [os.path.join(st, "device-speedtest.sh")], env=env, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, timeout=900)
            so = r.stdout.decode("utf-8", "replace")
            last = so.strip().splitlines()[-1] if so.strip() else ""
            check(r.returncode == 0, "script exit 0 (got %d): %s" % (r.returncode, so[-500:]))
            check(last.startswith(st + "/results-") and last.endswith(".txt") and os.path.isfile(last), "last line is the results path: " + last)
            if not os.path.isfile(last):
                return
            text = open(last).read()
            if os.environ.get("KT_ST_SAVE"):  # keep a copy of the results file (for reading it afterwards)
                shutil.copy(last, os.environ["KT_ST_SAVE"])
            check(serial not in text, "no serial number in the results")
            check(secret not in text and "127.0.0.1" not in text, "no token or bridge address in the results")
            check("dev.model_id=00000000-0000-0000-0000-000000000390" in text and "dev.fw=4.38.21908" in text, "model and firmware read")
            check("dev.cores=2" in text and "dev.governor=interactive" in text and "dev.hwtcon=yes" in text, "cores, governor, hwtcon")
            check("dev.cpu_part=0xd03" in text and "neon" in text, "CPU part and NEON")
            check(re.search(r"^wifi\.dl rep=3 bytes=[1-9][0-9]{5,} cs=", text, re.M) is not None, "Wi-Fi download from the bridge, 3 runs")
            check(text.count("flash.write rep=") == 3 and "bytes=8388608" in text, "flash write 3 x 8 MB")
            check(text.rstrip().endswith("end"), "complete results file")
            left = [f for f in os.listdir(st) if f.startswith(".flash")]
            check(not left, "flash test file removed: %s" % left)
            new = [f for f in set(os.listdir("/tmp")) - before if f.startswith("kt-speedtest")]
            check(not new, "temp dir removed: %s" % new)
            print("--- results file: %s (%d lines) ---" % (last, len(text.splitlines())))
            R, S = report(text)
            n_runs = sum(len(v) for v in R["runs"].values())
            check(n_runs == len(R["order"]) * int(env["KT_ST_REPS"]) - sum(1 for t in R["order"] if t in R["skips"]) * int(env["KT_ST_REPS"]),
                  "every test that ran has all its runs (%d)" % n_runs)
            check(all("skip" not in S[t] for t in ("base", "sws", "t1", "fps10", "vp9", "pc")), "main tests ran")
            check(abs(S["base"]["frames"] - float(info["h264_480p.mp4"]["dur"]) * 30) <= 2, "frames = clip length x 30")
            names = [k for k, _ in decide(R, S)]
            for k in ("converter", "threads", "fps cap", "codec", "PC transcode", "Wi-Fi", "flash"):
                check(k in names, "decision '%s' present" % k)
            # a wget without --header (old busybox): the token goes in the query instead
            shim = os.path.join(root, "shim")
            os.makedirs(shim)
            real = shutil.which("wget")
            w(os.path.join(shim, "wget"), "#!/bin/sh\nfor a in \"$@\"; do case \"$a\" in --help) echo 'usage: wget [-q] [-O FILE] [-T SEC] URL' >&2; "
              "exit 1;; --header) echo 'wget: unrecognized option' >&2; exit 1;; esac; done\nexec %s \"$@\"\n" % real)
            os.chmod(os.path.join(shim, "wget"), 0o755)
            env2 = dict(env, KT_ST_TESTS="nonexistent", KT_ST_REPS="1", PATH=shim + os.pathsep + os.environ.get("PATH", ""))
            r = subprocess.run(shcmd + [os.path.join(st, "device-speedtest.sh")], env=env2, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, timeout=120)
            last2 = r.stdout.decode().strip().splitlines()[-1]
            t2 = open(last2).read() if os.path.isfile(last2) else ""
            check(r.returncode == 0 and re.search(r"^wifi\.dl rep=1 bytes=[1-9][0-9]{5,}", t2, re.M), "Wi-Fi with a wget without --header")
            check(secret not in t2, "no token in the results (query form)")
            # bridge off: the Wi-Fi part is skipped cleanly and quickly
            os.remove(os.path.join(onb, ".kobotools", "ccremote", "bridge.txt"))
            w(os.path.join(onb, ".kobotools", "ccremote", "settings.lua"),
              'return {\n    ["bridge"] = {\n        ["host"] = "127.0.0.1",\n        ["port"] = 9,\n        ["token"] = "x",\n    },\n}\n')
            env2 = dict(env, KT_ST_TESTS="nonexistent", KT_ST_REPS="1")
            r = subprocess.run(shcmd + [os.path.join(st, "device-speedtest.sh")], env=env2, stdout=subprocess.PIPE,
                               stderr=subprocess.STDOUT, timeout=120)
            last2 = r.stdout.decode().strip().splitlines()[-1]
            t2 = open(last2).read() if os.path.isfile(last2) else ""
            check(r.returncode == 0 and "wifi.skip=PC bridge not reachable" in t2, "PC off: Wi-Fi skipped cleanly (settings.lua read)")
    finally:
        srv.shutdown()
        srv.server_close()


def selftest(quick):
    check = Checks()
    selftest_rules(check)
    selftest_device(check, quick)
    print("%d checks, %d failed" % (check.n, check.bad))
    return 1 if check.bad else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    m = sub.add_parser("make-clips", help="make the test clips (needs ffmpeg) into OUTDIR/clips + copy the script")
    m.add_argument("outdir")
    m.add_argument("--source", help="a video to cut the clips from (default: ffmpeg's test pattern with grain)")
    m.add_argument("--seconds", type=int, default=SECONDS)
    r = sub.add_parser("report", help="read a results file from the Kobo")
    r.add_argument("results")
    s = sub.add_parser("selftest", help="offline test (fake Kobo, qemu)")
    s.add_argument("--quick", action="store_true")
    a = ap.parse_args()
    if a.cmd == "make-clips":
        make_clips(a.outdir, a.source, max(2, min(a.seconds, 30)))
    elif a.cmd == "report":
        with open(a.results, encoding="utf-8", errors="replace") as f:
            report(f.read())
    else:
        sys.exit(selftest(a.quick))


if __name__ == "__main__":
    main()
