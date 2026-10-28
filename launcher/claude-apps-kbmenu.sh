#!/bin/sh
# Claude Apps session, started from NickelMenu: stop Nickel, show the native launcher (kt-home),
# run each picked app in KOReader, come back to the launcher, and restart Nickel on Exit.
# NOTE: keep "kbmenu" in this file's name. When Nickel isn't running, koreader.sh reboots on
# exit unless a process matching "kbmenu" is alive (the Kobo Start Menu convention); this
# script is that process while KOReader runs.
HERE=/mnt/onboard/.adds/kobotools
LOG="$HERE/claude-apps.log"
[ -f "$LOG" ] && [ "$(wc -c <"$LOG")" -gt 200000 ] && mv -f "$LOG" "$LOG.old"
echo "=== $(date)" >>"$LOG"

KODIR=""
for d in /mnt/onboard/.adds/koreader /mnt/onboard/.adds/koreader*/koreader; do
    [ -x "$d/koreader.sh" ] && KODIR="$d" && break
done
if [ -z "$KODIR" ] || [ ! -x "$HERE/kt-home" ]; then
    echo "missing KOReader or kt-home, staying in Nickel" >>"$LOG"
    exit 1
fi
export KOREADER_DIR="$KODIR"
FONTS="$KODIR/fonts/noto"

# Stop Nickel the way koreader.sh does, keeping the bits of its env that koreader.sh/nickel.sh need.
if pkill -0 nickel; then
    # shellcheck disable=SC2046
    export $(grep -s -E -e '^(DBUS_SESSION_BUS_ADDRESS|NICKEL_HOME|WIFI_MODULE|LANG|INTERFACE|PLATFORM|PRODUCT)=' "/proc/$(pidof -s nickel)/environ")
    sync
    killall -q -TERM nickel hindenburg sickel fickel strickel fontickel adobehost foxitpdf iink dhcpcd-dbus dhcpcd bluealsa bluetoothd fmon nanoclock.lua memorylogger QtWebEngineProcess
    n=0
    while pkill -0 nickel && [ $n -lt 16 ]; do
        usleep 250000
        n=$((n + 1))
    done
    rm -f /tmp/nickel-hardware-status
fi

export KT_HOME_LOG="$LOG"
RC=0
while :; do
    APP="$("$HERE/kt-home" "$HERE/apps.txt" "$KODIR/plugins" \
        "$FONTS/NotoSans-Regular.ttf" "$FONTS/NotoSans-Bold.ttf" /tmp/kt-home.state 2>>"$LOG")" || break
    [ -n "$APP" ] || break
    echo "launch $APP" >>"$LOG"
    KT_APP="$APP" "$KODIR/koreader.sh"
    RC=$?
    echo "koreader exit $RC" >>"$LOG"
    # 88: the user asked KOReader to power off / reboot; it's already on its way.
    [ "$RC" -eq 88 ] && exit 0
done

echo "back to Nickel" >>"$LOG"
cd "$KODIR" && ./nickel.sh &
exit 0
