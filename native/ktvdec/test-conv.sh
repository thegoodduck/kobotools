#!/bin/sh
# Checks ktv_conv (ktvdec's picture converter): conv_test --selftest built for the PC (plain C), and, when
# the armhf cross compiler, qemu-arm-static and FFmpeg's ARM libs are there (FFARM=prefix, default
# native/ktvdec/out/arm), for ARM with NEON and without: all must pass and make the same picture hash.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
gcc -O2 -Wall -std=gnu11 "$HERE/conv_test.c" "$HERE/ktv_conv.c" -lm -o "$T/ct"
"$T/ct" --selftest >"$T/pc.txt" || { cat "$T/pc.txt"; exit 1; }
cat "$T/pc.txt"
# exact-size pictures (decoded size = output size) must stay the bytes the general path made before the
# exact-size path existed (hash recorded from that code)
EXACT_HASH=b074f449
if ! grep -q "exact-size hash $EXACT_HASH" "$T/pc.txt"; then echo "FAIL: exact-size pictures changed (want $EXACT_HASH)"; exit 1; fi
FFARM="${FFARM:-$HERE/out/arm}"
TC="${CROSS_TC:-arm-linux-gnueabihf}"
if command -v "$TC-gcc" >/dev/null && command -v qemu-arm-static >/dev/null && [ -f "$FFARM/lib/libswscale.a" ]; then
    A="-O2 -mcpu=cortex-a53 -mfpu=neon-fp-armv8 -mfloat-abi=hard -Wall -std=gnu11 -DWITH_SWS -I$FFARM/include"
    L="-L$FFARM/lib -lswscale -lavutil -lm -lpthread -static"
    "$TC-gcc" $A "$HERE/conv_test.c" "$HERE/ktv_conv.c" $L -o "$T/ct-neon"
    "$TC-gcc" $A -U__ARM_NEON -U__ARM_NEON__ "$HERE/conv_test.c" "$HERE/ktv_conv.c" $L -o "$T/ct-c"
    for f in neon c; do
        qemu-arm-static "$T/ct-$f" --selftest >"$T/$f.txt" || { sed "s/^/arm $f: /" "$T/$f.txt"; exit 1; }
        sed "s/^/arm $f: /" "$T/$f.txt"
    done
    h=$(grep hash "$T/pc.txt"); for f in neon c; do
        if [ "$(grep hash "$T/$f.txt")" != "$h" ]; then echo "FAIL: $f picture differs from the PC build"; exit 1; fi
    done
    echo "ARM NEON, ARM C and PC C make the same pictures"
else
    echo "(no ARM cross build here: PC check only)"
fi
