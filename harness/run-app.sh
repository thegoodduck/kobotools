#!/bin/sh
# Smoke-test a kobotools app in the KOReader desktop emulator, headless.
# Usage: harness/run-app.sh <app> [seconds=8] [out.png]
# Starts KOReader with KT_APP=<app> under Xvfb (1072x1448, like a Clara Colour),
# screenshots after <seconds>, then kills it. Prints Lua errors from the log.
# Exit status is 1 if the log contains a Lua error/traceback.
set -u
APP="$1"; SECS="${2:-8}"; OUT="${3:-/tmp/kt-$APP.png}"
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
KO="$HERE/lib/koreader"
T="$(mktemp -d /tmp/kt-harness.XXXXXX)"
mkdir -p "$T/.config/koreader/plugins" "$T/docs"
for p in "$ROOT"/apps/*.koplugin; do ln -s "$p" "$T/.config/koreader/plugins/"; done
LOG="$T/log.txt"
# Skip first-run notices (colour rendering) so screenshots show only the app.
printf 'return {\n    ["color_rendering"] = true,\n    ["screen_dpi"] = 300,\n}\n' > "$T/.config/koreader/settings.reader.lua"
cat > "$T/inner.sh" <<EOF
cd "$KO"
HOME="$T" XDG_DOCUMENTS_DIR="$T/docs" KO_MULTIUSER=1 KT_APP="$APP" \
  EMULATE_READER_W=1072 EMULATE_READER_H=1448 SDL_AUDIODRIVER=dummy SDL_RENDER_DRIVER=software SDL_VIDEODRIVER=x11 \
  ./reader.lua "$T/docs" > "$LOG" 2>&1 &
PID=\$!
sleep "$SECS"
import -window root "$OUT" 2>/dev/null
kill \$PID 2>/dev/null; sleep 1; kill -9 \$PID 2>/dev/null
EOF
xvfb-run -a -s "-screen 0 1072x1448x24" sh "$T/inner.sh"
echo "screenshot: $OUT"
ERRS="$(grep -nE "Error when loading|unknown app|stack traceback|attempt to|\.lua:[0-9]+:|ERROR|module '.*' not found" "$LOG" | grep -v " WARN .*gestures\| WARN .*hotkeys" | head -30)"
if [ -n "$ERRS" ]; then
    echo "$ERRS"; echo "log: $LOG"; exit 1
fi
echo "no Lua errors (log: $LOG)"
