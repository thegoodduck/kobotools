#!/bin/sh
# Build Doom for the Kobo (kt-doom, static armhf) and a PC test driver (kt-doom-host).
#   out/kt-doom       copied to apps/kt_doom.koplugin/kt-doom (committed, so the Updates app ships it)
#   out/kt-doom-host  plays a scripted game headless, writes doom-title.ppm / doom-play.ppm to $KT_SHOTS
# doomgeneric (GPL-2) is fetched at a pinned commit into third_party/. Needs FBInk's static lib from
# launcher/native/build.sh (run that first). Cross compiler: same as build.sh (CROSS_TC).
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
DG="$ROOT/third_party/doomgeneric"
DG_REV=e257a09
FB="$ROOT/third_party/FBInk"
TC="${CROSS_TC:-arm-linux-gnueabihf}"
OUT="$HERE/out"
mkdir -p "$OUT"
if [ ! -f "$DG/doomgeneric/doomgeneric.c" ]; then
    git clone -q https://github.com/ozkl/doomgeneric.git "$DG"
    git -C "$DG" checkout -q "$DG_REV"
fi
[ -f "$ROOT/launcher/native/out/obj/libfbink.a" ] || CROSS_TC="$TC" KT_LDFLAGS=-static "$ROOT/launcher/native/build.sh"

# the engine, minus the other platforms' front ends and SDL sound
SRC=""
for f in "$DG"/doomgeneric/*.c; do
    case "$(basename "$f")" in
        doomgeneric_*.c|i_sdl*.c|i_allegro*.c) ;;
        *) SRC="$SRC $f" ;;
    esac
done
CF="-O2 -w -std=gnu99 -DNORMALUNIX -DLINUX -D_DEFAULT_SOURCE -DDOOMGENERIC_RESX=320 -DDOOMGENERIC_RESY=200 -I$DG/doomgeneric -I$FB -I$FB/stb"

# shellcheck disable=SC2086
"$TC-gcc" $CF -DFBINK_FOR_KOBO $SRC "$HERE/doomgeneric_kobo.c" "$ROOT/launcher/native/out/obj/libfbink.a" -lm -static -o "$OUT/kt-doom"
"$TC-strip" "$OUT/kt-doom"
# shellcheck disable=SC2086
gcc $CF -DKT_HOST $SRC "$HERE/doomgeneric_kobo.c" -lm -o "$OUT/kt-doom-host"
cp "$OUT/kt-doom" "$ROOT/apps/kt_doom.koplugin/kt-doom"
echo "built $OUT/kt-doom ($(wc -c <"$OUT/kt-doom") bytes) and $OUT/kt-doom-host"
