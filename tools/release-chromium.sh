#!/bin/sh
# Publish the Chromium engine bundle (dist/.adds/chromium, ~210 MB, not in git) as a GitHub release,
# so the Kobo's Updates app can install it over Wi-Fi ("Chromium engine" item) without the PC.
#
# Usage: tools/release-chromium.sh [--dry-run] [--repo owner/name]
#   Build the bundle first: chromium/build-bundle.sh   (see chromium/README.md)
#   Needs the GitHub CLI (gh), logged in with write access to the repository.
#
# Release "chromium-<version>" (never marked as the repository's latest release) with two assets:
#   kt-chromium.tar.gz  the bundle folder "chromium/" packed
#   kt-chromium.json    {format, version, chromium, built, size, sha256, unpacked_bytes, files}
# The Kobo checks size + SHA-256 of the download and the file count / total bytes / BUNDLE_VERSION after
# unpacking before it swaps the new engine in.
# <version> = Debian's chromium version (from the fetched rootfs) + build date, or CHROMIUM_RELEASE_VERSION.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
B="$ROOT/dist/.adds/chromium"
OUT="$ROOT/dist/release"
DRY=0
REPO=""
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) DRY=1 ;;
        --repo) shift; REPO="$1" ;;
        *) echo "unknown option: $1"; exit 2 ;;
    esac
    shift
done

[ -x "$B/chromium-headless-shell" ] || { echo "no bundle in $B: run chromium/build-bundle.sh first"; exit 1; }
[ -f "$B/lib/ld-linux-armhf.so.3" ] && [ -f "$B/chromium.sh" ] || { echo "bundle in $B looks incomplete"; exit 1; }

# --- version ---------------------------------------------------------------------------------------
CRVER=""
STATUS="$ROOT/chromium/fetch/rootfs/var/lib/dpkg/status"
if [ -f "$STATUS" ]; then
    CRVER="$(awk '/^Package: chromium-headless-shell$/ {p=1} p && /^Version:/ {print $2; exit}' "$STATUS")"
fi
VER="${CHROMIUM_RELEASE_VERSION:-${CRVER:-unknown}-$(date +%Y%m%d)}"
# keep tag names plain (git refuses ~ : ^ ? * [ \ and spaces)
VER="$(printf %s "$VER" | sed 's/[^A-Za-z0-9._+-]/-/g')"
TAG="chromium-$VER"
echo "version: $VER (Debian chromium ${CRVER:-?})  tag: $TAG"

# --- pack ------------------------------------------------------------------------------------------
printf '%s\n' "$VER" > "$B/BUNDLE_VERSION"
rm -rf "$OUT"; mkdir -p "$OUT"
TGZ="$OUT/kt-chromium.tar.gz"
# no symlinks in the bundle (the Kobo's partition is VFAT); owner/group stripped
if [ -n "$(find "$B" -type l | head -n 1)" ]; then echo "the bundle contains symlinks; VFAT can't hold them"; exit 1; fi
tar -C "$ROOT/dist/.adds" --owner=0 --group=0 --numeric-owner -czf "$TGZ" chromium
SIZE="$(stat -c %s "$TGZ")"
SHA="$(sha256sum "$TGZ" | cut -d' ' -f1)"
FILES="$(find "$B" -type f | wc -l | tr -d ' ')"
BYTES="$(find "$B" -type f -printf '%s\n' | awk '{s+=$1} END {printf "%d", s}')"
cat > "$OUT/kt-chromium.json" <<EOF
{
  "format": 1,
  "version": "$VER",
  "chromium": "${CRVER:-unknown}",
  "built": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "asset": "kt-chromium.tar.gz",
  "size": $SIZE,
  "sha256": "$SHA",
  "unpacked_bytes": $BYTES,
  "files": $FILES
}
EOF
echo "packed: $TGZ ($(du -h "$TGZ" | cut -f1), $FILES files, $BYTES bytes unpacked)"
cat "$OUT/kt-chromium.json"

if [ "$DRY" = 1 ]; then echo "dry run: not publishing"; exit 0; fi
command -v gh >/dev/null || { echo "GitHub CLI (gh) not found"; exit 1; }
set -- --title "Chromium engine $VER" --latest=false \
    --notes "Chromium engine bundle for kobotools (Debian chromium-headless-shell ${CRVER:-?}, armhf, own glibc). Install it on the Kobo: Claude Apps → Updates → Chromium engine. Built by tools/release-chromium.sh; not a source release."
[ -n "$REPO" ] && set -- "$@" --repo "$REPO"
gh release create "$TAG" "$TGZ" "$OUT/kt-chromium.json" "$@"
echo "published $TAG"
