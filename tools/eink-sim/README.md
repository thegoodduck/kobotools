# eink-sim — PC simulator for kt_youtube refresh modes

Runs the real `ktyt_eink.lua` engine against a model of the Clara Colour's MTK controller (A2 0.13 s,
DU 0.27 s, GLRC16 0.47 s; an update overlapping one in flight waits for it) and scores each mode by the
average % of 8-px cells showing the wrong value, vs an ideal per-pixel (Modos Caster-style) panel fed
the same 12 fps frames. CPU cost: measured engine time x8 (A53), 35 ms JPEG decode, 4 ms per ioctl.

    luajit tools/eink-sim/compare.lua

Scenes: talk (small moving region), balls (scattered motion), pan (slow camera pan), cut (scene cuts).
It is a model: tune here, confirm on the device (`kt_youtube perf:` log line).
