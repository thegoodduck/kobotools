#!/bin/sh
# Build and run the launcher's unit tests (AddressSanitizer + UBSan) and render preview PNGs.
# Fonts: NotoSans from KOReader on the PC, or set KT_FONTS to a folder with NotoSans-Regular/Bold.ttf.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
FB="$ROOT/third_party/FBInk"
FONTS="${KT_FONTS:-/usr/share/fonts/truetype/noto}"
[ -f "$FB/stb/stb_truetype.h" ] || { echo "run build.sh first (fetches FBInk + stb)"; exit 2; }
mkdir -p "$HERE/out"
gcc -O1 -g -Wall -Wextra -Wno-unused-parameter -Wno-format-truncation -Wno-restrict -fsanitize=address,undefined -fno-omit-frame-pointer \
    -I"$FB/stb" "$HERE/ui.c" "$HERE/test.c" -lm -o "$HERE/out/kt-home-test"
"$HERE/out/kt-home-test" "$ROOT/apps.txt" "$FONTS/NotoSans-Regular.ttf" "$FONTS/NotoSans-Bold.ttf"
