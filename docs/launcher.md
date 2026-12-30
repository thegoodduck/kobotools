# Claude Apps launcher (kt-home)

The native launcher (`launcher/native/`, C + FBInk) is what opens when you pick **Claude Apps** in
NickelMenu. It draws straight to the e-ink screen and starts KOReader only when you open an app.

## Screens

- **Home**: clock and date, gauges for battery, memory, storage and CPU (tap one to open System
  Monitor), the front light, then rows of apps: Pinned, Continue playing (games with a saved game),
  Recent, New apps, and Try something new today (five apps you've never opened, a new set each day).
  A red banner warns when the battery is at 15% or less and not charging.
- **Tabs**: All and one tab per category. Swipe sideways, or tap ‹ › to turn pages; the A–Z
  button jumps to a letter.
- **Search** (magnifier): an on-screen keyboard; results update as you type. Typos are forgiven
  from 4 letters on ("minesweper" finds Minesweeper), and several words must all appear.
- **Settings** (gear).

## Touch

- Tap an app to open it.
- Press and hold an app (about 0.65 s) for its menu: its category, how often you opened it, its
  description, and **Open**, **Pin to Home** / **Unpin**, **Hide** / **Unhide**, **Cancel**. A tap
  above the menu or a swipe closes it. New pins go last.
- **Hide** keeps an app out of All, the category tabs, search, Home's rows and "Try something new"
  (and unpins it). Settings › Hidden apps lists them; press and hold one there to unhide it.
- Front light: − and + step by 10%; tap along the bar to jump to off, 25, 50, 75 or 100%.
- The power button goes back to the Kobo's own home screen.

## Settings

| Setting | Choices |
|---|---|
| Theme | Claude, Ocean, Forest, Ink (black and white), Night, Auto (Night from 8 PM to 7 AM) |
| App layout | Cards (2 × 6), Grid (4 × 5), List (11 rows), Compact (3 × 10, names only; a dot marks a new app) |
| Sort apps | A to Z, Most used first |
| Start on | Home, All apps, Last place |
| Clock | 24-hour, 12-hour |
| App descriptions | Show, Hide |
| Hidden apps | Show the hidden apps (to unhide them) |
| Back to the Kobo home after | 5, 10, 30 minutes, 1 hour without a tap |
| Home shows | Gauges, Light, Pinned, Playing, Recent, New, Try (each on or off) |

## Files

All next to `apps.txt` in `/mnt/onboard/.adds/kobotools/`, written atomically (a power cut never
leaves half a file):

| File | What it holds |
|---|---|
| `home.conf` | settings, one `key=value` per line |
| `favorites.txt` | pinned apps, in order |
| `recent.txt` | recently opened apps, newest first |
| `usage.txt` | how often each app was opened (`name count`) |
| `opened.txt` | apps opened at least once (for the "New" tags) |
| `hidden.txt` | hidden apps, one name per line |

Delete any of them to reset that part.

## E-ink

Taps, keys and the minute clock use fast partial refreshes; every 8th redraw, a theme change and
the Auto theme's switch at 8 PM and 7 AM do a full flashing refresh to clear ghosting.

## Building and testing

```sh
# ARM binary for the Kobo (static, needs only the Debian/Ubuntu armhf cross compiler)
CROSS_TC=arm-linux-gnueabihf KT_LDFLAGS=-static launcher/native/build.sh
cp launcher/native/out/kt-home launcher/bin/kt-home

# unit tests and a random-tap fuzz run under AddressSanitizer + UBSan (KT_FUZZ=40000 for a long run)
launcher/native/test.sh

# the ARM binary's self-test under qemu, with each screen's cold and warm render time
cd launcher && KT_SELFTEST=1 KT_TIMING=1 qemu-arm-static native/out/kt-home ../apps.txt ../apps NotoSans-Regular.ttf NotoSans-Bold.ttf; cd ..

# PNG previews of any screen (see launcher/native/host.c for the KT_* knobs; KT_MENU=<app> shows its menu)
KT_MODE=settings launcher/native/out/kt-home-host apps.txt NotoSans-Regular.ttf NotoSans-Bold.ttf /tmp/shot

# everything: launcher, app logic tests, scripted UI tests, every app under ktmock
tools/test-all.sh
```
