#!/bin/sh
# End-to-end checks of ktvdec itself (ARM build under qemu-arm-static, through its shared memory): the
# dithered formats against tools/ktv-prerender.py's Ditherer, and KTVR playback (see test_ktvdec.py).
# Needs the armhf cross compiler, qemu-arm-static, FFmpeg's ARM libs (FFARM=prefix, default
# native/ktvdec/out/arm), ffmpeg with libx264 on the PC, and Python 3 with numpy.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
FFARM="${FFARM:-$HERE/out/arm}"
TC="${CROSS_TC:-arm-linux-gnueabihf}"
if ! command -v "$TC-gcc" >/dev/null || ! command -v qemu-arm-static >/dev/null || [ ! -f "$FFARM/lib/libavcodec.a" ]; then
    echo "(no ARM cross build here: skipped)"; exit 0
fi
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
"$TC-gcc" -O2 -mcpu=cortex-a53 -mfpu=neon-fp-armv8 -mfloat-abi=hard -Wall -std=gnu11 -I"$FFARM/include" \
    "$HERE/ktvdec.c" "$HERE/ktv_conv.c" "$HERE/ktv_raw.c" "$HERE/ktv_dns.c" -L"$FFARM/lib" -lavformat -lavcodec \
    -lswscale -lswresample -lavutil -lmbedtls -lmbedx509 -lmbedcrypto -lm -lpthread -static -o "$T/ktvdec"
python3 "$HERE/test_ktvdec.py" "$T/ktvdec" "$T"
