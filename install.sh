#!/bin/sh
# Copy kobotools onto a mounted Kobo. Usage: ./install.sh [/path/to/KOBOeReader]
set -e
KOBO="${1:-$(findmnt -rn -o TARGET -S LABEL=KOBOeReader 2>/dev/null || true)}"
[ -d "$KOBO/.adds" ] || { echo "Kobo not found (got '$KOBO')"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
# KOReader's folder name varies (.adds/koreader, .adds/koreader-kobo-vX/koreader).
KOR=""
for d in "$KOBO/.adds/koreader" "$KOBO"/.adds/koreader*/koreader; do
    [ -f "$d/koreader.sh" ] && { KOR="$d"; break; }
done
[ -n "$KOR" ] || { echo "KOReader not found under $KOBO/.adds"; exit 1; }

"$HERE/tools/build-dist.sh"
DIST="$HERE/dist"
mkdir -p "$KOBO/.adds/kobotools" "$KOBO/.adds/nm"
cp "$DIST/.adds/kobotools/"* "$KOBO/.adds/kobotools/"
cp "$DIST/.adds/nm/kobotools" "$KOBO/.adds/nm/kobotools"
for p in "$DIST"/koreader-plugins/*.koplugin; do
    rm -rf "$KOR/plugins/$(basename "$p")"
    cp -r "$p" "$KOR/plugins/"
done
if [ -d "$DIST/.adds/chromium" ]; then
    echo "Copying Chromium ($(du -sh "$DIST/.adds/chromium" | cut -f1))…"
    rm -rf "$KOBO/.adds/chromium"
    cp -r "$DIST/.adds/chromium" "$KOBO/.adds/"
fi
[ -f "$HERE/cookies.txt" ] && mkdir -p "$KOBO/.kobotools/youtube" && cp "$HERE/cookies.txt" "$KOBO/.kobotools/youtube/cookies.txt"
sync
echo "Installed to $KOBO (KOReader: ${KOR#$KOBO/}). Eject the Kobo, then open the NickelMenu tab."
