#!/bin/sh
# Picture conversion speed on the Kobo: ktvdec's own converter (ktv_conv.c) against the old swscale
# path (--conv sws), at the sizes kt_youtube asks for. Run on the Kobo (KOReader's terminal or SSH) from
# a folder holding ktvdec and media/ (test clips, e.g. 854x480 H.264 / VP9). Writes conv-bench.txt.
# Each line is ktvdec --bench output: "convert N ms/frame" is the number to compare (3 runs each).
D="$(cd "$(dirname "$0")" && pwd)"
OUT="$D/conv-bench.txt"
{
    echo "== $(date) $(uname -m)"
    cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null
    for f in "$D"/media/*; do
        # normal (1072x608 box), full screen (816x1448 box turned 90), grey and colour
        for g in "-w 1072 -h 608 -f bgrx" "-w 1072 -h 608 -f y8" "-w 816 -h 1448 --rot 90 -f bgrx" "-w 816 -h 1448 --rot 90 -f y8"; do
            for c in sws ktv; do
                for i in 1 2 3; do
                    echo "-- $(basename "$f") $g --conv $c: $("$D/ktvdec" --bench -t 2 --every 4 --conv $c $g "$f" 2>/dev/null | tail -1)"
                done
            done
        done
    done
} > "$OUT" 2>&1
cat "$OUT"
