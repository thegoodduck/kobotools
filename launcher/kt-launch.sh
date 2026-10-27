#!/bin/sh
# Launch a kobotools app inside KOReader. Usage: kt-launch.sh <app>
# Called from NickelMenu (cmd_spawn). KOReader's own script restarts Nickel on exit.
KT_APP="$1"
export KT_APP
# KOReader may live in .adds/koreader or a versioned folder such as
# .adds/koreader-kobo-v2025.08/koreader; take the first that exists.
for ko in /mnt/onboard/.adds/koreader/koreader.sh \
          /mnt/onboard/.adds/koreader*/koreader/koreader.sh \
          /mnt/onboard/.adds/koreader*/koreader.sh; do
    [ -x "$ko" ] && exec "$ko"
done
echo "kobotools: koreader.sh not found" > /mnt/onboard/.adds/kobotools/launch-error.txt
