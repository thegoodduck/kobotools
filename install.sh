#!/bin/sh
# Copy kobotools onto a mounted Kobo. Usage: ./install.sh [/path/to/KOBOeReader]
set -e
KOBO="${1:-$(findmnt -rn -o TARGET -S LABEL=KOBOeReader 2>/dev/null || true)}"
[ -d "$KOBO/.adds/koreader" ] || { echo "Kobo with KOReader not found (got '$KOBO')"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$KOBO/.adds/kobotools" "$KOBO/.adds/nm" "$KOBO/.kobotools/youtube"
cp "$HERE/launcher/kt-launch.sh" "$KOBO/.adds/kobotools/"
cp "$HERE/nickelmenu/kobotools" "$KOBO/.adds/nm/kobotools"
for p in "$HERE"/apps/*.koplugin; do
    rm -rf "$KOBO/.adds/koreader/plugins/$(basename "$p")"
    cp -r "$p" "$KOBO/.adds/koreader/plugins/"
done
[ -f "$HERE/cookies.txt" ] && cp "$HERE/cookies.txt" "$KOBO/.kobotools/youtube/cookies.txt"
sync
echo "Installed to $KOBO. Eject the Kobo, then look for the new NickelMenu entries."
