#!/bin/sh
# Copy kobotools onto a mounted Kobo Clara 2E (black & white, slower CPU).
# Usage: ./install2e.sh [/path/to/KOBOeReader]
# Differences from install.sh:
#  - no Chromium bundle (~210 MB, too heavy for the 2E) and no apps that need it
#    (listed in SKIP below); Lite Web stays as the browser.
#  - colours are drawn as high-contrast greys: ktkit detects the B/W screen itself.
set -e
SKIP="chromium youtube"
KOBO="${1:-$(findmnt -rn -o TARGET -S LABEL=KOBOeReader 2>/dev/null || true)}"
[ -d "$KOBO/.adds" ] || { echo "Kobo not found (got '$KOBO')"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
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

# Drop skipped apps from the launcher list and the plugin set.
pat="$(echo "$SKIP" | sed 's/ /|/g')"
grep -Ev "^($pat)\|" "$DIST/.adds/kobotools/apps.txt" > "$KOBO/.adds/kobotools/apps.txt"
for p in "$DIST"/koreader-plugins/*.koplugin; do
    n="$(basename "$p" .koplugin)"; n="${n#kt_}"
    rm -rf "$KOR/plugins/$(basename "$p")"
    case " $SKIP " in *" $n "*) continue ;; esac
    cp -r "$p" "$KOR/plugins/"
done
# Remove a Chromium bundle left by an earlier full install (frees ~210 MB).
rm -rf "$KOBO/.adds/chromium"
sync -f "$KOBO" 2>/dev/null || sync  # flush only the Kobo, not every disk
echo "Installed Clara 2E build to $KOBO (KOReader: ${KOR#$KOBO/}; skipped: $SKIP). Eject the Kobo, then open the NickelMenu tab."
