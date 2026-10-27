#!/bin/sh
# PC test launcher: runs the x86_64 chromium-headless-shell (chromium/fetch/amd64) through the very same
# chromium.sh the Kobo uses.  Fonts/fontconfig data come from the armhf bundle build (dist/.adds/chromium).
H="$(cd "$(dirname "$0")" && pwd)"
D="$H/fetch/amd64"
B="$(dirname "$H")/dist/.adds/chromium"
[ -d "$B/fonts" ] || "$H/build-bundle.sh" >/dev/null
for x in fonts fc fonts.conf.in; do [ -e "$D/$x" ] || cp -r "$B/$x" "$D/$x"; done
export CHROMIUM_DIR="$D" CHROMIUM_DNS=never CHROMIUM_TMP="${CHROMIUM_TMP:-/tmp/kt-chromium-pc}"
exec "$H/chromium.sh" "$@"
