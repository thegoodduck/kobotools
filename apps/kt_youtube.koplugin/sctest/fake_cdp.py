#!/usr/bin/env python3
"""Fake Chromium 150 for kt_youtube's screencast pipeline (no Chromium needed).

Speaks the same DevTools protocol transport as `chromium.sh --remote-debugging-pipe`: NUL-terminated
JSON messages, the client writes to our fd 3 and reads our fd 4. It answers just enough of the protocol
for ktyt_player.lua (getTargets, attachToTarget, Runtime.evaluate of kt.status(), everything else {}),
and emulates Page.startScreencast the way Chromium 150's page_handler.cc does it:

  * the page produces a new picture every 1/FPS s (the <video>'s frame rate);
  * a picture is captured only while fewer than MAX_IN_FLIGHT (3, hard-coded in 150) frames are
    un-acked, otherwise it is skipped (counted as "skipped");
  * a captured picture is JPEG-encoded at the requested quality (really, with Pillow, from frames that
    ffmpeg extracted from a test clip) and sent after an extra ENC_MS (+-ENC_SD, and now and then a
    spike of SPIKE_X times) that stands in for the Kobo's slower capture + encode + transfer;
  * Page.screencastFrameAck frees one slot. As in Chromium, a frame's sessionId is the number of the
    screencast (it goes up at every startScreencast, which also resets the in-flight count), not of
    the frame, and an ack carrying an older screencast's number is ignored.

Environment: FAKE_CDP_FRAMES (dir of PNGs, required), FAKE_CDP_LOG (JSON stats written at exit),
FAKE_CDP_FPS (30), FAKE_CDP_ENC_MS (90), FAKE_CDP_ENC_SD (10), FAKE_CDP_SPIKE (0.05 = 5% of frames),
FAKE_CDP_SPIKE_X (1.8), FAKE_CDP_SEED (1).
"""
import base64
import io
import json
import os
import random
import sys
import threading
import time

from PIL import Image

RD, WR = 3, 4
MAX_IN_FLIGHT = 3

env = os.environ
FPS = float(env.get("FAKE_CDP_FPS", "30"))
ENC_MS = float(env.get("FAKE_CDP_ENC_MS", "90"))
ENC_SD = float(env.get("FAKE_CDP_ENC_SD", "10"))
SPIKE = float(env.get("FAKE_CDP_SPIKE", "0.05"))
SPIKE_X = float(env.get("FAKE_CDP_SPIKE_X", "1.8"))
rng = random.Random(int(env.get("FAKE_CDP_SEED", "1")))

fdir = env["FAKE_CDP_FRAMES"]
pics = [Image.open(os.path.join(fdir, n)).convert("RGB") for n in sorted(os.listdir(fdir)) if n.endswith(".png")]
if not pics:
    sys.exit("fake_cdp: no PNG frames in " + fdir)

lock = threading.Lock()
wlock = threading.Lock()
st = {
    "casting": False, "quality": 70, "in_flight": 0, "sid": 0, "frame_no": 0, "stale_acks": 0, "session": "S1",
    "acks": [], "sent": [], "skipped": 0, "max_in_flight": 0, "starts": 0,
    "if_time": [0.0] * (MAX_IN_FLIGHT + 1), "if_since": time.time(), "bad_acks": 0, "enc_ms": [],
}


def set_in_flight(n):
    now = time.time()
    st["if_time"][st["in_flight"]] += now - st["if_since"]
    st["if_since"] = now
    st["in_flight"] = n
    st["max_in_flight"] = max(st["max_in_flight"], n)


def send(obj):
    data = json.dumps(obj, separators=(",", ":")).encode() + b"\0"
    with wlock:
        view = memoryview(data)
        while view:
            n = os.write(WR, view)
            view = view[n:]


def encode_and_send(pic, sid, t_cap, quality):
    t0 = time.time()
    buf = io.BytesIO()
    pic.save(buf, "JPEG", quality=quality)
    b64 = base64.b64encode(buf.getvalue()).decode()
    extra = max(5.0, rng.gauss(ENC_MS, ENC_SD))
    if rng.random() < SPIKE:
        extra *= SPIKE_X
    left = t0 + extra / 1000 - time.time()
    if left > 0:
        time.sleep(left)
    with lock:
        if not st["casting"]:
            return
        if sid != st["sid"]:
            return  # encoded for an earlier screencast
        st["sent"].append({"t": time.time(), "cap": t_cap, "sid": sid, "bytes": len(b64)})
        st["enc_ms"].append((time.time() - t0) * 1000)
    send({"method": "Page.screencastFrame", "sessionId": st["session"],
          "params": {"data": b64, "sessionId": sid,
                     "metadata": {"timestamp": t_cap, "offsetTop": 0, "pageScaleFactor": 1,
                                  "deviceWidth": pic.width, "deviceHeight": pic.height,
                                  "scrollOffsetX": 0, "scrollOffsetY": 0}}})


def compositor():
    """The page: a new video picture every 1/FPS s; capture it if a slot is free."""
    i = 0
    nxt = time.time()
    while True:
        nxt += 1 / FPS
        d = nxt - time.time()
        if d > 0:
            time.sleep(d)
        i += 1
        with lock:
            if not st["casting"]:
                continue
            if st["in_flight"] >= MAX_IN_FLIGHT:
                st["skipped"] += 1
                continue
            set_in_flight(st["in_flight"] + 1)
            st["frame_no"] += 1
            sid, q = st["sid"], st["quality"]
        threading.Thread(target=encode_and_send, args=(pics[i % len(pics)], sid, time.time(), q), daemon=True).start()


def reply(msg, result):
    out = {"id": msg["id"], "result": result}
    if "sessionId" in msg:
        out["sessionId"] = msg["sessionId"]
    send(out)


def handle(msg):
    m, p = msg.get("method", ""), msg.get("params") or {}
    if m == "Target.getTargets":
        return reply(msg, {"targetInfos": [{"type": "page", "targetId": "T1", "url": "about:blank"}]})
    if m == "Target.attachToTarget":
        return reply(msg, {"sessionId": st["session"]})
    if m == "Runtime.evaluate":
        if "kt.status()" in p.get("expression", ""):
            return reply(msg, {"result": {"type": "string", "value": json.dumps({"api": 1, "s": 1, "t": 1, "d": 600, "id": "fake"})}})
        return reply(msg, {"result": {"type": "undefined"}})
    if m == "Page.startScreencast":
        with lock:
            st["casting"], st["quality"] = True, int(p.get("quality", 80))
            st["starts"] += 1
            st["sid"] += 1
            set_in_flight(0)
        return reply(msg, {})
    if m == "Page.stopScreencast":
        with lock:
            st["casting"] = False
        return reply(msg, {})
    if m == "Page.screencastFrameAck":
        with lock:
            st["acks"].append({"t": time.time(), "sid": p.get("sessionId")})
            if p.get("sessionId") != st["sid"]:
                st["stale_acks"] += 1
            elif st["in_flight"] > 0:
                set_in_flight(st["in_flight"] - 1)
            else:
                st["bad_acks"] += 1
        return reply(msg, {})
    return reply(msg, {})


def write_log():
    path = env.get("FAKE_CDP_LOG")
    if not path:
        return
    with lock:
        set_in_flight(st["in_flight"])
        out = {k: st[k] for k in ("acks", "sent", "skipped", "max_in_flight", "starts", "if_time", "bad_acks", "enc_ms", "stale_acks")}
    with open(path, "w") as f:
        json.dump(out, f)


def main():
    threading.Thread(target=compositor, daemon=True).start()
    buf = b""
    while True:
        try:
            chunk = os.read(RD, 1 << 16)
        except OSError:
            break
        if not chunk:
            break
        buf += chunk
        while b"\0" in buf:
            raw, buf = buf.split(b"\0", 1)
            try:
                handle(json.loads(raw))
            except (ValueError, KeyError, OSError):
                pass
    write_log()


if __name__ == "__main__":
    try:
        main()
    finally:
        write_log()
