#!/bin/sh
# Stop kobotools data showing up in the Kobo library.
# Nickel skipped hidden folders except names starting with ".kobo" — and ".kobotools" starts with
# ".kobo", so cached xkcd/APOD images there were imported. This script:
#   1. backs up "Kobo eReader.conf" and adds .kobotools to ExcludeSyncFolders,
#   2. deletes the xkcd/APOD image caches (the apps download them again),
#   3. moves Read Later articles from /ReadLater into the hidden app-data folder.
# Usage: tools/fix-kobo-library.sh [/path/to/KOBOeReader]   (then eject the Kobo safely)
set -e
K="${1:-/run/media/$USER/KOBOeReader}"
C="$K/.kobo/Kobo/Kobo eReader.conf"
[ -f "$C" ] || { echo "Kobo not found at $K"; exit 1; }

[ -f "$C.before-kobotools-fix" ] || cp "$C" "$C.before-kobotools-fix"
if grep -q 'ExcludeSyncFolders=(\\\\.kobotools|' "$C"; then
    echo "ExcludeSyncFolders already excludes .kobotools"
elif grep -q '^ExcludeSyncFolders=' "$C"; then
    sed -i 's/^ExcludeSyncFolders=\(.*\)$/ExcludeSyncFolders=(\\\\.kobotools|\1)/' "$C"
else
    sed -i 's/^\[FeatureSettings\]$/[FeatureSettings]\nExcludeSyncFolders=(\\\\.kobotools|\\\\.(?!kobo|adobe)).*?/' "$C"
fi
grep '^ExcludeSyncFolders=' "$C"

rm -rf "$K/.kobotools/xkcd/cache" "$K/.kobotools/apod/cache"
echo "removed xkcd/apod image caches"

if [ -d "$K/ReadLater" ]; then
    mkdir -p "$K/.kobotools/readlater"
    mv "$K/ReadLater/"* "$K/.kobotools/readlater/" 2>/dev/null || true
    rmdir "$K/ReadLater" 2>/dev/null || true
    echo "moved Read Later articles into .kobotools/readlater"
fi
sync
echo "done — eject the Kobo; Nickel drops the removed items when it rescans the library"
