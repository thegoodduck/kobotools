# Changelog

Work on branch `claude/ultimate-os` ("kobotools OS" push, Dec 29–30 2026). Each round says what
was tested here (PC: x86 build + unit tests, ARM build under qemu) and what still needs a real Kobo.

## Round 1 — kt-home 2: a real home screen (Dec 29)
- **Home dashboard**: big clock with date and greeting, battery / memory / storage / CPU gauges
  (CPU % and temperature), front-light − / + slider, Pinned apps, Continue playing, Recent and
  New apps rows. Tapping a gauge opens the System Monitor app when installed.
- **Status bar** on every screen: clock, date, RAM %, SoC temperature, Wi-Fi signal, battery %
  with a charging bolt. Refreshes itself every minute (partial refresh of the bar and the clock card).
- **Pin apps**: press and hold any tile (about 0.65 s) to pin or unpin it; pins live in
  `favorites.txt` next to apps.txt.
- **Search**: magnifier button opens an on-screen keyboard; results update as you type
  (ranked: name starts with it > a word starts with it > anywhere in name > description), with
  only the results area redrawn per key.
- **Settings** (gear button), saved in `home.conf`: 5 themes (Claude, Ocean, Forest, Ink = pure
  black and white, Night = dark), 3 app layouts (Cards 2×6, Grid 4×5 icons, List 11 rows), start on
  Home / All apps / last place, 24- or 12-hour clock, show / hide descriptions, back-to-Kobo idle
  time (5 / 10 / 30 / 60 min).
- **App icons**: every app gets a monogram tile in its category colour, with a star when pinned
  and a green dot when a game is in progress. All icons (search, gear, power, battery, Wi-Fi,
  star, bolt) are drawn, since NotoSans has no symbol glyphs.
- **Faster**: glyph + kerning cache (a full screen renders in ~4 ms warm on the PC vs ~20 ms),
  one directory listing for installed plugins and saved games instead of ~2400 stat/open calls,
  favourites / settings / recent written atomically (tmp + rename).
- **E-ink care**: a flashing full refresh every 8 redraws and on theme changes, partial refreshes
  for taps, keys and the minute clock.
- **Tests**: `launcher/native/test.sh` — 11,000 checks under AddressSanitizer + UBSan (every
  screen × theme × layout × two screen sizes: hit targets on screen and reachable; search ranking
  and keyboard; pins; settings round trip; light steps; paging and A–Z in every layout).
  ARM build passes `KT_SELFTEST` under qemu (draws every screen).
- **Not tested on a Kobo yet**: touch long-press timing, sysfs paths for battery / front light /
  temperature on the Clara Colour (front-light writes go to the first `/sys/class/backlight/*`
  with a `max_brightness`), real refresh speed.
