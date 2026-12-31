#!/bin/sh
# device-speedtest.sh: one speed test of the Native video engine (ktvdec) on the Kobo, one results file.
#
# Runs ON the Kobo (SSH/telnet, or KOReader's Terminal), as the same user kobotools already runs as.
# Needs: kobotools installed (kt_video.koplugin/bin/ktvdec) and the test clips that the PC made with
#   python3 tools/speedtest-report.py make-clips <KOBO>/.kobotools/speedtest
# (that command also copies this script there). Then on the Kobo:
#   sh /mnt/onboard/.kobotools/speedtest/device-speedtest.sh [CLIPDIR]
# and on the PC:
#   python3 tools/speedtest-report.py report <KOBO>/.kobotools/speedtest/results-*.txt
#
# What it does (about 3-5 minutes, it stops starting new tests after KT_ST_BUDGET seconds, 270 by default):
#   - writes down the device facts: model and firmware (from .kobo/version, without the serial number),
#     CPU, cores, RAM, CPU governor and clock, kernel, hwtcon, whether Nickel / KOReader are running
#   - ktvdec --bench on each clip, 3 runs per setting (the report takes the median): converter ktv vs sws,
#     threads 1 vs 2, --fast 0/1, H.264 vs VP9, colour vs grey, 1072x604 vs 536x302 (and full screen turned
#     90 degrees), the player's --fps 15 cap vs 10, and the PC bridge's transcode (/api/yt) format
#   - Wi-Fi download speed from the PC bridge (cc-bridge.py), if bridge.txt / ccremote settings exist and
#     the PC answers; skipped otherwise
#   - flash write speed in .kobotools (3 x 8 MB, deleted again)
# It does not touch Nickel, the screen (framebuffer), or any setting, and removes every temporary file.
# The results file has no serial number, no token, no addresses and no network names.
#
# POSIX sh (busybox ash). Test-only overrides (never needed on a Kobo): KT_ST_ONBOARD (/mnt/onboard),
# KT_ST_PROC (/proc), KT_ST_SYS (/sys), KT_ST_KTVDEC (ktvdec path), KT_ST_RUN (a prefix, e.g. qemu-arm-static),
# KT_ST_BUDGET (seconds of benchmarks), KT_ST_REPS (runs per setting, 3), KT_ST_TESTS (only these test ids).

VERSION=1
ONBOARD=${KT_ST_ONBOARD:-/mnt/onboard}
PROC=${KT_ST_PROC:-/proc}
SYS=${KT_ST_SYS:-/sys}
RUN=${KT_ST_RUN:-}
BUDGET=${KT_ST_BUDGET:-270}
REPS=${KT_ST_REPS:-3}
ONLY=${KT_ST_TESTS:-}
RUN_TIMEOUT=90

say() { echo "speedtest: $*"; }
die() { echo "speedtest: $*" >&2; exit 1; }

# hundredths of a second since boot (busybox date has no sub-second format everywhere; /proc/uptime does)
now_cs() { awk '{ printf "%d\n", $1 * 100 }' /proc/uptime; }

[ -d "$ONBOARD" ] || die "$ONBOARD not found: run this on the Kobo"
KT="$ONBOARD/.kobotools"
[ -d "$KT" ] || die "$KT not found: is kobotools installed?"
OUTDIR="$KT/speedtest"
mkdir -p "$OUTDIR" || die "can't create $OUTDIR"

HERE=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
CLIPS=${1:-}
if [ -z "$CLIPS" ]; then
    if [ -n "$HERE" ] && [ -d "$HERE/clips" ]; then CLIPS="$HERE/clips"; else CLIPS="$OUTDIR/clips"; fi
fi
[ -d "$CLIPS" ] || die "no clips in $CLIPS: on the PC run: python3 tools/speedtest-report.py make-clips <KOBO>/.kobotools/speedtest"

# ---------------------------------------------------------------- temp files (all removed at the end)
TMP="/tmp/kt-speedtest.$$"
FLASH="$OUTDIR/.flash-test.$$"
WD=""
RES=""
cleanup() {
    [ -n "$WD" ] && kill "$WD" 2>/dev/null
    [ -n "$bp" ] && kill "$bp" 2>/dev/null
    rm -rf "$TMP"
    rm -f "$FLASH"
}
aborted() {
    cleanup
    if [ -n "$RES" ] && [ -f "$RES" ]; then echo "aborted" >> "$RES"; echo "speedtest: stopped; partial results:"; echo "$RES"; fi
    exit 130
}
bp=""
trap cleanup EXIT
trap aborted INT TERM HUP
rm -rf "$TMP"
mkdir -p "$TMP" || die "can't create $TMP"

# ---------------------------------------------------------------- find ktvdec
KTVSRC=${KT_ST_KTVDEC:-}
if [ -z "$KTVSRC" ]; then
    for d in "$ONBOARD/.adds/koreader" "$ONBOARD"/.adds/koreader*/koreader "$ONBOARD"/.adds/koreader*; do
        if [ -f "$d/plugins/kt_video.koplugin/bin/ktvdec" ]; then KTVSRC="$d/plugins/kt_video.koplugin/bin/ktvdec"; break; fi
    done
fi
[ -z "$KTVSRC" ] && [ -f /tmp/kt-ktvdec ] && KTVSRC=/tmp/kt-ktvdec
[ -n "$KTVSRC" ] && [ -f "$KTVSRC" ] || die "ktvdec not found (kt_video.koplugin/bin/ktvdec under $ONBOARD/.adds/koreader*): install kobotools first"
# the plugin folder is on the FAT partition (no exec bit): run a copy from /tmp, as ktvideo.lua does
KTV="$TMP/ktvdec"
cp "$KTVSRC" "$KTV" && chmod 755 "$KTV" || die "can't copy ktvdec to $TMP"

STAMP=$(date +%Y%m%d-%H%M%S)
RES="$OUTDIR/results-$STAMP.txt"
: > "$RES" || die "can't write $RES"
out() { echo "$*" >> "$RES"; }
T0=$(now_cs)

# ---------------------------------------------------------------- device facts
first() { [ -r "$1" ] && head -n 1 "$1" 2>/dev/null | tr -d '\r'; }
cpuinfo() { grep -i "^$1[[:space:]]*:" "$PROC/cpuinfo" 2>/dev/null | head -n 1 | sed 's/^[^:]*:[[:space:]]*//'; }
running() { if pidof "$1" >/dev/null 2>&1; then echo yes; elif ps 2>/dev/null | grep -v grep | grep -q "$1"; then echo yes; else echo no; fi; }

out "kobotools-speedtest $VERSION"
out "started=$(date '+%Y-%m-%d %H:%M:%S')"
VER=$(first "$ONBOARD/.kobo/version")
# .kobo/version: serial,kernel,firmware,...,model id -- the serial (field 1) is left out on purpose
if [ -n "$VER" ]; then
    out "dev.fw=$(echo "$VER" | awk -F, '{ print $3 }')"
    out "dev.model_id=$(echo "$VER" | awk -F, '{ print $NF }')"
    out "dev.version_fields=$(echo "$VER" | awk -F, '{ s = ""; for (i = 2; i <= NF; i++) s = s (i > 2 ? "," : "") $i; print s }')"
else
    out "dev.fw=unknown"
fi
out "dev.kernel=$(uname -r 2>/dev/null)"
out "dev.arch=$(uname -m 2>/dev/null)"
out "dev.hardware=$(cpuinfo Hardware)"
M=$(cpuinfo 'model name')
[ -n "$M" ] || M=$(cpuinfo Processor)
out "dev.cpu_model=$M"
out "dev.cpu_part=$(cpuinfo 'CPU part')"
out "dev.cpu_features=$(cpuinfo Features)"
out "dev.cores=$(grep -c '^processor' "$PROC/cpuinfo" 2>/dev/null)"
CPU0="$SYS/devices/system/cpu/cpu0/cpufreq"
out "dev.cpus_online=$(first "$SYS/devices/system/cpu/online")"
out "dev.governor=$(first "$CPU0/scaling_governor")"
out "dev.governors=$(first "$CPU0/scaling_available_governors")"
out "dev.freq_cur_khz=$(first "$CPU0/scaling_cur_freq")"
out "dev.freq_min_khz=$(first "$CPU0/scaling_min_freq")"
out "dev.freq_max_khz=$(first "$CPU0/scaling_max_freq")"
out "dev.freqs_khz=$(first "$CPU0/scaling_available_frequencies")"
out "dev.mem_total_kb=$(awk '/^MemTotal:/ { print $2 }' "$PROC/meminfo" 2>/dev/null)"
out "dev.mem_avail_kb=$(awk '/^MemAvailable:/ { print $2 }' "$PROC/meminfo" 2>/dev/null)"
out "dev.load=$(first "$PROC/loadavg")"
if [ -e "$PROC/hwtcon" ]; then out "dev.hwtcon=yes"; else out "dev.hwtcon=no"; fi
out "dev.nickel_running=$(running nickel)"
out "dev.koreader_running=$(running luajit)"
out "dev.tmp_free_kb=$(df -k /tmp 2>/dev/null | awk 'NR == 2 { print $4 }')"
out "ktvdec.path=$KTVSRC"
out "ktvdec.bytes=$(wc -c < "$KTV" | tr -d ' ')"
out "ktvdec.md5=$(md5sum "$KTV" 2>/dev/null | awk '{ print $1 }')"
out "clips.dir=$CLIPS"
if [ -f "$CLIPS/clips.txt" ]; then
    grep -v '^#' "$CLIPS/clips.txt" | while IFS= read -r l; do [ -n "$l" ] && out "clip $l"; done
fi
say "device facts written; ktvdec $(wc -c < "$KTV" | tr -d ' ') bytes; clips in $CLIPS"

# ---------------------------------------------------------------- ktvdec benchmarks
# One run with a watchdog: a ktvdec that hangs is stopped after RUN_TIMEOUT seconds.
bench_once() { # $1 id, $2 rep, $3 clip path, $4 args
    # shellcheck disable=SC2086 # $4 holds several options on purpose
    $RUN "$KTV" --bench $4 "$3" > "$TMP/run.txt" 2>&1 &
    bp=$!
    ( n=0; while [ "$n" -lt "$RUN_TIMEOUT" ]; do sleep 1; kill -0 "$bp" 2>/dev/null || exit 0; n=$((n + 1)); done
      kill "$bp" 2>/dev/null ) &
    WD=$!
    wait "$bp"
    rc=$?
    kill "$WD" 2>/dev/null
    wait "$WD" 2>/dev/null
    WD="" bp=""
    # bench prints 3 result lines (frames / decoded / cpu); keep them on one line, skip FFmpeg's chatter
    res=$(grep -E '^(frames|decoded|cpu) ' "$TMP/run.txt" | tr '\n' '|' | sed 's/|$//')
    [ -z "$res" ] && res="error: $(grep -v swscaler "$TMP/run.txt" | tail -n 2 | tr '\n' ' ' | cut -c 1-200)"
    out "run id=$1 rep=$2 rc=$rc | $res"
    rm -f "$TMP/run.txt"
}

# id | clip file | ktvdec options | what it answers. Ordered by importance: when the time budget runs out,
# the last ones are skipped (and the report says so).
P="-w 1072 -h 604 -f bgrx -t 2 --fps 15 --conv ktv" # 1072x604 colour with the own converter (ktvdec's default is swscale since Dec 31; the sws rows compare)
TESTS="base|h264_480p.mp4|$P|player today: H.264 480p -> 1072x604 colour, 2 threads, --fps 15
sws|h264_480p.mp4|$P --conv sws|converter: FFmpeg swscale instead of ktv_conv
t1|h264_480p.mp4|-w 1072 -h 604 -f bgrx -t 1 --fps 15 --conv ktv|threads: 1 instead of 2
fps10|h264_480p.mp4|-w 1072 -h 604 -f bgrx -t 2 --fps 10 --conv ktv|fps cap 10 instead of 15
vp9|vp9_480p.webm|$P|codec: VP9 480p instead of H.264
grey|h264_480p.mp4|-w 1072 -h 604 -f y8 -t 2 --fps 15 --conv ktv|grey output (y8) instead of colour
pc|pc_1072x604.mp4|$P|PC bridge transcode (exact size, Baseline, 10 fps)
half|h264_480p.mp4|-w 536 -h 302 -f bgrx -t 2 --fps 15 --conv ktv|half size 536x302
fast1|h264_480p.mp4|$P --fast 1|--fast 1 (less deblocking, changes the picture)
vp9t1|vp9_480p.webm|-w 1072 -h 604 -f bgrx -t 1 --fps 15 --conv ktv|VP9 with 1 thread
greysws|h264_480p.mp4|-w 1072 -h 604 -f y8 -t 2 --fps 15 --conv sws|grey with swscale
pchalf|pc_536x302.mp4|-w 536 -h 302 -f bgrx -t 2 --fps 15 --conv ktv|PC bridge transcode at 536x302
pcgrey|pc_1072x604.mp4|-w 1072 -h 604 -f y8 -t 2 --fps 15 --conv ktv|PC bridge transcode, grey output
pct1|pc_1072x604.mp4|-w 1072 -h 604 -f bgrx -t 1 --fps 15 --conv ktv|PC bridge transcode, 1 thread
halfsws|h264_480p.mp4|-w 536 -h 302 -f bgrx -t 2 --fps 15 --conv sws|half size with swscale
rot|h264_480p.mp4|-w 816 -h 1448 --rot 90 -f bgrx -t 2 --fps 15 --conv ktv|full screen turned 90 degrees
rotsws|h264_480p.mp4|-w 816 -h 1448 --rot 90 -f bgrx -t 2 --fps 15 --conv sws|full screen turned, swscale"

echo "$TESTS" > "$TMP/tests.txt"
NT=$(wc -l < "$TMP/tests.txt" | tr -d ' ')
i=0
while IFS='|' read -r id clip args what; do
    i=$((i + 1))
    [ -n "$id" ] || continue
    if [ -n "$ONLY" ]; then
        case " $ONLY " in *" $id "*) ;; *) continue ;; esac
    fi
    out "test id=$id clip=$clip args=$args | $what"
    if [ ! -f "$CLIPS/$clip" ]; then
        out "skip id=$id reason=no clip $clip"
        say "[$i/$NT] $id: skipped (no $clip)"
        continue
    fi
    el=$(( ($(now_cs) - T0) / 100 ))
    if [ "$el" -ge "$BUDGET" ]; then
        out "skip id=$id reason=time budget (${BUDGET} s) used"
        say "[$i/$NT] $id: skipped (time budget used)"
        continue
    fi
    say "[$i/$NT] $id: $what"
    r=1
    while [ "$r" -le "$REPS" ]; do
        bench_once "$id" "$r" "$CLIPS/$clip" "$args" < /dev/null
        r=$((r + 1))
    done
done < "$TMP/tests.txt"
out "bench.elapsed_s=$(( ($(now_cs) - T0) / 100 ))"

# ---------------------------------------------------------------- Wi-Fi: download from the PC bridge
# The bridge's address and token: ccremote's settings.lua, else bridge.txt (as ktyt_cache.lua reads them).
# Nothing of it is written to the results file.
wifi_test() {
    CC="$KT/ccremote"
    host="" port="" tok=""
    if [ -f "$CC/settings.lua" ]; then
        host=$(sed -n 's/.*\["host"\][[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$CC/settings.lua" | head -n 1)
        port=$(sed -n 's/.*\["port"\][[:space:]]*=[[:space:]]*\([0-9]*\).*/\1/p' "$CC/settings.lua" | head -n 1)
        tok=$(sed -n 's/.*\["token"\][[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$CC/settings.lua" | head -n 1)
    fi
    if { [ -z "$host" ] || [ -z "$tok" ]; } && [ -f "$CC/bridge.txt" ]; then
        host=$(sed -n 's/^[[:space:]]*host[[:space:]]*[=:][[:space:]]*\([^[:space:]]*\).*/\1/p' "$CC/bridge.txt" | head -n 1)
        port=$(sed -n 's/^[[:space:]]*port[[:space:]]*[=:][[:space:]]*\([0-9]*\).*/\1/p' "$CC/bridge.txt" | head -n 1)
        tok=$(sed -n 's/^[[:space:]]*token[[:space:]]*[=:][[:space:]]*\([^[:space:]]*\).*/\1/p' "$CC/bridge.txt" | head -n 1)
    fi
    [ -n "$port" ] || port=8765
    if [ -z "$host" ] || [ -z "$tok" ]; then out "wifi.skip=no PC bridge settings (ccremote settings.lua / bridge.txt)"; return; fi
    command -v wget >/dev/null 2>&1 || { out "wifi.skip=no wget"; return; }
    [ -r /proc/net/wireless ] && out "wifi.link=$(awk 'NR > 2 { print $1, "quality", $3, "level", $4; exit }' /proc/net/wireless | tr -d '.')"
    base="http://$host:$port"
    # latency: 5 small requests (no token needed for /api/ping)
    a=$(now_cs)
    n=0 ok=0
    while [ "$n" -lt 5 ]; do
        if wget -q -T 3 -O - "$base/api/ping" 2>/dev/null | grep -q '"ok"'; then ok=$((ok + 1)); fi
        n=$((n + 1))
        [ "$ok" -eq 0 ] && break # the PC doesn't answer: don't wait 5 times
    done
    b=$(now_cs)
    if [ "$ok" -eq 0 ]; then out "wifi.skip=PC bridge not reachable"; return; fi
    out "wifi.ping ok=$ok cs=$((b - a))"
    # bulk: the largest file the bridge's update manifest lists (usually kt_video's ktvdec, ~4 MB)
    if wget --help 2>&1 | grep -q -- '--header'; then auth="hdr"; else auth="query"; fi
    if [ "$auth" = hdr ]; then
        wget -q -T 5 --header "Authorization: Bearer $tok" -O "$TMP/manifest.json" "$base/api/ota/manifest" 2>/dev/null
    else
        wget -q -T 5 -O "$TMP/manifest.json" "$base/api/ota/manifest?t=$tok" 2>/dev/null
    fi
    # {"version": "..", "files": {"plugins/kt_x.koplugin/a.lua": {"sha1": "..", "size": 123}, ...}}: split at
    # commas, then a path line is followed by its size line (paths with "+" are left out: "+" means space in a query)
    best=$(tr ',' '\n' < "$TMP/manifest.json" 2>/dev/null | awk '
             /"(plugins|kobotools)\/[^"]*": *\{/ { if (match($0, /"(plugins|kobotools)\/[^"]*"/)) p = substr($0, RSTART + 1, RLENGTH - 2) }
             /"size": *[0-9]+/ { if (match($0, /[0-9]+/)) { s = substr($0, RSTART, RLENGTH) + 0; if (p != "" && index(p, "+") == 0 && s > bs) { bs = s; bp = p } } }
             END { if (bp != "") print bs, bp }')
    rm -f "$TMP/manifest.json"
    if [ -z "$best" ]; then out "wifi.skip=bridge answered ping but not the update manifest (token?)"; return; fi
    path=${best#* }
    out "wifi.file_bytes=${best%% *}"
    r=1
    while [ "$r" -le 3 ]; do
        a=$(now_cs)
        if [ "$auth" = hdr ]; then
            got=$(wget -q -T 10 --header "Authorization: Bearer $tok" -O - "$base/api/ota/file?path=$path" 2>/dev/null | wc -c | tr -d ' ')
        else
            got=$(wget -q -T 10 -O - "$base/api/ota/file?path=$path&t=$tok" 2>/dev/null | wc -c | tr -d ' ')
        fi
        b=$(now_cs)
        out "wifi.dl rep=$r bytes=$got cs=$((b - a))"
        r=$((r + 1))
    done
}
say "Wi-Fi download from the PC bridge (skipped if it isn't set up or the PC is off)"
wifi_test

# ---------------------------------------------------------------- flash write speed (same partition as the cache)
say "flash write speed (3 x 8 MB in $OUTDIR, deleted again)"
r=1
while [ "$r" -le 3 ]; do
    sync
    a=$(now_cs)
    dd if=/dev/zero of="$FLASH" bs=1048576 count=8 2>/dev/null && sync
    b=$(now_cs)
    got=$(wc -c < "$FLASH" 2>/dev/null | tr -d ' ')
    rm -f "$FLASH"
    sync
    out "flash.write rep=$r bytes=${got:-0} cs=$((b - a))"
    r=$((r + 1))
done

out "dev.freq_end_khz=$(first "$CPU0/scaling_cur_freq")"
out "elapsed_s=$(( ($(now_cs) - T0) / 100 ))"
out "end"
say "done in $(( ($(now_cs) - T0) / 100 )) s. Copy this file to the PC (or send it):"
echo "$RES"
