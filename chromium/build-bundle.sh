#!/bin/bash
# Build dist/.adds/chromium/ (armhf headless Chromium + own glibc) from chromium/fetch/rootfs.
# Usage: chromium/build-bundle.sh [out_dir]    (default: <repo>/dist/.adds/chromium)
# Env:   DEVICE_DIR  absolute device path of the bundle (default /mnt/onboard/.adds/chromium)
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
FETCH="$HERE/fetch"
RFS="$FETCH/rootfs"
CR="$RFS/usr/lib/chromium"
LIBSRC="$RFS/lib/arm-linux-gnueabihf"
PATCHELF="$FETCH/host/usr/bin/patchelf"
DEVICE_DIR="${DEVICE_DIR:-/mnt/onboard/.adds/chromium}"
OUT="${1:-$ROOT/dist/.adds/chromium}"
KOFONTS="$ROOT/harness/lib/koreader/fonts"

[ -x "$CR/chromium-headless-shell" ] || { echo "missing $CR/chromium-headless-shell"; exit 1; }
rm -rf "${OUT:?}"
mkdir -p "$OUT/lib/pulseaudio" "$OUT/locales" "$OUT/fonts" "$OUT/tmpl"

# --- engine + data files (dereferenced copies; target FS is VFAT) -----------------------------
cp -L "$CR/chromium-headless-shell" "$OUT/"
for f in icudtl.dat snapshot_blob.bin v8_context_snapshot.bin resources.pak \
         headless_lib_data.pak headless_lib_strings.pak headless_command_resources.pak \
         chrome_100_percent.pak chrome_200_percent.pak; do
    cp -L "$CR/$f" "$OUT/"
done
cp -L "$CR/locales/en-US.pak" "$OUT/locales/"
# NOT shipped: libEGL/libGLESv2/libvk_*/libvulkan/validation layers (GL is disabled: --use-gl=disabled),
# chrome_crashpad_handler (crash reporter disabled), other locales.

# --- shared libs: recursive DT_NEEDED closure + dlopen'd extras --------------------------------
declare -A seen
queue=("$OUT/chromium-headless-shell")
EXTRAS=(libnss_dns.so.2 libnss_files.so.2 libresolv.so.2 libsoftokn3.so libfreeblpriv3.so libfreebl3.so
        libnssckbi.so libsoftokn3.chk libfreeblpriv3.chk libfreebl3.chk)
find_lib() { # name -> path
    for d in "$LIBSRC" "$LIBSRC/pulseaudio"; do [ -e "$d/$1" ] && { echo "$d/$1"; return 0; }; done
    return 1
}
copy_lib() {
    local n="$1" src dst
    src="$(find_lib "$n")" || return 1
    dst="$OUT/lib/$n"; case "$src" in */pulseaudio/*) dst="$OUT/lib/pulseaudio/$n";; esac
    cp -L "$src" "$dst"; chmod 755 "$dst"
    case "$n" in *.so*) queue+=("$dst");; esac
}
for n in "${EXTRAS[@]}"; do
    [ -n "${seen[$n]:-}" ] && continue; seen[$n]=1
    copy_lib "$n" || echo "warn: extra $n not found"
done
while [ ${#queue[@]} -gt 0 ]; do
    f="${queue[0]}"; queue=("${queue[@]:1}")
    for n in $(readelf -d "$f" 2>/dev/null | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p'); do
        [ -n "${seen[$n]:-}" ] && continue; seen[$n]=1
        copy_lib "$n" || echo "warn: NEEDED $n not found"
    done
done
cp -L "$RFS/lib/ld-linux-armhf.so.3" "$OUT/lib/ld-linux-armhf.so.3"; chmod 755 "$OUT/lib/ld-linux-armhf.so.3"

# --- patch ELF interpreter (absolute device path) ------------------------------------
# (no --set-rpath: patchelf would rewrite .dynstr and grow the binary by 15 MB; chromium.sh sets LD_LIBRARY_PATH)
"$PATCHELF" --set-interpreter "$DEVICE_DIR/lib/ld-linux-armhf.so.3" "$OUT/chromium-headless-shell"

# --- fonts --------------------------------------------------------------------------------------
for f in DejaVuSans.ttf DejaVuSans-Bold.ttf DejaVuSerif.ttf DejaVuSerif-Bold.ttf DejaVuSansMono.ttf; do
    cp -L "$RFS/usr/share/fonts/truetype/dejavu/$f" "$OUT/fonts/"
done
# Extra coverage from KOReader's own font set when available (Noto = Latin/Greek/Cyrillic, Arabic,
# Devanagari, Bengali). No CJK font is shipped (NotoSansCJK is ~16 MB). Skipped if harness copy absent.
for f in noto/NotoSans-Regular.ttf noto/NotoSans-Bold.ttf noto/NotoSans-Italic.ttf noto/NotoSerif-Regular.ttf \
         noto/NotoSerif-Bold.ttf noto/NotoSerif-Italic.ttf noto/NotoSans-BoldItalic.ttf \
         noto/NotoNaskhArabic-Regular.ttf noto/NotoSansDevanagariUI-Regular.ttf noto/NotoSansBengaliUI-Regular.ttf; do
    [ -f "$KOFONTS/$f" ] && cp -L "$KOFONTS/$f" "$OUT/fonts/" || true
done
# fontconfig: Debian's stock fonts.conf + conf.d (needed: without the default-family/alias rules Skia aborts
# with "SkFontMgr_FontConfigInterface: Not implemented" on <input>), dirs rewritten at launch by chromium.sh.
mkdir -p "$OUT/fc/conf.d"
cp -L "$RFS"/etc/fonts/conf.d/*.conf "$OUT/fc/conf.d/"
rm -f "$OUT/fc/conf.d/"{10-hinting-slight,11-lcdfilter-default,10-sub-pixel-none,65-fonts-persian,69-unifont,80-delicious,50-user,51-local}.conf
cp "$HERE/99-kobo.conf" "$OUT/fc/conf.d/99-kobo.conf"
python3 - "$RFS/etc/fonts/fonts.conf" "$OUT/fonts.conf.in" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
s = re.sub(r'<dir[^>]*>.*?</dir>', '', s)
s = re.sub(r'<cachedir[^>]*>.*?</cachedir>', '', s)
s = s.replace('<include ignore_missing="yes">conf.d</include>', '<include ignore_missing="yes">@BUNDLE@/fc/conf.d</include>')
s = s.replace('</fontconfig>', '<dir>@BUNDLE@/fonts</dir>\n<cachedir>@CACHE@</cachedir>\n</fontconfig>')
open(sys.argv[2], 'w').write(s)
PY
rmdir "$OUT/tmpl"

cp "$HERE/chromium.sh" "$OUT/chromium.sh"; chmod 755 "$OUT/chromium.sh"
cp "$HERE/diag.sh" "$OUT/diag.sh"; chmod 755 "$OUT/diag.sh"      # NickelMenu "Chromium Diagnostics" (cmd_output)
echo "bundle: $OUT"; du -sh "$OUT"; du -sh "$OUT"/* | sort -h | tail -n 6
echo "libs: $(ls "$OUT/lib" | wc -l)"
