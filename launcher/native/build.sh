#!/bin/sh
# Build the native Claude Apps launcher.
#   out/kt-home       ARM binary for the Kobo (FBInk + evdev), static FBInk, needs only libc/libm
#   out/kt-home-host  PC test driver: renders PNGs and replays taps (see host.c)
# Without the Kobo toolchain, Ubuntu/Debian's armhf cross compiler works with a static link:
#   CROSS_TC=arm-linux-gnueabihf KT_LDFLAGS=-static launcher/native/build.sh
# FBInk is fetched at a pinned commit into third_party/ and compiled directly (no FBInk Makefile).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
FB="$ROOT/third_party/FBInk"
FB_REV=886f25f
TC="${CROSS_TC:-$HOME/x-tools/arm-kobo-linux-gnueabihf/bin/arm-kobo-linux-gnueabihf}"
OUT="$HERE/out"
mkdir -p "$OUT/obj"

if [ ! -f "$FB/fbink.c" ]; then
    git clone -q --recurse-submodules https://github.com/NiLuJe/FBInk.git "$FB"
    git -C "$FB" checkout -q "$FB_REV"
    git -C "$FB" submodule -q update --init
fi

FBFLAGS="-O2 -std=gnu11 -D_GNU_SOURCE -DFBINK_FOR_KOBO -DFBINK_MINIMAL -DFBINK_WITH_DRAW -DFBINK_WITH_IMAGE -I$FB/i2c-tools/include"
if [ ! -f "$OUT/obj/libfbink.a" ]; then
    for s in fbink.c cutef8/utf8.c cutef8/dfa.c i2c-tools/lib/smbus.c qimagescale/qimagescale.c; do
        # shellcheck disable=SC2086
        "$TC-gcc" $FBFLAGS -c "$FB/$s" -o "$OUT/obj/$(basename "$s" .c).o"
    done
    "$TC-ar" rcs "$OUT/obj/libfbink.a" "$OUT"/obj/*.o
fi

"$TC-gcc" -O2 -Wall -std=gnu11 -D_GNU_SOURCE -DFBINK_FOR_KOBO -I"$FB" -I"$FB/stb" \
    "$HERE/ui.c" "$HERE/kobo.c" "$OUT/obj/libfbink.a" -lm ${KT_LDFLAGS:-} -o "$OUT/kt-home"
"$TC-strip" "$OUT/kt-home"
gcc -O2 -Wall -I"$FB/stb" "$HERE/ui.c" "$HERE/host.c" -lm -o "$OUT/kt-home-host"
echo "built $OUT/kt-home ($(wc -c <"$OUT/kt-home") bytes) and $OUT/kt-home-host"
