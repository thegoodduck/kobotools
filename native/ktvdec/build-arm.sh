#!/bin/sh
# Build ktvdec for the Kobo (armhf, Cortex-A53 in 32-bit mode with NEON), fully static, and copy it to
# apps/kt_video.koplugin/bin/ktvdec (the Updates app delivers it from there).
#   CROSS_TC=arm-linux-gnueabihf native/ktvdec/build-arm.sh      (Ubuntu's armhf cross compiler)
# Pieces (downloaded once into third_party/, built once into native/ktvdec/out/):
#   mbedTLS 3.6  HTTPS (Apache-2.0: FFmpeg then needs --enable-version3, so the binary is LGPLv3)
#   FFmpeg 7.1   decoders h264 vp9 aac opus; demuxers mov (MP4/M4A), matroska (WebM), hls, mpegts;
#                protocols file pipe http https tcp tls hls crypto; swscale, swresample
# FFmpeg's own AV1 decoder is hardware-only (software AV1 would need dav1d): YouTube is asked for H.264/VP9.
# The hevc parser is only there for aom_film_grain.o, which FFmpeg 7.1's h264 needs but builds only with HEVC.
# ktv_raw.c plays prerendered KTVR files (tools/ktv-prerender.py) into the same shared memory.
# ktv_conv.c converts the picture (YUV 4:2:0 to BGRX/RGBX/grey, scaled and rotated, NEON) in place of swscale.
# ktv_dns.c replaces glibc's getaddrinfo (a static glibc would need the Kobo's NSS modules at run time).
# Never run out/ktvdec on the PC.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
TC="${CROSS_TC:-$HOME/x-tools/arm-kobo-linux-gnueabihf/bin/arm-kobo-linux-gnueabihf}"
TP="$ROOT/third_party"
OUT="$HERE/out"
PREFIX="$OUT/arm"
CFL="-O2 -mcpu=cortex-a53 -mfpu=neon-fp-armv8 -mfloat-abi=hard"
# mbedTLS as plain ARMv7: built for ARMv8 it compiles its crypto-extension AES, which this 32-bit
# toolchain can't (and the A53's 32-bit mode is fast enough without it)
MBFL="-O2 -march=armv7-a -mtune=cortex-a53 -mfpu=neon -mfloat-abi=hard"
FFV=7.1.1
MBV=3.6.2
mkdir -p "$OUT" "$TP" "$PREFIX"

fetch() { # url file dir
    if [ ! -d "$TP/$3" ]; then
        curl -fsSL "$1" -o "$TP/$2"
        tar -C "$TP" -xf "$TP/$2"
    fi
}
fetch "https://ffmpeg.org/releases/ffmpeg-$FFV.tar.xz" "ffmpeg-$FFV.tar.xz" "ffmpeg-$FFV"
fetch "https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-$MBV/mbedtls-$MBV.tar.bz2" "mbedtls-$MBV.tar.bz2" "mbedtls-$MBV"

if [ ! -f "$PREFIX/lib/libmbedtls.a" ]; then
    rm -rf "$OUT/mbedbuild"
    cmake -S "$TP/mbedtls-$MBV" -B "$OUT/mbedbuild" -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=arm \
        -DCMAKE_C_COMPILER="$TC-gcc" -DCMAKE_C_FLAGS="$MBFL" -DCMAKE_BUILD_TYPE=Release -DMBEDTLS_FATAL_WARNINGS=OFF \
        -DENABLE_TESTING=OFF -DENABLE_PROGRAMS=OFF -DUSE_SHARED_MBEDTLS_LIBRARY=OFF -DUSE_STATIC_MBEDTLS_LIBRARY=ON \
        -DCMAKE_INSTALL_PREFIX="$PREFIX" >/dev/null
    cmake --build "$OUT/mbedbuild" -j"$(nproc)" >/dev/null
    cmake --install "$OUT/mbedbuild" >/dev/null
fi

if [ ! -f "$PREFIX/lib/libavcodec.a" ]; then
    rm -rf "$OUT/ffbuild"; mkdir -p "$OUT/ffbuild"
    (cd "$OUT/ffbuild" && "$TP/ffmpeg-$FFV/configure" --prefix="$PREFIX" \
        --enable-cross-compile --cross-prefix="$TC-" --arch=arm --cpu=cortex-a53 --target-os=linux \
        --extra-cflags="$CFL -I$PREFIX/include" --extra-ldflags="-L$PREFIX/lib" --pkg-config=false \
        --enable-neon --enable-static --disable-shared --disable-programs --disable-doc --disable-debug \
        --disable-everything --disable-autodetect --disable-iconv --disable-avdevice --disable-avfilter \
        --enable-network --enable-mbedtls --enable-version3 \
        --enable-decoder=h264,vp9,aac,opus --enable-parser=h264,vp9,hevc,aac,opus \
        --enable-demuxer=mov,matroska,hls,mpegts \
        --enable-protocol=file,pipe,http,https,tcp,tls,hls,crypto \
        --enable-swscale --enable-swresample >"$OUT/ffconfigure.log")
    make -C "$OUT/ffbuild" -j"$(nproc)" >/dev/null 2>"$OUT/ffbuild.log"
    make -C "$OUT/ffbuild" install >/dev/null
fi

"$TC-gcc" $CFL -Wall -std=gnu11 -I"$PREFIX/include" "$HERE/ktvdec.c" "$HERE/ktv_conv.c" "$HERE/ktv_raw.c" "$HERE/ktv_dns.c" \
    -L"$PREFIX/lib" -lavformat -lavcodec -lswscale -lswresample -lavutil -lmbedtls -lmbedx509 -lmbedcrypto \
    -lm -lpthread -static -o "$OUT/ktvdec"
"$TC-strip" "$OUT/ktvdec"
mkdir -p "$ROOT/apps/kt_video.koplugin/bin"
cp "$OUT/ktvdec" "$ROOT/apps/kt_video.koplugin/bin/ktvdec"
echo "built $OUT/ktvdec ($(wc -c <"$OUT/ktvdec") bytes) -> apps/kt_video.koplugin/bin/ktvdec"
