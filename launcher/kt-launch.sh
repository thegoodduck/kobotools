#!/bin/sh
# Launch a kobotools app inside KOReader. Usage: kt-launch.sh <app>
# Called from NickelMenu (cmd_spawn). KOReader's own script restarts Nickel on exit.
KT_APP="$1"
export KT_APP
exec /mnt/onboard/.adds/koreader/koreader.sh
