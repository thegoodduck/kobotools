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
ROLLED=""
while :; do
    # A new launcher program from the Updates app (staged as kt-home.new): it must pass a self-test
    # (draws the home screen in memory, no screen or touch) before it replaces the old one, which
    # is kept as kt-home.old. A failing one is set aside as kt-home.bad.
    if [ -f "$HERE/kt-home.new" ]; then
        chmod 755 "$HERE/kt-home.new"
        if KT_SELFTEST=1 "$HERE/kt-home.new" "$HERE/apps.txt" "$KODIR/plugins" \
            "$FONTS/NotoSans-Regular.ttf" "$FONTS/NotoSans-Bold.ttf" >>"$LOG" 2>&1; then
            mv -f "$HERE/kt-home" "$HERE/kt-home.old" && mv -f "$HERE/kt-home.new" "$HERE/kt-home"
            echo "kt-home updated (previous one kept as kt-home.old)" >>"$LOG"
        else
            mv -f "$HERE/kt-home.new" "$HERE/kt-home.bad"
            echo "new kt-home failed its self-test: kept the old one" >>"$LOG"
        fi
    fi
    APP="$("$HERE/kt-home" "$HERE/apps.txt" "$KODIR/plugins" \
        "$FONTS/NotoSans-Regular.ttf" "$FONTS/NotoSans-Bold.ttf" /tmp/kt-home.state 2>>"$LOG")"
    KRC=$?
    # 0 = an app was picked, 1 = Exit / idle. Anything else (can't start, crash) right after an
    # update: go back to the previous launcher once, instead of dropping to Nickel every time.
    if [ "$KRC" -gt 1 ] && [ -z "$ROLLED" ] && [ -x "$HERE/kt-home.old" ]; then
        echo "kt-home failed ($KRC): back to the previous one" >>"$LOG"
        mv -f "$HERE/kt-home" "$HERE/kt-home.bad" && mv -f "$HERE/kt-home.old" "$HERE/kt-home"
        ROLLED=1
        continue
    fi
    [ "$KRC" -eq 0 ] || break
    [ -n "$APP" ] || break
    echo "launch $APP" >>"$LOG"
    # Native apps (e.g. Doom): the plugin folder carries native.sh, run it instead of KOReader.
    if [ -f "$KODIR/plugins/kt_$APP.koplugin/native.sh" ]; then
        sh "$KODIR/plugins/kt_$APP.koplugin/native.sh" >>"$LOG" 2>&1
        echo "native exit $?" >>"$LOG"
        continue
    fi
    # KT_LAUNCH_UP: when the app was picked (seconds since boot), so the app can tell how long it took to open
    KT_LAUNCH_UP="$(cut -d' ' -f1 /proc/uptime 2>/dev/null)" KT_APP="$APP" "$KODIR/koreader.sh"
    RC=$?
    echo "koreader exit $RC" >>"$LOG"
    # 88: the user asked KOReader to power off / reboot; it's already on its way.
    [ "$RC" -eq 88 ] && exit 0
done

echo "back to Nickel" >>"$LOG"
cd "$KODIR" && ./nickel.sh &
exit 0
