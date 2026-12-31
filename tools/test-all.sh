#!/bin/sh
# Run every automated test that works without a Kobo:
#   1. the native launcher's unit tests (needs gcc; build.sh fetches FBInk/stb once)
#   2. apps' own logic tests (apps/*/test.lua, plain LuaJIT)
#   3. apps' scripted UI tests (apps/*/uitest.lua, under ktmock)
#   4. every app opened and tapped at random under ktmock
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FAIL=0
echo "== launcher"
if [ -f "$ROOT/third_party/FBInk/stb/stb_truetype.h" ]; then
    sh "$ROOT/launcher/native/test.sh" 2>&1 | tail -1 | grep -q ' 0 failed' && echo "ok" || { echo "launcher tests FAILED"; FAIL=1; }
else echo "skipped (run launcher/native/build.sh once)"; fi
echo "== app logic tests"
for t in "$ROOT"/apps/*/test.lua; do
    out="$(luajit "$t" 2>&1)" || { echo "FAILED $t"; echo "$out" | tail -5; FAIL=1; continue; }
    echo "ok $(basename "$(dirname "$t")"): $(echo "$out" | tail -1)"
done
for t in "$ROOT"/apps/*/*_test.lua "$ROOT"/apps/*/sctest/*_test.lua; do
    [ -f "$t" ] || continue
    out="$(cd "$ROOT" && timeout 900 luajit "$t" 2>&1)" || { echo "FAILED $t"; echo "$out" | tail -5; FAIL=1; continue; }
    echo "ok $(basename "$t"): $(echo "$out" | tail -1)"
done
echo "== scripted UI tests"
for t in "$ROOT"/apps/*/uitest.lua; do
    app="$(basename "$(dirname "$t")" | sed 's/^kt_//; s/\.koplugin$//')"
    d="$(mktemp -d)"
    out="$(HOME="$d" KT_MOCK_DATA="$d" KT_MOCK_SCRIPT="$t" luajit "$ROOT/tools/ktmock/ktmock.lua" "$app" 2>&1)" || { echo "FAILED $app"; echo "$out" | head -8; FAIL=1; }
    rm -rf "$d"
    echo "$out" | head -1
done
echo "== every app under ktmock"
"$ROOT/tools/ktmock/run-all.sh" | tail -3 || FAIL=1
exit $FAIL
