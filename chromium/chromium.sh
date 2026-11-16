#!/bin/sh
# Launcher for the bundled armhf chromium-headless-shell (Kobo).  POSIX sh / busybox-safe.
# Speaks the DevTools protocol over fd 3 (we read) / fd 4 (we write) -- the caller must provide them.
# Usage: chromium.sh [extra chromium args...]
# Env overrides: CHROMIUM_DIR (install dir), CHROMIUM_TMP (scratch, tmpfs), CHROMIUM_MULTI=1 (use real
#   multi-process instead of --single-process), CHROMIUM_DNS=auto|always|never, CHROMIUM_BIN (binary path override), CHROMIUM_RUNNER (command
#   prefix, e.g. "qemu-arm -L /fake/root" for testing), CHROMIUM_JS_HEAP (MB, default 160),
#   CHROMIUM_EXTRA_FLAGS, CHROMIUM_NO_PIPE=1 (omit --remote-debugging-pipe: used by diag.sh for --screenshot runs).
unset LD_LIBRARY_PATH   # the shell's own tools use the system libs; Chromium gets CR_LIBS (below)
D="${CHROMIUM_DIR:-}"
[ -n "$D" ] || D="$(cd "$(dirname "$0")" && pwd)"
T="${CHROMIUM_TMP:-/tmp/kt-chromium}"
# Private scratch dir: never follow a pre-planted symlink, keep it 0700.
[ -L "$T" ] && { echo "chromium.sh: $T is a symlink, refusing" >&2; exit 1; }
umask 077
mkdir -p "$T/home" "$T/tmp" "$T/cache" "$T/fc" 2>/dev/null || { echo "chromium.sh: cannot create $T" >&2; exit 1; }
chmod 700 "$T"

# --- environment -------------------------------------------------------------------------------
export HOME="$T/home" TMPDIR="$T/tmp" XDG_CONFIG_HOME="$T/home/.config" XDG_CACHE_HOME="$T/cache" \
       XDG_RUNTIME_DIR="$T/tmp" LANG=C.UTF-8 LC_ALL=C.UTF-8
unset LD_PRELOAD
# Only Chromium gets the bundle's libs (set on its command line below). Exporting LD_LIBRARY_PATH here
# would make the Kobo's own busybox (dirname, sed, grep, cat...) load the bundle's glibc 2.41 and fail with
# "GLIBC_2.35 not found": fonts.conf came out empty and resolv.conf was rewritten/blanked.
CR_LIBS="$D/lib:$D/lib/pulseaudio"   # only our libs: never mix with KOReader's
export DBUS_SESSION_BUS_ADDRESS="unix:path=$T/tmp/no-dbus"   # avoid slow dbus autolaunch attempts
export FONTCONFIG_FILE="$T/fonts.conf" FONTCONFIG_PATH="$T"
SELF="$(cd "$(dirname "$0")" && pwd)"
FCIN="$D/fonts.conf.in"; [ -f "$FCIN" ] || FCIN="$SELF/fonts.conf.in"
sed -e "s|@BUNDLE@|$D|g" -e "s|@CACHE@|$T/fc|g" "$FCIN" > "$T/fonts.conf"

# --- DNS: Kobo's resolv.conf is sometimes empty/stale; make sure a resolver exists ----------------
DNS_MODE="${CHROMIUM_DNS:-auto}"
RESOLV="${CHROMIUM_RESOLV:-/etc/resolv.conf}"
# The original is kept in a variable (not a file another process could swap) and put back on exit.
RESOLV_BAK=""; RESOLV_ORIG=""
dns_restore() { [ -n "$RESOLV_BAK" ] && { printf '%s' "$RESOLV_ORIG" > "$RESOLV" 2>/dev/null; RESOLV_BAK=""; }; }
if [ "$DNS_MODE" != never ]; then
    if [ "$DNS_MODE" = always ] || ! grep -q '^nameserver' "$RESOLV" 2>/dev/null; then
        RESOLV_BAK=1
        RESOLV_ORIG="$(cat "$RESOLV" 2>/dev/null; echo x)"; RESOLV_ORIG="${RESOLV_ORIG%x}"
        { echo "nameserver 1.1.1.1"; echo "nameserver 8.8.8.8"; printf '%s' "$RESOLV_ORIG"; } > "$RESOLV" 2>/dev/null \
            || { echo "chromium.sh: cannot write $RESOLV (read-only?)" >&2; RESOLV_BAK=""; }
    fi
fi

# --- flags -------------------------------------------------------------------------------------
HEAP="${CHROMIUM_JS_HEAP:-160}"
PROC="--single-process --no-zygote"
[ -n "$CHROMIUM_MULTI" ] && PROC="--renderer-process-limit=1 --no-zygote"
# stdout/stderr -> log (tmpfs); fds 3/4 (DevTools pipe) stay untouched
exec </dev/null >"$T/chromium.log" 2>&1
BIN="${CHROMIUM_BIN:-$D/chromium-headless-shell}"
# Header for the log viewer / crash report in the plugin.
echo "== chromium.sh $(date 2>/dev/null) $(uname -srm 2>/dev/null) multi=${CHROMIUM_MULTI:-0}"
echo "== $(grep -E '^(MemTotal|MemAvailable)' /proc/meminfo 2>/dev/null | tr -s ' \n' ' ')"
[ -x "$BIN" ] || [ -n "$CHROMIUM_RUNNER" ] || echo "!! $BIN is missing or not executable"
if [ -z "$CHROMIUM_RUNNER" ] && [ -e "$D/lib/ld-linux-armhf.so.3" ] && [ ! -e /mnt/onboard/.adds/chromium/lib/ld-linux-armhf.so.3 ]; then
    echo "!! the ELF interpreter is patched to /mnt/onboard/.adds/chromium/lib/ld-linux-armhf.so.3 (bundle must live there)"
fi
# Make Chromium (not KOReader / Nickel) the OOM killer's first victim; inherited by every child.
# CHROMIUM_OOM_ADJ lets an app rank its own helper processes below (killed first) Chromium.
OOM_ADJ="${CHROMIUM_OOM_ADJ:-1000}"
echo "$OOM_ADJ" > /proc/self/oom_score_adj 2>/dev/null || echo 15 > /proc/self/oom_adj 2>/dev/null
PIPE="--remote-debugging-pipe"; [ -n "$CHROMIUM_NO_PIPE" ] && PIPE=""
set -- $PROC \
    --no-sandbox --disable-setuid-sandbox \
    $PIPE \
    --user-data-dir="$T/profile" --disk-cache-dir="$T/cache" --disk-cache-size=33554432 \
    --disable-dev-shm-usage \
    --disable-gpu --disable-gpu-compositing --use-gl=disabled --disable-software-rasterizer \
    --enable-low-end-device-mode --enable-low-res-tiling \
    --hide-scrollbars --disable-smooth-scrolling --disable-lcd-text --font-render-hinting=none --force-color-profile=srgb \
    --disable-breakpad --disable-crash-reporter --no-crash-upload \
    --disable-extensions --disable-sync --disable-default-apps --disable-component-update \
    --disable-background-networking --disable-client-side-phishing-detection --no-first-run \
    --disable-notifications --disable-speech-api --mute-audio --autoplay-policy=document-user-activation-required \
    --disable-features=Translate,MediaRouter,OptimizationHints,InterestFeedContentSuggestions,AudioServiceOutOfProcess,DialMediaRouteProvider,CertificateTransparencyComponentUpdater,BackForwardCache,PrivacySandboxSettings4,Prerender2,SpeculationRules,WebRtcHideLocalIpsWithMdns \
    --js-flags="--max-old-space-size=$HEAP --optimize-for-size" \
    --lang=en-US --window-size=1072,1448 \
    $CHROMIUM_EXTRA_FLAGS "$@"

if [ -n "$RESOLV_BAK" ]; then
    # keep the shell alive so the original resolv.conf can be restored after chromium exits / is killed
    trap 'kill -TERM "$CPID" 2>/dev/null; wait "$CPID" 2>/dev/null; dns_restore; exit 0' TERM INT HUP
    LD_LIBRARY_PATH="$CR_LIBS" $CHROMIUM_RUNNER "$BIN" "$@" &
    CPID=$!
    wait "$CPID"; RC=$?
    echo "== chromium exited: rc=$RC (128+N = killed by signal N; 137 = SIGKILL, usually out of memory)"
    dns_restore
    exit $RC
fi
export LD_LIBRARY_PATH="$CR_LIBS"   # nothing but Chromium runs after this point
exec $CHROMIUM_RUNNER "$BIN" "$@"
