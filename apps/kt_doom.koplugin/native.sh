#!/bin/sh
# Run Doom (called by claude-apps-kbmenu.sh with KOREADER_DIR set). Copies the binary to /tmp so it
# can be made executable whatever the FAT mount allows. Your own IWAD (doom.wad, doom2.wad, ...) in
# /mnt/onboard/.adds/kobotools/doom/ is used instead of the shareware doom1.wad.
HERE="$(cd "$(dirname "$0")" && pwd)"
DATA=/mnt/onboard/.adds/kobotools/doom
mkdir -p "$DATA"
cp -f "$HERE/kt-doom" /tmp/kt-doom && chmod 755 /tmp/kt-doom || exit 1
WAD="$HERE/doom1.wad"
for w in "$DATA"/*.wad "$DATA"/*.WAD; do [ -f "$w" ] && WAD="$w" && break; done
FONT="${KOREADER_DIR:-/mnt/onboard/.adds/koreader}/fonts/noto/NotoSans-Bold.ttf"
cd "$DATA" && HOME="$DATA" /tmp/kt-doom "$FONT" -iwad "$WAD" -savedir "$DATA"
RC=$?
rm -f /tmp/kt-doom
exit $RC
