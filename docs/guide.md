# kobotools user guide (Kobo Clara Colour)

This guide is for someone who has just installed kobotools. It covers the launcher, keeping the apps
up to date, System Monitor, the newest games and faster YouTube video. Every setting and file of the
launcher is listed in [launcher.md](launcher.md), and what changed recently is in
[CHANGELOG.md](../CHANGELOG.md).

## Getting started

Open the NickelMenu tab and pick **Claude Apps**. The Kobo's own reading software (Nickel) stops and
the kobotools launcher takes over the screen. When you tap an app, the launcher starts KOReader with
just that app. Close the app and you are back in the launcher.

To go back to your books, tap the **power icon** at the top right of the launcher: the Kobo's own
home screen comes back. The launcher also goes back by itself after a while without a tap
(10 minutes unless you change it in Settings).

### Home

Home is the first screen. From the top:

- a big clock and the date, with gauges for battery, memory, storage and CPU. Tap a gauge to open
  System Monitor.
- the front light: − and + change it in steps of 10%. Tap along the bar to jump to off, 25, 50, 75
  or 100%.
- rows of apps: **Pinned**, **Continue playing** (games with a saved game), one row for each of your
  **groups**, **Recent**, **New apps**, and **Try something new today** (five apps you have never
  opened, a new set every day).

A red "Battery low" banner shows when the battery is at 15% or less and not charging.

Next to Home there is a tab with **All** apps and one tab per category (Games, Tools, Productivity,
Network, Creative). Swipe sideways or tap ‹ › to turn pages; the **A–Z** button jumps to a letter.

### Search

Tap the magnifier. Results update with every letter you type.

- Small typos are forgiven once you have typed 4 letters: "minesweper" finds Minesweeper.
- Initials work: "gol" finds Game of Life, "toh" finds Tower of Hanoi.
- Several words must all appear somewhere: "card patience".
- Among equally good matches, the apps you open most come first.

### Press and hold an app

Hold your finger on an app for about two thirds of a second. A menu shows the app's category, how
often you opened it and its full description, with these buttons:

- **Open**
- **Pin to Home** / **Unpin**: pinned apps get their own row on Home, in the order you pinned them.
  (Holding no longer pins straight away; Pin is in this menu.)
- **Groups…**: your own named sets of apps, up to 8 (for example "Puzzles" or "Morning"). Tap a
  group to put the app in it or take it out, or **+ New group** to make one. Each group gets a row
  on Home. A group goes away when its last app leaves it.
- **Hide** / **Unhide**: a hidden app leaves All, the tabs, search and Home. Settings › Hidden apps
  lists them; press and hold one there to bring it back.
- **Cancel** (or tap above the menu).

### Settings

Tap the gear. The main choices:

- **Theme**: Claude, Ocean, Forest, Ink (pure black and white), Night (dark), or **Auto**: your day
  theme, and Night from 8 PM to 7 AM. Picking any other theme turns Auto off.
- **App layout**: Cards (2 × 6), Grid (4 × 5), List (11 rows) or **Compact** (3 × 10, names only,
  a dot marks a new app). Compact fits all the apps on about 27 pages.
- **Text size**: Normal or Large. Large makes names and descriptions a quarter bigger, with fewer,
  bigger tiles.
- **Home shows**: turn each Home section on or off (Gauges, Light, Pinned, Playing, Recent, New,
  Try). Hidden sections leave room for more apps.
- **Start on**: Home, All apps, or the last place you were.
- Also: sort apps A to Z or most used first, 24- or 12-hour clock, show or hide descriptions, and
  how long until the launcher goes back to the Kobo home (5, 10, 30 minutes or 1 hour).

The screen does a full flashing refresh every 8th redraw (and when the theme changes) to clear
e-ink ghosting; the rest are quick partial refreshes.

## Updates app

**Updates** (in Tools) installs new and changed apps over Wi-Fi, so you don't need the USB cable
after the first install. It has two ways to get them.

### From GitHub (no PC needed)

1. Connect the Kobo to Wi-Fi and open Updates.
2. Optional: tap **What's new on GitHub** to read the latest changes. After your first GitHub
   update, the ones you don't have yet are marked ● NEW.
3. Tap **⇩ Update from GitHub** and confirm. It downloads the project (about 2 MB) and installs
   every app file that differs from what is on the Kobo.

By default it uses `thegoodduck/kobotools`, branch `master`. Tap **GitHub branch** to pick another
branch from the list or type one. A private copy of the repository needs a read-only **GitHub
token** (also in the menu); a public one does not.

A GitHub update can also bring a new launcher program. It is not swapped in straight away: the new
launcher checks itself the next time you start Claude Apps, and the old one comes back if it fails.

On the Kobo, the menu also has a **Chromium engine** line. It checks GitHub's releases for a newer
Chromium (used by the Chromium, Claude and YouTube apps), shows the download size and your free
space, and installs it only after you confirm. The old engine stays until the new one is complete.

### From your PC (cc-bridge)

1. On the PC, in the kobotools folder, run `python3 tools/cc-bridge.py`.
2. Tell the Kobo where the PC is, once: either run `python3 tools/cc-bridge.py --kobo <Kobo mount>`
   with the Kobo plugged in, or type the PC's address and token in the Claude Code app's Settings.
3. Open Updates (the Kobo and the PC must be on the same Wi-Fi). When a PC is set up, Updates asks it
   by itself; you can also tap **Check the PC for updates**.
4. You see how many files would change, per app (★ marks a new app), then tap **▶ Install**.

With `--ota-ref <branch>` the PC serves a git branch instead of its working folder.

### What Updates does, either way

- It only writes inside kobotools' own app folders, the launcher's app list, and the start scripts
  of the launcher and the YouTube engine (those only if they are already installed). Any other path
  is refused.
- Each file is written next to the old one and then renamed into place, so a dropped connection
  never leaves a half-written app. Files from the PC are checked against their SHA-1 first.
- When it is done, close Updates: new apps show up in the launcher, and every app starts with its
  new version.

The menu also shows when you last installed, and a **Link to PC** switch (it lets the PC read logs
and take screenshots; it applies from the next app you open).

## System Monitor

Open it from Tools or by tapping a gauge on Home. It only reads; it never changes anything on the
Kobo. The buttons at the bottom pick a page, and swiping sideways cycles through them:

- **Overview**: CPU (per core, MHz, history), memory, battery (charge, drain rate, time left, wear
  when the battery reports it), storage, Wi-Fi, uptime and temperatures.
- **Processes**: the busiest programs. Tap CPU or MEMORY to sort, tap a process for details.
- **History**: CPU, memory and Wi-Fi for the last hour, battery for the last 6 hours (kept between
  runs).
- **Storage**: free space, the biggest folders on the Kobo and which kobotools apps keep the most
  data. It measures when you open the page; tap Storage again to measure again.
- **Launches**: how long the last 20 app openings took, split into "KOReader starting" and the rest.

**Pause** stops the updates; **Every 2 s** changes how often it updates (2, 5 or 10 s).

## New games

All of these are turn-based: nothing moves until you tap, which suits e-ink. Each one saves your
game when you leave and has its rules in the app (Rules or How to play).

- **Bastion**: tower defense. Enemies walk a winding road (a new one every game) to your keep; build
  Archer, Frost, Cannon and Storm towers on the grass, upgrade them to level 3 or sell them. Play a
  turn at a time with Step, or a whole wave with Finish wave. Hold 20 waves to win, then go on for a
  record.
- **Delve**: a card-battle dungeon run down 12 floors to the Ash Hydra. You get 3 energy and 5
  cards a turn, and every enemy shows what it will do next. Between floors, choose a Fight, Elite,
  Camp or Shrine room. **Daily** gives everyone the same dungeon on the same date.
- **Outpost**: keep a colony on a dusty planet alive for 40 sols. Colonists need oxygen, water and
  food each sol; build solar arrays, habitats, drills, greenhouses and more with metal. The top
  shows how each stock will change before you tap Next sol. End with 12 or more colonists to thrive.
- **Vanguard**: tactics with a Knight, Archer, Mage and Cleric over 8 battles. Tap a hero, a blue
  square to move, then a red-framed foe; the badge shows the exact damage, since there are no dice.
  Forest gives +1 defence. **Daily** gives everyone the same maps and foes.
- **Hamlet**: fill a 6 × 6 village with 36 buildings, picking one of two on offer each turn. Every
  empty square shows what a building would score there (houses like parks and wells, hate mills,
  and so on). There is a daily village and Undo.
- **Prowl**: a stealth puzzle. Take every gem and leave by the door without stepping where a
  guard's lantern will shine; yellow squares are lit now, striped ones after the guards' next step,
  and hedges hide you. 24 heists that open in order, a daily heist, stars against par, Undo and Hint.
- **Lumen**: a duel of lamps against the computer on a 7 × 7 board with rocks. A lamp lights its
  row and column; whoever shines more lamps on an empty square owns it, and a rival lamp caught
  between two of yours turns. Score is your lamps plus your squares. Easy, Normal and Hard; Hint and
  Undo.
- **Leadlight**: stained glass from dice on a 5 × 5 window split into panels with rules (all one
  colour, all different, or an exact sum). Each round, one die picks the colour and another the row
  or column. Only 18 rounds for 25 squares, so choose which panels to finish. Bronze, silver and gold
  ribbons, a daily window, Hint and Undo.

## YouTube: faster video

All of these are in the YouTube app under **Playback & e-ink settings**. Everything new is off by
default, so the app plays exactly as before until you turn something on. **None of it has been tried
on a real Kobo yet** (see the limits below).

### Which engine

- **Engine: Chromium (normal)** is the default. Chromium finds the video, plays it and the app copies
  its picture to the screen.
- **Engine: Native (experimental, faster)**: Chromium (or your PC) only finds the video; the Kobo's
  own player (ktvdec, from the kt_video app) decodes and draws it. Less work per frame. If a video
  won't play this way, Chromium takes over at the same place. Needs kt_video: run Updates if the
  setting says it is missing.

Pick Native if you want speed; go back to Chromium if a video misbehaves.

### The new settings, one line each

| Setting | Default | What it does | Turn it on when |
|---|---|---|---|
| Download ahead (Native) | off | Saves the video to the Kobo up to 3 minutes ahead of the picture. A video saved to the end plays again with no network. | Wi-Fi stalls or seeks are slow. |
| Download-ahead storage | 2 GB | Most space saved videos may take (500 MB, 1 GB, 2 GB or 4 GB); the least recently played go first. | Your Kobo is short of space (pick less). |
| PC transcode (Native) | off | Your PC fetches the video and makes it exactly the screen's size, so the Kobo decodes less and Chromium isn't needed. | Your PC is on and runs the bridge (steps below). |
| Dither on the Kobo's CPU (Native, B&W modes) | off | In Black & white and Greyscale (and their stream modes) ktvdec dithers the picture itself and the panel shows it as it is. Not used by Flow greyscale or the colour modes. | You use those modes and want to try a steadier pattern. |
| Frame requests (Chromium) | automatic | How many frames Chromium makes ahead: automatic (2 when Chromium is the slow part, else 1), 1 ahead, 2 ahead, classic (the old timing). | Only to compare; automatic is meant to be best. |
| Latency log | off | Times every screen update and adds them to the Playback report. "on + exact timings" pauses one frame in 25. | You want to measure a setting. |
| Colour dither (fast modes) | hardware | Blue noise or Bayer grid instead of the panel's own dither, for the fast colour updates (Smart colour, Flow colour, Fast colour, Turbo colour, Fast colour stream). Flips fewer pixels per frame. | You see a lot of ghosting in those modes. |
| DU before A2 | off | Black & white motion starts from a clean black & white picture after a colour redraw. | Black & white motion over a colour picture smears (Flow, Hybrid turbo). |
| One rectangle for full-screen motion | off | Flow modes: one screen update instead of many when nearly everything moved. | Full-screen motion looks choppy in Flow. |
| Flow rectangles | cost model | Flow modes: how changed blocks become screen updates. Cost model makes the fewest updates for the area; legacy is the older merge. | Only if cost model looks worse than before. |

If both PC transcode and Download ahead are on, the PC is tried first.

### Setting up PC transcode

The PC and the Kobo must be on the same Wi-Fi.

1. On the PC, install ffmpeg and yt-dlp (yt-dlp through pipx, so it is easy to update):

   ```
   sudo apt install ffmpeg pipx
   pipx ensurepath
   pipx install yt-dlp
   ```

   Open a new terminal, then check that both answer: `yt-dlp --version` and `ffmpeg -version`.
   YouTube changes often, so update yt-dlp now and then: `pipx upgrade yt-dlp`.
2. Run the bridge as in [From your PC (cc-bridge)](#from-your-pc-cc-bridge): in the kobotools folder,
   `python3 tools/cc-bridge.py`, and tell the Kobo where the PC is once (`--kobo <Kobo mount>`, or the
   address and token in the Claude Code app's Settings). Start it from the terminal where
   `yt-dlp --version` works, so the bridge finds it.
3. On the Kobo, open YouTube > **Playback & e-ink settings**: set **Engine** to **Native** and turn
   **PC transcode (Native)** on. Leave **Streams** on "direct" (the default).
4. Play a video. The screen says "Loading video from the PC…".

If the PC is off or doesn't answer within 2 seconds, Chromium plays the video as usual, and the app
doesn't ask the PC again for a minute. If the PC can't play one video, that video goes to Chromium.
Without the Chromium bundle installed, the PC (or saved stream addresses) is the only way to play, and
the app says so when neither works. The PC keeps finished videos in `~/.cache/kobotools/yt` (about
4 GB, oldest removed first) and stops its work as soon as you seek or close the video.

### Comparing settings on the Kobo

- **Playback report** (in the same settings): the last 12 videos with fps, decode and show times
  per frame, which experiments were on, and stream breaks. Play the same video for about a minute
  with a setting off, then on, and compare the fps.
- **Latency log**: with it on, the report also shows how long each kind of screen update took. The
  full log of the last video is written to `.kobotools/youtube/latency.csv` on the Kobo drive
  (replaced after each video).
- **Speed test**: [speedtest.md](speedtest.md) runs the Native player alone on the Kobo with 17
  settings (threads, VP9 or H.264, colour or grey, PC transcode size and so on) and prints a table.
  Use it to check how much PC transcode really helps on your Kobo.

### Known limits

- Not tested on a Kobo yet. All the numbers so far come from a PC and from the Kobo's program run
  in an emulator, which only gives rough comparisons.
- YouTube refuses video lookups made straight from the Kobo (its bot check), so the Kobo still
  needs Chromium or the PC's yt-dlp to find a video. Saved stream addresses let a video replayed
  within about 6 hours (same quality, codec and sound) start without either (Native engine).
- Captions on the PC path are English only: the video's English subtitles, else YouTube's automatic
  English captions or translation, else whatever track the video has.
- PC transcode needs the PC on and the bridge running; yt-dlp stops working until it is updated
  when YouTube changes.
- Download ahead uses the Kobo's storage, up to the size you picked.

## What's tested

All the testing so far was done on a PC. **Nothing has been tested on a real Kobo by the automated
work**: touch timing, the battery, front-light and temperature readings, Wi-Fi updates and real speed
on the device still need a person with a Kobo.

What runs on the PC:

- **`tools/test-all.sh`** runs everything below in one go (about 10 minutes).
- **Launcher**: `launcher/native/test.sh` checks every screen in every theme and layout at two screen
  sizes, search, pins, groups, hiding, settings and the launcher's files (also thousands of junk
  settings files), then a random-tap fuzz run, all under AddressSanitizer and UBSan. The Kobo build
  of the launcher runs its self-test under qemu.
- **ktmock**: a stand-in for KOReader that runs under plain LuaJIT. It opens every app (YouTube and
  Fractal are skipped, they draw through native code), taps buttons and the board at random, runs
  timers, and fails on any Lua error or hang. With `KT_REOPEN=1` each app is opened a second time on
  the data the first run saved. It does not check real layout or real networking.
- **Rules tests** (135 `test.lua` files) run the game code that ships. Move generators are checked by
  counting every legal move sequence ("perft") against published numbers: Chess (197,281 at depth 4),
  English draughts (7,361 at depth 5), Reversi, Connect 4, Shogi, Xiangqi, Makruk and Ataxx all match.
  FreeCell's Microsoft deals #1 and #617 match too.
- **Puzzle uniqueness**: generated puzzles (Sudoku, Nonogram, Kakuro, Masyu, Star Battle, Light Up,
  Futoshiki and more) are checked to have exactly one solution, mostly with a separate solver.
  Minesweeper boards are checked to need no guessing.
- **Scripted UI tests** (22 `uitest.lua` files) play apps through their real buttons and dialogs,
  for example a whole Bastion game or a Delve run.
- **Damaged saves**: in earlier rounds, saved files were cut short, given missing fields or wrong
  types, and the apps reopened on them: they start a fresh game or keep what they can read instead
  of failing. Some `test.lua` files (the shared kit, Outpost, Leadlight and a few card games) keep
  checking this; the big sweep over all apps was a one-off run, not part of `test-all.sh`.
