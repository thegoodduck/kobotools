#!/bin/sh
# Smoke-test every app (or the ones named) under ktmock; prints failures and a summary.
# Usage: tools/ktmock/run-all.sh [app ...]    (KT_JOBS=4 parallel jobs, KT_TAPS=40 taps per app,
#                                              KT_MOCK_SEED=n for another random tap sequence,
#                                              KT_REOPEN=1 to open each app twice on the same data,
#                                              KT_MOCK_CLOCK=secs for a mock clock that moves on per tap)
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUTD="${KT_MOCK_OUT:-/tmp/ktmock-results}"
rm -rf "$OUTD"; mkdir -p "$OUTD/data"
if [ $# -gt 0 ]; then APPS="$*"; else
    APPS="$(grep -v "^#" "$ROOT/apps.txt" | cut -d"|" -f1 | while read -r a; do [ -f "$ROOT/apps/kt_$a.koplugin/main.lua" ] && echo "$a"; done)"
fi
# Apps that draw straight into KOReader's native buffers or C libraries (FFI) can't run on the mock.
NATIVE="youtube fractal"
for n in $NATIVE; do APPS="$(printf '%s\n' $APPS | grep -v -x "$n")"; done
# KT_REOPEN=1: open each app a second time on the same data (another tap sequence), so saved games,
# settings and caches written by the first run are read back.
RUN='mkdir -p "'"$OUTD"'/data/{}"; HOME="'"$OUTD"'/data/{}" KT_MOCK_DATA="'"$OUTD"'/data/{}" timeout 60 luajit "'"$ROOT"'/tools/ktmock/ktmock.lua" {} "" '"${KT_TAPS:-40}"' > "'"$OUTD"'/{}.txt" 2>&1; rc=$?'
if [ -n "$KT_REOPEN" ]; then
    RUN="$RUN"'; if [ $rc = 0 ]; then HOME="'"$OUTD"'/data/{}" KT_MOCK_DATA="'"$OUTD"'/data/{}" KT_MOCK_SEED=$(( ${KT_MOCK_SEED:-12345} + 7 )) timeout 60 luajit "'"$ROOT"'/tools/ktmock/ktmock.lua" {} "" '"${KT_TAPS:-40}"' > "'"$OUTD"'/{}.txt" 2>&1; rc=$?; sed -i "1s/^/reopened: /" "'"$OUTD"'/{}.txt"; fi'
fi
printf '%s\n' $APPS | xargs -P "${KT_JOBS:-4}" -I{} sh -c "$RUN"'; echo $rc > "'"$OUTD"'/{}.rc"'
pass=0; fail=0
for a in $APPS; do
    if [ "$(cat "$OUTD/$a.rc")" = 0 ]; then pass=$((pass + 1)); else fail=$((fail + 1)); head -3 "$OUTD/$a.txt"; fi
done
echo "ktmock: $pass passed, $fail failed, skipped (native): $NATIVE (details in $OUTD)"
[ "$fail" = 0 ]
