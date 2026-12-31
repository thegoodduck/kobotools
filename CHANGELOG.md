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
- **Faster**: glyph + kerning cache (measured on the PC: a full app page renders in ~3 ms once the cache is warm, vs ~12 ms for the old launcher, which drew less),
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

## Round 2 — System Monitor and an app test runner (Dec 29)
- **New app: System Monitor** (Tools): live CPU % with per-core bars and a history graph, memory
  (used / cache / free bar + graph), battery (%, charging state, voltage, current, temperature,
  health, time-left estimate from the last hour, kept between runs), storage for the books
  partition and the system, Wi-Fi (state, signal, IP, up/down speed), uptime, load and SoC
  temperatures. Second page: top processes by CPU since the last update, then memory. Update
  every 2 / 5 / 10 s, pause, swipe between pages. Read-only: it never changes anything on the
  device. The launcher's Home gauges open it.
- **Headless app runner `tools/ktmock`**: KOReader's desktop emulator can't be downloaded in the
  build sandbox, so this runs apps under plain LuaJIT with a stand-in for KOReader's widgets,
  dialogs, settings and (offline) network. It opens each app, taps buttons / the board / swipes at
  random 40 times, fires timers, and fails on Lua errors or hangs. **All 797 launcher apps pass**
  (YouTube and Fractal are skipped: they draw through native code).
- **Fixed — Ten Pairs freeze**: "Add numbers" doubled the board each press with no limit; about
  ten presses built a board of thousands of cells that took minutes to draw. Capped at 63 rows,
  with a message to cross out pairs first.
- **Hardened — Bike Gearing**: a damaged saved setting no longer breaks drawing.
- `ktsysmon.lua` parsers have their own tests (`luajit apps/kt_sysmon.koplugin/test.lua`, 26 checks:
  /proc/stat, meminfo, net/dev, df incl. wrapped lines, process names with parentheses, Wi-Fi
  quality, battery time estimate).
- **Not tested on a Kobo yet**: the exact sysfs names for battery voltage/current on the Clara
  Colour, `ip` and `df` output from its busybox (both parsed defensively), drawing speed.

## Round 3 — Bastion, a tower defense game, and scripted UI tests (Dec 29)
- **New game: Bastion** (Games): turn-based tower defense made for e-ink. A new winding road
  every game; build Archer, Frost (slows), Cannon (splash) and Storm (chain lightning) towers on
  the grass, upgrade them to level 3 or sell them. Grunts, fast Runners, armoured Brutes and a
  Warlord every 5th wave. Play turn by turn (Step) or a whole wave at once (Finish wave, one
  screen refresh). Interest on gold, a best-wave record, game saved when you leave. 20 waves to
  win, then endless.
- Rules engine `ktbastion.lua` with 31,779 checks (300 random roads all valid, building /
  upgrading / selling, waves, slowing, splash, armour, and a full simulated game: a simple
  strategy reaches about wave 15 of 20, so it can be won but needs planning).
- **ktmock scripted UI tests**: `KT_MOCK_SCRIPT=uitest.lua` drives an app through its real
  dialogs (Bastion's test builds towers, plays waves and upgrades through the screens).
- **`tools/test-all.sh`** runs everything: launcher unit tests, app logic tests, scripted UI
  tests and all 798 apps under ktmock. Current result: all pass.

## Round 4 — Delve, a card-battle dungeon run (Dec 29)
- **New game: Delve** (Games): an original deck-building dungeon run made for e-ink (nothing
  moves until you tap). 12 floors; after each one you choose between two rooms: Fight, Elite,
  Camp (heal or +max HP) or Shrine (remove a card, buy one for gold, or take gold). Floor 12 is
  the Ash Hydra. 17 cards (attacks, block, poison, hex, strength, chain draws, burn-up cards),
  7 enemies that always show what they will do next turn. Tap an enemy to target it, tap a card
  to play it. Run saved when you leave; record of deepest floor and wins.
- Rules engine `ktdelve.lua` with 39,473 checks: damage / block / strength / hex / poison maths,
  enemy turns, card conservation every step of 300 simulated runs. Balance: a simple bot beats
  the boss in about 8% of runs, so it is winnable but needs real choices.
- Scripted UI test plays whole runs through the screens (rooms, fights, rewards, camps, shrines).

## Round 5 — every app opens faster (Dec 29)
- KOReader reads **every** plugin's main.lua each time any app opens. 75 apps (many of the big
  classic games: Chess, Klondike, FreeCell, Sudoku, Hex, 2048, Mines, …) kept all their code
  in main.lua because the old splitter refused files with helper code above the app.
- New `tools/stubify-deep.py` splits those too, but only when the file's top level is free of
  load-time side effects (no globals, KOReader calls, files, timers; loops that only fill local
  tables are allowed). **70 apps converted: 1.25 MB less Lua parsed at each app start** (2.64 → 1.40 MB).
  Measured on the PC: parsing all plugins went from 69 ms to 36 ms; the Kobo's CPU is much
  slower, so the saving there should be several times larger (not measured on the device).
- Each converted file differs from the original in exactly two lines (checked for all 70); all
  of them pass ktmock again. Left alone: 24 apps that register several things or do work when
  loaded (YouTube, Chromium, Weather, …) and 7 with unusual layouts.

## Round 6 — see the speed-up on the Kobo (Dec 29)
- **System Monitor → Launches page**: the last 20 app openings (tap in the launcher until the app
  is on screen), as bars split into "KOReader starting and loading apps" and the rest, with the
  average. kobotools already recorded these times; now they are easy to compare before and after
  an update. Swipe left / right cycles Overview → Processes → Launches.

## Stopped (Dec 29, 02:45 UTC)
Rounds stopped early because this week's credit couldn't be checked (Viktor asked to stop if it
might be running low). Everything above is pushed to `claude/ultimate-os`; nothing is on master.
Still to do on a real Kobo: touch long-press timing, battery / front-light / temperature sysfs
paths, and how fast it feels. Merging to master waits for Viktor's yes.

## Restarted (Dec 29, 9:37 AM Toronto)
The credit check was a false alarm (Viktor asked to restart), so rounds go on until Wed Dec 30, 4 PM.

## Round 7 — choose what Home shows, low-battery warning (Dec 29)
- **Settings → "Home shows"**: six on/off buttons (Gauges, Light, Pinned, Playing, Recent, New).
  Saved in `home.conf` as `home=gauges,light,pinned,continue,recent,new` (or `home=none`). Hidden
  sections free room, so more rows of apps fit.
- **Low battery**: at 15% or less and not charging, Home shows a red "Battery low" banner under the
  clock (the status-bar battery was already red).
- Tests: launcher checks 11,000 → 11,738 (every one of the 64 Home combinations, with and without
  the banner: right sections shown, every button on screen; settings parse / save round trip).
  ARM build passes its qemu self-test; all 799 apps still pass under ktmock.

## Round 8 — 13 more apps split for faster starts (Dec 29)
- `tools/stubify-deep.py` now also understands the shared-helper registration
  (`H.register("<name>", function(on_close) ... end)`), which converted 13 more apps: arXiv,
  Dictionary, Gemini, GitHub, Hacker News, ISS Tracker, Lobsters, Mastodon, On This Day, Quakes,
  System Info, Weather, Wikipedia. Each `app.lua` differs from the old `main.lua` in exactly 3 lines.
- All main.lua files KOReader parses at each start: 1.40 MB → 1.11 MB; parsing them on the PC
  went from 31 ms to 21 ms (the Kobo's CPU is several times slower, so expect a bigger gap there).
- Tests: the 13 apps open and get tapped under ktmock with 0 errors; all 799 apps still pass.

## Round 9 — Outpost, a colony survival game (Dec 29)
- **Outpost** (Games): keep a colony on a dusty planet alive for 40 sols, and end with 12 or more
  colonists for a thriving colony. Every colonist breathes, drinks and eats each sol; build on a
  4 × 4 grid of lots with metal: solar arrays, habitats, oxygenators, ice drills, greenhouses, mines,
  labs and lounges. Buildings need power and a free worker; life support is served first.
- The top shows each stock and how much it will change at the end of the sol, so you can plan
  before tapping **Next sol**. Every building says whether it is working or why not (no worker,
  not enough power, broken, switched off).
- Dust storms (solar drops for 3 sols), meteors (repair for 2 metal), meteorites, births, and a
  supply ship every 10 sols that brings newcomers if you have room and good morale. Five research
  upgrades bought with science from labs. The colony is saved when you leave; best score kept.
- Tests: `apps/kt_outpost.koplugin/test.lua` (22,731 checks: power, workers, priority, storms,
  repairs, research, shortages, saves are plain data, same seed = same game; over 300 games a simple
  planner thrives in about 3 of 10 while building at random never does) and a scripted UI test
  (build through the lot dialog, switch a building off, play 45 sols, open research, log, rules).

## Round 10 — a longer crash hunt across all apps (Dec 29)
- ktmock takes `KT_MOCK_SEED` for a different sequence of random taps. Five soaks over all 800
  apps (150–250 taps each, about 750,000 taps in all) found two crashes, now fixed:
  - **Hex, Checkers, Mancala**: crashed on the first move (Hex), on a capture (Checkers) or on
    undo history (Mancala) wherever LuaJIT lacks `table.unpack` (it is a Lua 5.2 name; plain LuaJIT
    only has `unpack`). They now use whichever exists. KOReader's LuaJIT may well have it, so this
    may only have mattered off the Kobo, but it can't hurt there.
  - **Times Tables**: answering a quiz after switching back to Explore while the answer box was
    open crashed. It now ignores that answer.
- After the fixes: those four apps pass 5 more seeds × 200–250 taps; all 800 apps pass.

## Round 11 — sort apps by how often you open them (Dec 29)
- **Settings → Sort apps**: "A to Z" (as before) or "Most used first", for All and every category
  tab (apps you never opened follow, A to Z). The launcher counts each opening in `usage.txt`
  next to apps.txt (one "name count" line per app, written atomically).
- Tests: launcher checks 11,738 → 11,926 (usage file parsing and saving, never overflowing its
  buffer, sort order in All and in a category, back to A to Z); the Settings screen checked at both
  screen sizes. ARM build passes its qemu self-test.

## Round 12 — 7 more big apps split (Dec 29)
- `tools/stubify-deep.py` now follows long strings of any level (`[==[ ... ]==]`, also when opened
  inside a function), tables written over many lines, bare `require(...)` lines, calls to local
  helpers that only fill local tables, and registrations with extra arguments
  (`function(on_close, start_url)`). That converted Lite Web, Reddit (Snoo), Word of the Day,
  Periodic Table, Anagram, Recipe Scaler and Sokoban.
- All main.lua files KOReader parses at each start: 1.11 MB → 0.88 MB (2.64 MB before round 5);
  parsing them on the PC: 21 ms → 20 ms (31 ms → 20 ms over rounds 8 and 12, measured the same way; most of what's
  left is the per-file cost of 800 small stubs).
- Tests: the 7 apps pass 3 seeds × 150 random taps under ktmock; all 800 apps pass.

## Merged to master (Dec 29, 1:36 PM Toronto)
Viktor said merge: rounds 1–12 went to master (merge commit 423e5fb). Work goes on on
`claude/ultimate-os`; newer rounds wait for another yes.

## Round 13 — two more crash hunts, RSS and Random start faster (Dec 29)
- Two more soaks over all 800 apps (seeds 6 and 7, 200 random taps each): no crashes.
- `tools/stubify-deep.py` has a short list of top-level lines that are safe to run when the app
  opens rather than at every KOReader start, which converted the last two big candidates: RSS
  Reader (`_G.KT_RSS_PARSE`, used only by the RSS app) and Random Tools (it opened /dev/urandom and
  reseeded Lua's random numbers at every KOReader start; now it does both when you open it).
- All main.lua files: 0.88 MB → 0.83 MB; parsing them on the PC: about 14.3 ms → 12.9 ms
  (three runs each, on a quieter machine than the earlier rounds' figures).
- Tests: RSS and Random pass 3 seeds × 150 random taps under ktmock.

## Round 14 — Vanguard, a turn-based tactics campaign (Dec 29)
- **Vanguard** (Games): lead a Knight, Archer, Mage and Cleric through 8 battles on 8 × 10 maps
  with forest (+1 defence, slow), water and rock, against goblins, wolves, slingers, brutes,
  shamans and finally the Warlord. Tap a hero, a light blue square to move, then a red-framed foe:
  a badge on every foe in reach shows the exact damage (or KO), since there are no dice. The
  archer can't shoot adjacent foes, the mage's blast splashes half onto neighbours, the cleric
  heals. Heroes level up every few kills; foes get tougher each battle. Undo move, Next hero,
  battle log; the campaign is saved when you leave.
- Foes plan their moves: heal a hurt ally (shamans), take a kill, prefer forest, focus the mage
  and cleric; with nothing in reach they walk around water and rock toward the nearest hero.
- Tests: `test.lua` (9,267 checks: movement and costs, passing allies, ranges, forest defence,
  splash, heals, levels, walking around obstacles, no two units on a square, nothing off the map,
  same seed = same battle, saves are plain data; a simple bot wins about 1 campaign in 11 and
  reaches battle 6 on average) and a scripted UI test (40 turns of moves, taps, Wait, Undo,
  End turn, the between-battle panel, log and rules), plus 3 seeds × 300 random taps.
- Outpost and Vanguard now take their random numbers from the high bits of their generator (the
  low bits repeat every few draws, which made Vanguard's maps patchy). Outpost's simple planner
  now thrives in about 4 games of 10.

## Round 15 — launcher polish: Auto theme, light presets, pins keep their order (Dec 29)
- **Theme → Auto**: your chosen theme by day and the Night theme from 8 PM to 7 AM. At the
  switch the launcher does one full flashing refresh; tapping any other theme turns Auto off.
  Saved as `night_auto=1` in home.conf.
- **Front light**: tap along the light bar on Home to jump straight to off, 25, 50, 75 or 100%
  (small ticks mark the spots); − and + still step by 10%.
- **Pinned apps keep their order**: Home's Pinned row and the Pinned view follow the order in
  favorites.txt, and a new pin goes last (before, they were sorted A to Z).
- Tests: launcher checks 11,926 → 12,209 (Auto theme at 6 AM, 7 AM, 9 PM and without a clock;
  light zones; pin order after pinning, unpinning and pinning again). ARM build passes its qemu
  self-test.

## Round 16 — System Monitor: Storage page (Dec 29)
- **Storage** page in System Monitor: free space on the books partition and the system, the
  biggest folders on the Kobo (hidden ones too, like .adds and .kobotools) and, separately, which
  kobotools apps keep the most data (caches, saves, downloads), as bars with sizes. It measures
  when you open the page (du can take a few seconds on a big library), never in the background;
  tap Storage again to measure again. Swipe sideways cycles all four pages.
- The buttons are now two rows: the four pages, then Pause / Resume and "Every 2 s" (interval).
- Tests: du parsing and path quoting (29 checks in `test.lua`), a new scripted UI test (every
  page, the measurement, pause, interval), and 3 seeds × 150 random taps under ktmock;
  `KT_ONBOARD=<folder>` points the page at another folder for testing.

## Round 17 — reopen and broken-save tests for every app (Dec 29)
- `KT_REOPEN=1 tools/ktmock/run-all.sh` opens each app, taps around, closes it, then opens it again
  on the same data with another tap sequence, so saved games, settings and caches written by the
  first run are read back. All 801 apps pass (80 taps per run); 89 of them had a game in progress
  saved and restored it, and 447 settings files were written and read again.
- Broken saves: the 89 saved games were then replaced with a save of the wrong shape and each app
  opened again: none crashed.
- No app needed a fix this round; the test is in the tools for future changes.

## Round 18 — Hamlet, a village-building puzzle with a daily challenge (Dec 29)
- **Hamlet** (Games): fill a 6 × 6 village with 36 buildings, choosing one of two offered each
  turn (the other stays on offer). Houses like parks and wells and hate mills, shops want houses
  but not other shops, parks score double in groups of three, mills belong on the edge, wells
  want space, towers count the kinds of building in their row and column.
- While a building is chosen, every empty square shows what placing it there would add or cost,
  so each move is a small puzzle. Tap a placed building to see its points and why.
- **Daily village**: the same tiles for everyone on the same date, with today's best kept for
  30 days; or New for a random village. Undo takes back the last building. Saved when you leave.
- Tests: `test.lua` (144 checks: every scoring rule, park groups, the offer, gain = actual score
  change, 36 placements always fill the board, same date = same village; a greedy player averages
  87 points against 45 placing at random), a scripted UI test that fills the board through taps,
  3 seeds × 250 random taps, and the reopen test.

## Round 19 — "Try something new today" on Home (Dec 29)
- With 800+ apps, most never get opened. Home now ends with **Try something new today**: five
  apps you have never opened (not launched, not recent, not pinned, no saved game), a fresh set
  each day and the same set all day. It shows whenever there's room below the other sections.
- Settings → Home shows has a seventh button, **Try**, to turn it off (saved as `try=0`, so
  layouts saved before this round keep it on).
- Tests: launcher checks 12,209 → 12,757 (picks distinct and never opened, same day = same picks,
  next day = others, shown when there's room, all five when other sections are hidden, off
  switch); ARM build passes its qemu self-test.

## Round 20 — the launcher under a random-tap fuzz test (Dec 29)
- `launcher/native/test.sh` now ends with a fuzz run: random taps, long presses and page turns at
  random points of the screen, on both screen sizes, with the theme, layout, Home sections, sort
  order, Auto theme, battery, clock and front light changed every thousand steps. After each step
  the state must be sane (screen, tab, page, search text and hit list all in range) and the next
  render clean under AddressSanitizer and UBSan.
- A long run of 40,000 steps (`KT_FUZZ=40000`, about 4 minutes) passed with no memory errors and
  no bad states, reaching app launches, the power button and every kind of button. The default
  run in test.sh is 4,000 steps (about 35 seconds for all 16,760 checks).

## Round 21 — Chess move generator checked with perft (Dec 29)
- New `apps/kt_chess.koplugin/test.lua` runs the Chess app's own engine code (taken straight from
  app.lua, so it tests what ships) and counts every legal move sequence from well-known positions
  ("perft"), the standard way to prove a chess move generator right: the start position to depth
  4 (197,281), "Kiwipete" to depth 3 (97,862, full of castling, pins and en passant) and
  "position 3" to depth 4 (43,238). All counts match.
- Also checked: castling through or out of check, losing castling rights when a rook is
  captured, an en passant capture that would expose the king, checkmate and stalemate, and that
  make / unmake restore every position exactly.
- The default run (part of tools/test-all.sh) takes the first depths in 0.02 s;
  `KT_PERFT_DEEP=1` runs the deepest counts in about 0.2 s. No bug found: the engine was right.

## Round 22 — rules checks for Sudoku, Checkers and Battleship (Dec 29)
- `tools/lib/engine.lua` loads the rules part of an app (between its `-- ENGINE START` and
  `-- ENGINE END` lines) into plain LuaJIT, so tests check the code that ships.
- **Sudoku**: 24 generated puzzles (Easy, Medium, Hard): every solution is a valid sudoku, every
  clue agrees with it, every puzzle has exactly one solution, and all 24 met their level's
  solving-technique target.
- **Checkers**: move counts from the opening match the published English draughts perft numbers
  to depth 5 (7,361; depth 6, 36,768, with `KT_PERFT_DEEP=1`); captures are mandatory, double
  jumps take both pieces, men are crowned on the far row, make / unmake restore the board.
- **Battleship**: 500 random fleets are all legal (right sizes, straight, no overlaps); in 300
  games the computer never shoots a square twice and always sinks the fleet, in 50.5 shots on
  average (worst 66 of 100).
- No bugs found in these engines; the checks now run in tools/test-all.sh.

## Round 23 — search forgives typos and takes several words (Dec 29)
- **Typos**: when you type 4 letters or more, an app whose name has a word within one typo of
  what you typed (two typos from 7 letters) is found too, listed after the exact matches:
  "minesweper" finds Minesweeper, "sudoko" Sudoku, "wether" Weather, "battelship" Battleship. A
  swap of two letters counts as one typo, and a word you're still typing counts too.
- **Several words**: "card patience" finds the apps that mention both words anywhere in the name,
  description or category, not only the exact phrase.
- Fixed a test that kept a pointer to a button from before a redraw (the test, not the launcher).
- Tests: launcher checks 16,760 → 16,767 (typos found in the top 5, nonsense finds nothing,
  exact name still first, every two-word result has both words) plus the fuzz run; ARM build passes
  its qemu self-test.

## Round 24 — daily runs in Delve and Vanguard (Dec 29)
- **Delve → Daily** and **Vanguard → Daily**: the same dungeon (or the same maps and foes) for
  everyone on the same date, like Hamlet's daily village. Today's best (deepest floor, or battles
  won) shows on the end screen. Normal runs are unchanged.
- Tests: both scripted UI tests now start a daily run through its button and confirm box and play
  on; 3 seeds × 200 random taps each.

## Round 25 — Minesweeper boards that never need a guess (Dec 29)
- **Minesweeper** now deals boards that can be cleared from your first tap by logic alone, the way
  a careful player reasons (a number whose mines are all found clears the rest, a number with
  exactly as many hidden squares as missing mines flags them, and the same on the difference
  between two overlapping numbers). No more 50/50 guesses at the end. If no such board turns up
  within 0.4 s (unlikely), you get an ordinary one; the status line says "no guessing needed"
  when the board is one, and remembers it across a saved game.
- Tests: new `apps/kt_mines.koplugin/test.lua` (607 checks): 40 boards per level, all with the
  right number of mines, a safe first tap and safe neighbours, all 120 no-guess and confirmed
  by the solver, each built in under 0.45 s (about 1 ms each on the PC), opening every safe square
  wins; the solver refuses a board that needs a guess. Random taps and the reopen test pass.

## Round 26 — a guide to the launcher (Dec 29)
- New `docs/launcher.md`: every screen, touch gesture and setting, the files the launcher keeps
  (and how to reset each), how e-ink refreshes are chosen, and how to build, test and preview it.
  The README points to it and to this changelog.

## Round 27 — fuzzing the launcher's files finds a real bug (Dec 29)
- **Fixed: Home lost its Recent and New rows after a restart.** The settings reader kept at most
  31 characters of each value, and with every Home section on, the saved line
  `home=gauges,light,pinned,continue,recent,new` is 39, so the last two sections were cut off
  when the launcher next started (after any change in Settings). It now reads up to 127. This bug
  came with round 7 and is on master too.
- New test: 3,000 home.conf and usage.txt files full of junk (random bytes, half lines, huge
  numbers, repeated keys) are read: settings always stay in range, save and load back unchanged,
  and usage counts never go negative. Plus a check that every Home section survives a save and load.
- Launcher checks: 19,769; ARM build passes its qemu self-test.

## Round 28 — end-of-game summaries in Outpost and Hamlet (Dec 29)
- **Outpost**: the end screen now draws your colonists sol by sol as bars, with the
  12-to-thrive line, so you can see where the colony grew or shrank.
- **Hamlet**: the final score is broken down by building, for example "12 houses +19 · 6 parks +10".
- Tests: Hamlet's breakdown always adds up to the score and counts all 36 buildings (20 villages);
  both apps' scripted UI tests reach their end screens; 2 seeds × 300 random taps each.

## Round 29 — tests for the Updates app's safety rules (Dec 29)
- **Updates** decides which files the PC may write on the Kobo. Its path rules now have their own test
  (apps/kt_update.koplugin/test.lua, 1,694 checks): 8 allowed shapes, 26 refused ones (`..` escapes,
  other KOReader plugins, spaces, shell characters, newlines, absolute paths, look-alike names),
  20,000 random junk paths, every one of the repo's app files, and the rule that main.lua files
  install last. All pass; no code behaviour changed (the rules just moved into a testable block).

## Round 30 — Reversi started off-centre; fixed and tested (Dec 29)
- **Bug fix, Reversi**: the four starting discs sat one column left of the centre (c4–d5 instead of
  d4–e5), so every game began lopsided, with more room on the right. They now start on the true centre.
- New rules test (apps/kt_reversi.koplugin/test.lua): start position, the 4 standard opening moves,
  and perft counts against the published Othello numbers (4, 12, 56, 244, 1,396, 8,200, 55,092,
  and 390,216 at depth 8 with KT_PERFT_DEEP=1), all matching. The old start fails 8 of these checks.
  The AI search also leaves the board unchanged. 3 seeds × 400 random taps: no errors.

## Merged to master (Dec 29, 7:37 PM Toronto)
- Rounds 13–30 merged into master on Viktor's word (merge commit 1a1c208, no conflicts). The Updates app now gets them from master.

## Round 31 — five helpers at once (Dec 29–30)
Five helpers worked in parallel on separate parts; their branches were merged into claude/ultimate-os.

- **Launcher (kt-home)**: press and hold an app for a menu (Open, Pin to Home / Unpin, Hide / Unhide,
  Cancel) with its icon, category, times opened and full description. Hidden apps leave All, tabs,
  search, Home and "Try something new"; Settings has a Hidden apps list to bring them back.
  New Compact layout: 30 apps a page (3 × 10), so 804 apps fit on 27 pages instead of 67.
  Home draws its star and bolt shapes faster (about half the instructions, pixel-identical).
  Note: press and hold no longer pins straight away; Pin is in the menu.
  Tests: 19,940 checks plus a 40,000-step fuzz (60,884 checks), 0 failed; ARM build + qemu selftest ok.
- **Prowl** (new game): a turn-based stealth puzzle. Slip past lantern-carrying guards, take every gem,
  reach the door. 24 heists that unlock in order plus a daily heist, stars against a solver-computed par,
  Undo, Hint and How to play. Tests: 11,094 checks; a solver wins all 2,000 generated heists at par.
- **Rules bugs fixed in classic games** (found by new rules tests for 19 games):
  - Spider: a King-to-Ace run cleared even with a face-down King under it; now all 13 cards must be face up.
  - Go 9×9: snapback was wrongly refused as ko; a pass now lifts the ko ban; pass + computer pass ends the game.
  - Backgammon: you must now play both dice when you can, or the larger one if only one fits.
  - Yahtzee: extra Yahtzees now earn the 100-point bonus, with the official Joker rule.
  - Peg Solitaire: the European board could never be won from its old start; it now starts with (2,4) empty.
  - Nonogram: 5 puzzles had more than one solution; all 30 now have exactly one.
  - No bugs in Connect 4 (perft 1–9 matches), 2048, Klondike, FreeCell (Microsoft deals #1, #617 match),
    Gomoku, Mastermind, Slide Puzzle, Lights Out, Mancala, Nim, Tic-Tac-Toe, Hex, Dots and Boxes.
- **System Monitor**: History page (CPU, memory, Wi-Fi for the last hour; battery for 6 hours, kept between
  runs), processes sortable by CPU or memory with a details view, battery drain rate and time left, CPU MHz,
  battery wear when reported, and fewer full-screen flashes (one every 2 minutes). Tests: 83 checks (was 29).
- **Damaged saves**: 18 apps (Battleship, Checkers, Memory, Timer, Units, Word Search, Checklists, Budget,
  Pyramid, Golf, TriPeaks, Resistor, Takuzu, Futoshiki, Cruel, Spite and Malice, Dice Climb, Kakuro) no longer
  fail to open on a damaged saved file; Checklists and Budget keep every readable entry. Kakuro's generator
  can no longer loop forever. About 45 more apps still fail on deliberately damaged saves (listed in the notes).
- Nothing in this round was tested on a real Kobo.

## Round 32 — five more helpers (Dec 30)
- **Damaged saves, 95 more apps**: a saved file that was cut short, lost fields or had wrong types no
  longer locks these apps with an error (games, solitaires, puzzles, duel games, and everyday apps such as
  Baby Log, Net Worth, Pet Care, Routines, Home Upkeep, Recipe Cost, Pocket Pet, Grapher, Tournament
  Bracket). A damaged saved game is replaced by a new one; what the user typed is repaired in place,
  keeping every readable entry. Tests: every app × seeds 11, 42, 99 × 400 taps, then each of 3 kinds of
  damage and reopen: 0 errors (over 1,100 runs); good saves still resume unchanged.
- **Lumen** (new game): a duel of lamps against the computer on a 7×7 board with rocks. Lamps light their
  row and column, the side shining more lamps on a square owns it, and a rival lamp caught between two of
  yours turns. Three levels, Hint, Undo, records. Tests: 55 checks plus 1,500 random games and level matches.
- **Numbers Round**: Declare finds the best answer about 140× faster (3.3 ms average instead of 470 ms;
  the old worst case was 15 s), same answers on 3,000 compared rounds. Shown solutions now bracket a
  divisor that is itself a product or quotient (one was being shown in a way that read as another number).
- **Kakuro**: New makes a puzzle in tens of milliseconds instead of 1.2 s, and every puzzle now has exactly
  one solution and can be solved by logic alone (the old generator rarely managed a unique one).
- **Prowl**: heists are made about twice as fast (worst case 104 ms → about 40 ms), the same heists as before.
- Full test run: 804 apps pass under ktmock, all test files pass. Nothing tested on a real Kobo.

## Round 33 — ten helpers at once (Dec 30)
**Bugs fixed that players would have seen**
- **Yukon, Scorpion**: a win was counted again on every later tap (12 wins for one game in a test). Yukon's
  Auto could leave a card picked after sending it home, and the next tap crashed the app.
- **Pyramid**: "Pyramid cleared!" could appear with cards still on it (waste Kings and pairs were counted).
- **Accordion**: the last 4 cards of the deal were not drawn (48 of 52 on screen).
- **TriPeaks**: the stock and waste hung into the button row. **Yukon, La Belle Lucie**: long columns and fans
  ran off the board. **La Belle Lucie**: a merci tap beside a fan used up the merci for nothing.
- **Spite and Malice**: a turn could get stuck with an empty hand and nothing to draw.
- **Forty Thieves**: "Too many cards to move at once" was overwritten before you could read it.
- **Senet**: a pawn already borne off made a false wall with pawns on 29 and 30, blocking legal exits.
- **Ataxx**: a game could go on forever (now the usual 50-move draw). **Capture Five**: draws were called with
  free points left on the board.
- **Star Battle, Light Up, Futoshiki, Kakurasu, Bimaru, Slitherlink**: most generated puzzles had more than
  one answer (for example none of 300 Star Battle puzzles from 8×8 up were unique); every puzzle now has
  exactly one. **Takuzu**: most answers repeated a row or column.
- **Bills**: due days 29–31 silently became the 28th, "due today" read "due in 1d", and overdue bills showed
  next month's date. **Birthdays**: a Feb 29 birthday showed an age one year too high on Mar 1.
  **Habits**: streaks broke at daylight-saving changes in some time zones. **Calculator**: keys like π then e
  gave errors, and Ans after a number was glued on as digits (2, Ans=5 gave 25). **Expenses**: 0.004 was saved
  as $0.00 and totals now add in cents. **Year Progress**: off by up to 4% on DST days, "1 days left".
  **Medication Log**: renaming a medicine reset today's doses (inviting a second dose). **Day Planner**: hour
  rows were 60 px, now 120 px. **Sticky Notes**: deleting the last note left an empty page.
- **Random numbers** in Bastion, Delve, Hamlet, Outpost, Vanguard, Lander and 8 art apps lost precision, so
  almost every seed fell into one 10,466-step cycle and neighbouring days repeated patterns; now exact.
  Daily runs are still the same for everyone on a date, but differ from before. **Word Guess**: the daily
  word list no longer repeats after 62 days (each word once per 397-day round).
**Shared kit**: a damaged saved file no longer crashes any of the 46 two-player duel games, the 121 apps that
resume a game, or the 18 record-list apps (bad mode or level falls back to defaults; a failed restore goes
back to a fresh game).
**New**
- **Leadlight** (new game): solitaire stained glass from dice: draft a colour and a row or column each
  round, fill panels to their rule (one colour, all different, exact sum) in 18 rounds. Daily window, ribbons,
  Hint, Undo.
- **Launcher**: your own named Groups of apps (up to 8), each a row on Home (press and hold an app, Groups…).
  A Text size setting (Normal / Large) for bigger names and tiles. Search matches initials ("gol" finds Game
  of Life) and puts the apps you open most first among equal matches.
- **Tests**: new rules tests for 59 more games (Shogi, Xiangqi, Makruk perft all match published counts;
  Amazons 2,176 first moves; Ataxx perft matches) and 7 everyday apps. ktmock now taps the real board, keeps
  timers, and has an opt-in moving clock.
Nothing in this round was tested on a real Kobo.

## Round 34 — five helpers (Dec 30)
**Bugs fixed that players would have seen**
- **Masyu**: when making a puzzle took long (more often on the slower Kobo), it handed out puzzles with 2 or
  more loops, and Hint would then call a valid loop "wrong". Every puzzle now has exactly one loop, and 8×8
  is made in about 0.15 s instead of 2.3 s. **Train Tracks**: two generator slips fixed.
- **Yukon, Scorpion, Beleaguered Castle, TriPeaks, Canfield**: Undo after a win now takes the win back, so a
  deal counts as won once. **Bisley**: long columns no longer run into the lower band.
- **Euchre, Spades, Kuromasu, Outpost**: a damaged saved game now gives a fresh game instead of errors.
- **Everyday apps**: Chore Rota repeated last week's chores at New Year (ISO week 53 → 1); Gratitude's
  streak read 0 every morning; Trip Itinerary sorted 10:00 before 9:00 and crashed on a text date;
  Subscriptions counted yearly ones as monthly (12× too high); Money Jars hid cents and drifted; Goals said
  "-3 days left"; Time Tracker stopped the timer on any Adjust and Reset didn't reset; Sleep Log read
  "23h30"/"11pm" as 0 h; Workout Log counted future workouts; Exam Countdown showed unreadable dates as TODAY;
  Book Log re-dated finished books; Car Log, Water, Reading Plan, Math Drill, Periodic Table (f-block labels,
  bohrium), Priority Matrix and Mood Tracker fixes too.
- **Decimal commas**: number fields in record apps (bills, fuel, weight, subscriptions…) and the 58
  calculator apps now read "12,50" as 12.5. Before, it was silently saved as 0. Unreadable numbers are
  refused with a message. The calculator apps no longer crash on a damaged inputs file.
- **Dates**: day numbers in the shared kit now use calendar arithmetic (they were a day off at UTC±12), and 19
  apps that draw dates use the kit's new date helper, so dates stay right from UTC−12 to UTC+14.
- **Tests**: puzzle-uniqueness tests with independent solvers for 12 more logic puzzles (all pass);
  scripted UI tests now close dialogs like a user would; 17 new everyday-app tests.
Nothing in this round was tested on a real Kobo.

## Round 35 — last round, five helpers (Dec 30)
- **No Wi-Fi prompt for offline work**: 25 puzzle and drawing apps (Creek, Moon or Sun, Tapa, Easy as ABC,
  Yin-Yang, Heyawake, Codeword, Numbrix, Country Road, Nurimisaki, Yajilin, Palisade, Killer Sudoku, Tracks,
  Shakashaka, Ulam spiral, LITS, Hidoku, Slant, Takuzu, Generative art, L-system, Tartan, Harmonograph,
  Colouring book) no longer go through KOReader's network check when making a puzzle or drawing, so they
  never ask to turn Wi-Fi on. Tests: 0 network calls in 100 mock runs (Creek made 7 before).
- **Decimal commas in 45 more apps**: money and measures typed as "12,50" are read as 12.5 (Lift Log, Debt
  Payoff, Price Book, Split Bills, Budget, Money Jars and 14 more); whole-number fields read "1,000" as 1000
  (25 apps). Unreadable text now gets a message naming the field instead of being ignored or saved as 0.
  21 new scripted UI tests, all failing on the old code.
- **Weight Log**: kg/lb setting and an optional height that shows BMI (its description promised BMI).
  **Subscriptions**: shows the next renewal on or after today (a March monthly renewal no longer reads March in
  December). **Daily Log**: Feb 29 memories show on Feb 28 in other years. **Plant Care**: an unreadable
  "last watered" date is flagged, not treated as today. **Goals**: pages of full-size rows, so every goal is
  reachable.
- **Real KOReader colours**: Expenses, Kanban, Ruler and Pipes used grey names KOReader doesn't have
  (COLOR_GRAY_C, COLOR_GRAY_8), which are nil on the Kobo; now real names (checked against koreader-base).
- **Rules**: Ninuki's first stone must go in the centre for a human too, as its rules say; Lines of Action
  passes when blocked instead of losing (standard rule); FreeCell's random deals skip #11982, the one
  unsolvable deal; 2048 allows one Undo after game over; Book Cover shapes stay on the cover.
- **Docs**: a new user guide, docs/guide.md (launcher, Updates, System Monitor, the 8 new games, what is
  tested), linked from the README.
Nothing in this round was tested on a real Kobo.

## Round 36 — video engines faster (Dec 30–31)
Goal from Viktor: make both YouTube video engines (Native = ktvdec, Chromium = screencast) as fast
as possible. Five helpers. Measured on the PC (x86) and with the ARM build under qemu, which only
gives rough relative numbers (qemu emulates NEON slowly). Nothing here was run on a Kobo yet.
- **Native engine, decoding** (`native/ktvdec/ktvdec.c`): H.264 frames that are never shown and not
  needed by others are skipped (shown frames stay byte-identical); a slow decoder still shows a
  picture every 0.5 s; jumps to the next keyframe when far behind; faster seeks; options `--tt`,
  `--fast 1|2` (opt-in, lower quality), `--noskip`, `--copt`, `--dump`. qemu CPU for 480p H.264,
  1 thread: 2.17 → 1.48 s.
- **Native engine, colour conversion** (new `ktv_conv.c`): own NEON scale + rotate + YUV→BGRX/RGBX/grey
  in one pass (C fallback gives the same bytes). Instructions per 1072x604 frame: colour 28.9M → 5.0M,
  grey 14.6M → 2.0M, rotated 64.4M → 9.9M. Under qemu it is still slower in wall time because qemu
  emulates NEON slowly, so the real Kobo speed needs `native/ktvdec/device-conv-bench.sh`. `--conv sws`
  brings back FFmpeg's swscale.
- **Native player** (`ktvideo.lua`): waits until the next picture is due instead of checking every
  millisecond (wake-ups per second while paused 990 → 50). New `apps/kt_video.koplugin/test.lua`.
- **Chromium engine** (`ktyt_eink.lua`, `ktyt_player.lua`): sharpening 1.5–3x faster, colour effects
  ~1.5x, Flow present 2–7x, tile diff 1.7–2.5x (same pictures); new Settings > "Frame requests
  (Chromium)" (classic / auto / 1 ahead / 2 ahead, default auto) asks Chromium for the next frame
  before the last one is drawn: 8.3 → 15.8 fps in Flow mode against a fake Chromium, A2 6.2 → 7.7.
- **Tests**: `apps/kt_youtube.koplugin/test.lua` 118 checks, `sctest/flow_test.lua` 856,
  `apps/kt_video.koplugin/test.lua` 45, `native/ktvdec/test-conv.sh` 107; all apps under ktmock 805
  passed, 0 failed. Device check: Settings > Frame requests classic vs auto vs 2 ahead, compare the
  Playback report's fps; run the two device bench scripts.

## Round 37 — getting the video to the Kobo faster (Dec 31)
Viktor asked what other people do on e-ink and for alternatives to downloading YouTube with yt-dlp
before playing. Four helpers, research notes with sources plus working code (off by default).
- **Research** (`research_notes/Kobo eink video quality and fps/other_projects.md`): PineNote,
  reMarkable, epdiy, Boox, Kindle/reMarkable mirroring tools, dithering studies. Ten ranked ideas;
  top ones: blue-noise dither with hwtcon's plain quantise mode for the colour fast modes, turn off
  the kernel's colour-filter pass in grey modes, DU before A2 on settled colour blocks, a per-update
  latency log. A PC simulation shows Floyd–Steinberg changes 2.5–18x more pixels per frame than
  ordered dither.
- **Stream addresses** (new `ktyt_streams.lua`, note `research_notes/YouTube stream sources/`): asking
  YouTube directly from Lua is refused by its bot check (measured Dec 18), so the fast paths are an
  address cache (addresses last about 6 h), yt-dlp on the PC, and download-ahead. The module reads
  YouTube's or yt-dlp's answer, picks the stream like the page does (same pick on 400 random lists)
  and keeps a cache (wired into the player in round 38). 178 checks.
- **PC transcoding + download-ahead**: cc-bridge `/api/yt/start|status|s/<sid>/v.mp4|a.m4a` uses the
  PC's own yt-dlp and ffmpeg to make the video exactly the player's size, H.264 Baseline, 10 fps, and
  serves it while it is being written. Under qemu ktvdec then needs 2.3x less CPU (1072x604 colour),
  2.4x (grey), 5.7x (536x302). New `ktyt_cache.lua` downloads the stream to
  `.kobotools/youtube/cache` in 4 MB pieces, up to 180 s ahead, resumes, keeps under 2 GB, and serves
  ktvdec from 127.0.0.1. A short hook in `S:natStart`; both off until switched on (keys
  `yt_pc_transcode`, `yt_cache = "ahead"`). Tests: `ktyt_cache_test.lua` 81, `tools/cc-bridge-yt-test.py`
  45, with a fake yt-dlp and local servers. PC setup: install yt-dlp and ffmpeg (see cc-bridge.py).
- **Panel-ready video** (prototype `tools/ktv-prerender.py`, `native/ktvdec/ktv_raw.c`): the PC dithers
  and diffs the frames ahead of time and the Kobo only unpacks them: 0.84M instructions per
  black-and-white frame vs 19.2M for ktvdec. Files are bigger (4–14 MB/min B&W), and the panel, not
  the CPU, limits fps, so the verdict is an optional B&W/offline mode, not the default. 49 checks.
- `tools/test-all.sh` now also runs `apps/*/*_test.lua` and `apps/*/sctest/*_test.lua`.

## Round 38 — videos start without Chromium, e-ink experiments, a Kobo speed test (Dec 31)
Four helpers. Measured on the PC and under qemu; nothing here was run on a Kobo yet.
- **Fast start (Native engine)**: new Settings "Download ahead (Native)", "Download-ahead storage"
  (500 MB to 4 GB) and "PC transcode (Native)", all off by default. With PC transcode on and the PC
  bridge answering, the video plays from the PC and Chromium is never started. A video replayed within
  about 6 hours (same quality, codec, sound) starts at once from the stream addresses saved in
  `addr-cache.json`. Any failure goes back to Chromium at the same place. Bench against a fake
  Chromium (8 s start, 1.5 s lookup): play → first frame request 9.98 s before (Chromium cold),
  1.99 s (Chromium warm), under 1 ms with saved addresses, 9 ms with the PC bridge (plus the PC's
  yt-dlp time). Fixed: a PC transcode started mid-video lost its first seconds. 72 new checks
  (`sctest/faststart_test.lua`).
- **E-ink experiments** (`ktyt_eink.lua`, all off by default, same driver calls as before by default,
  57 checks in `einkx_test.lua`): Settings "Latency log" (real A2/DU/GLRC16 times per update in the
  Playback report, CSV in the app's data folder), "Colour dither (fast modes)" (software blue noise or
  Bayer + the panel's plain quantise mode: 2.1–4.2x fewer pixels flipped per frame than
  Floyd–Steinberg in a PC simulation, 1.2 ms per frame on the PC), "DU before A2", "One rectangle for
  full-screen motion". Found: Flow bridges settled blocks into fast rectangles, which makes extra
  flicker; fixed only with "DU before A2" on for now.
- **Native engine (ktvdec)**: exact-size pictures (PC transcode) convert with the chroma blend inside
  the colour loop (4.48M → 4.07M estimated cycles per 1072x604 frame, same bytes); new dithered grey
  formats `-f y8d|y8d16|y1` with hysteresis and `--curve` (ready for the mono modes, not used by
  kt_youtube yet); ktvdec now plays prerendered KTVR files through the same player. Grey decoding
  would need FFmpeg rebuilt with gray support (up to ~7–10 % of cycles; not done). `build-arm.sh`
  now also links `ktv_raw.c`. Tests: `test-conv.sh` 236, new `test-ktvdec.sh` 46, kt_video 55.
- **Kobo speed test** (`tools/device-speedtest.sh`, `tools/speedtest-report.py`, `docs/speedtest.md`):
  one command on the Kobo runs 17 ktvdec settings (converter, threads, fps cap, H.264 vs VP9, colour vs
  grey, sizes, PC transcode format) three times each plus Wi-Fi and flash speed, writes one results
  file; the PC script prints a table and the decisions. 51 checks on a fake Kobo under busybox and dash.
- ARM `ktvdec` rebuilt from the merged source.

## Round 39 — fewer screen updates, CPU dither, PC captions (Dec 31)
Four helpers plus two small fixes. PC and qemu only; nothing here was run on a Kobo yet.
- **Flow modes** (`ktyt_eink.lua`, default changed): blocks that have settled into colour are no
  longer swept into fast black-and-white rectangles (they used to drop to 1-bit and settle again),
  and changed blocks are merged into fewer rectangles with a cost model (each update costs 4 blocks
  of overhead). Rectangles past the 40-per-frame cap wait for the next frame on purpose and are
  counted. Panel model on test clips: fast updates per frame 25.7 → 20.0 (Flow, H.264), frames at the
  cap 20 → 1, held-over moving blocks on a zoom 29.5 → 0.2 per frame, ghosting equal or lower in all
  12 mode/clip pairs. Settings "Flow rectangles: cost model / legacy" brings the old merge back.
  Tests: new `flowfix_test.lua` 111, `einkx_test.lua` 62 (non-Flow modes still byte-identical).
- **Dither on the Kobo's CPU (Native, B&W modes)** (new setting, off by default): ktvdec dithers
  Black & white to 2 levels and Greyscale to 16 with hysteresis at full size, and the panel shows it
  with its own dither off; no Lua colour pass, sharpen or upscale for those frames. New
  `sctest/predither_test.lua` 66 and `uitest.lua` (real frame path under ktmock).
- **Without the Chromium bundle** a video now plays from the PC bridge or saved addresses, with a
  clear message when neither works. Fixed: full screen didn't restart ktvdec at the new size when
  playing from the PC.
- **PC bridge**: captions from yt-dlp as WebVTT (no Chromium needed for captions), `/api/yt/stop`
  and `replaces` so a seek or close stops the PC's ffmpeg at once, yt-dlp's answer kept for seeks
  (seek with a 3 s yt-dlp: 4.17 → 0.49 s), separate picture/sound ffmpeg with 0.2 s fragments (start →
  first fragment 0.91 → 0.43 s; first picture in ARM ktvdec under qemu 0.91 → 0.50 s; Kobo decode cost
  unchanged), smallest source height that covers the player, and a "ktvr-bw" panel-ready stream.
  The player sends `cc`/`replaces`, uses the PC's captions, and stops the PC on close.
  Tests: `cc-bridge-yt-test.py` 92, `ktyt_cache_test.lua` 112, `ktv-prerender.py selftest` 58,
  `faststart_test.lua` 95.
- **ktvdec**: a growing KTVR stream starts drawing at once instead of after 1 MB
  (`avio_read_partial`). ARM binary rebuilt.
- **ktmock**: `ffi/util.getTimestamp` added; kt_youtube under random taps now has 0 errors (was 244).

## Round 40 — no pauses for captions, guide (Dec 31)
- **YouTube (PC transcode)**: the PC bridge's captions and the video length are now fetched with a
  non-blocking socket checked on every poll, so a slow PC no longer freezes the picture (up to 3 × 2 s
  before). Against a slow local stand-in for the PC, the longest poll is under 0.4 ms (2.5 s with the
  old blocking fetch). Fallback unchanged: 3 tries, then Chromium. `faststart_test.lua` 115 checks.
- **Guide**: docs/guide.md has a new section "YouTube: faster video": which engine to pick, every new
  setting with its default, PC transcode setup in 4 steps, how to compare settings, known limits.

## Round 41 — after the first Kobo test (Dec 31, branch only)
Viktor's first test of rounds 36–40 on the Kobo: fps fell from 8.3 to 4.8 and colours looked much
worse, so master was reverted to round 35 (revert commit cd58018). On this branch the two defaults
that changed playback without a setting are back to the old behaviour:
- **Frame requests (Chromium)** default back to "classic" (the old timing). "Automatic" asked Chromium
  for up to 2 frames ahead and woke the player every 8 ms; on the Kobo's 2 cores that likely took CPU
  from both. The other choices stay in Settings.
- **ktvdec** uses FFmpeg's swscale again by default (as before round 36). The own NEON converter (and its
  slightly different colour maths) is now opt-in with `--conv ktv`; only the opt-in CPU dither uses it.
- The Lua picture stages that changed in round 36 give the same pictures and are faster under the ARM
  LuaJIT in qemu (applyFX 1.46x, sharpen 2–7x, present 1.17x), so they were left as they are.
- `tools/device-speedtest.sh` now runs `--conv ktv` explicitly where it compares with swscale.
