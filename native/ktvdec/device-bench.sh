#!/bin/sh
# Run on the Kobo (KOReader's terminal or SSH) after copying spikes/ytnative/out/ to
# /mnt/onboard/.adds/ytnative/ (ktvdec + the media/ test clips). Writes bench.txt next to itself.
# Single-threaded and two-threaded decode, converting 1 frame in 4 to the panel's format (what the
# player would show at ~8 fps out of 30).
D="$(cd "$(dirname "$0")" && pwd)"
OUT="$D/bench.txt"
{
    echo "== $(date) $(uname -m)"
    cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq /sys/devices/system/cpu/online 2>/dev/null
    for f in "$D"/media/*; do
        for t in 1 2; do
            echo "-- $(basename "$f") threads=$t"
            "$D/ktvdec" --bench -t "$t" --every 4 -f bgrx "$f" 2>&1
        done
        echo "-- $(basename "$f") 2x size (1072-wide panel picture, scaled by swscale)"
        "$D/ktvdec" --bench -t 1 --every 4 -f bgrx -w 1072 -h 604 "$f" 2>&1 | tail -1
    done
} > "$OUT" 2>&1
cat "$OUT"
