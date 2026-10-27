# Overnight plan (2026-10-26 → 06:00)

The Kobo is unplugged, so everything is built and tested on the PC, then packaged into
`dist/` — a mirror of the Kobo's filesystem — and copied over by `./install.sh` next time
it is plugged in.

## 1. KOReader apps (in progress, 4 Sonnet agents)
Each app = `apps/kt_<name>.koplugin`, tested headless in `harness/run-app.sh`.
- Games A: 2048, Minesweeper, Tic-Tac-Toe, Connect Four, Lights Out
- Games B: Reversi, Mastermind, Hangman, 15-puzzle, Nonogram
- Productivity: To-do, Calculator, Unit converter, Timer/Pomodoro, Calendar, Habits
- Tools/Network: System info, Weather, Hacker News, Wikipedia, RSS, Random toolbox
- Later waves (if budget allows): Flashcards, Sketch pad, Game of Life, Maze, Word search,
  Sudoku generator, Morse, World clock, Currency, Quotes, Notes, Dictionary helper…

## 2. Chromium browser (the headliner)
- Engine: Debian **armhf `chromium-headless-shell`** + its libs, with its own glibc loader
  (patched ELF interpreter/rpath), installed to `.adds/chromium/`. REA used to inspect the
  ELF (arch, interpreter, needed libs, GLIBC symbol versions).
- Front-end: KOReader plugin `kt_chromium` drives Chromium over the DevTools protocol
  (`--remote-debugging-pipe`): screenshot → shown full-screen, tap → mouse click, swipe →
  scroll, URL bar + text entry via KOReader keyboard, back/forward/reload, bookmarks.
- Tested on PC: front-end with an x86 headless shell; armhf binary under qemu-user.

## 3. Launcher + packaging
- `kt_apps` launcher grid (all apps by category) + one NickelMenu entry per headline app.
- `install.sh` builds `dist/` from `apps.txt`, finds KOReader on the device, copies, syncs.

## 4. Device-side caveats to check after install
- First launch of each app from NickelMenu; Chromium needs Wi-Fi and ~1 min first start.
- If anything misbehaves, KOReader's `crash.log` on the device has the Lua error.
