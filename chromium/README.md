# Chromium for the Kobo Clara Colour

Real Chromium 150 (Debian trixie `chromium-headless-shell`, armhf) driven by a KOReader plugin
(`apps/kt_chromium.koplugin`, app name `chromium`) over the DevTools protocol. The page is rendered by
Chromium, shown as a screenshot full screen; taps/swipes are mapped back to mouse input.

## Layout
- `fetch/` scratch inputs (git-ignored by size): `rootfs/` (Debian armhf libs + glibc 2.41), `host/` (x86 `qemu-arm`,
  `patchelf`), `amd64/` (x86 headless shell for PC tests).
- `build-bundle.sh` -> `dist/.adds/chromium/` (~210 MiB, `install.sh` copies it to `/mnt/onboard/.adds/chromium`).
- `chromium.sh` launcher and `diag.sh` diagnostics (both shipped into the bundle), `99-kobo.conf` fontconfig tweaks, `desktop.sh` PC launcher.

## Bundle design
- Own glibc: `lib/ld-linux-armhf.so.3` + Debian's libc/libm/... (binary needs GLIBC 2.39, the Kobo has older).
  The ELF interpreter of `chromium-headless-shell` is patched with patchelf to the absolute
  `/mnt/onboard/.adds/chromium/lib/ld-linux-armhf.so.3` (override with `DEVICE_DIR=` when building). The interpreter
  must be patched (not just `ld.so binary`) because Chromium finds its `.pak`/ICU files through `/proc/self/exe`.
  RPATH is *not* patched (patchelf would grow the binary by 15 MB); `chromium.sh` sets `LD_LIBRARY_PATH` instead.
- `lib/` = recursive DT_NEEDED closure of the binary (82 files, 27 MB; X11/GTK-ish libs are kept because they are
  NEEDED) + dlopen'd extras (`libnss_dns/files`, `libresolv`, NSS softokn/freebl). Files are dereferenced copies (VFAT, no symlinks).
- Not shipped: ANGLE/SwiftShader/Vulkan libs + validation layers (~28 MB), crashpad handler, other locales, gconv (iconv).
- Fonts: DejaVu + Noto Sans/Serif (+ Arabic/Devanagari/Bengali) from KOReader's font set, ~5.6 MB; no CJK (NotoSansCJK is 16 MB;
  drop an `.otf` into `fonts/` to add it). Fontconfig = Debian's stock `fonts.conf`/`conf.d` + `99-kobo.conf`
  (no hinting/subpixel, Arial/Helvetica/Times aliases). The stock conf.d is required: with a minimal config Skia aborts
  ("SkFontMgr_FontConfigInterface: Not implemented") as soon as a form control is rendered.
- Sizes: binary 146 MiB, `lib/` 27 MB, `resources.pak` 13, `icudtl.dat` 11, rest < 10.

## Updating over Wi-Fi (GitHub Releases)
The bundle is too big for git, so it ships as a GitHub release instead:
1. PC: `chromium/build-bundle.sh`, then `tools/release-chromium.sh` (needs `gh` logged in; `--dry-run` packs
   without publishing). It writes `BUNDLE_VERSION` into the bundle and publishes release `chromium-<version>`
   (never marked "latest") with `kt-chromium.tar.gz` + `kt-chromium.json` (size, SHA-256, file count, unpacked bytes).
2. Kobo: Claude Apps → Updates → **Chromium engine**. It finds the newest `chromium-*` release of the repository and
   branch settings already used by "Update from GitHub" (a private repo needs the read-only token), checks free space
   (tarball + unpacked + 32 MB), streams the download to `.adds/kt-chromium.tar.gz.part` while hashing it, unpacks to
   `.adds/chromium.ktnew/`, checks the ELF header, loader, `chromium.sh`, `BUNDLE_VERSION`, file count and byte total,
   copies fonts you added to the old `fonts/`, then swaps folders by rename (old one put back if that fails).
   Nothing changes on the Kobo until every check passed.

## chromium.sh
Needs fd 3 (DevTools commands in) and fd 4 (responses out) from the parent. Sets `HOME`, `TMPDIR`, cache and profile under
`/tmp/kt-chromium` (tmpfs; no `/dev/shm` needed -> `--disable-dev-shm-usage`), `LD_LIBRARY_PATH` to the bundle only
and **only for the Chromium process** (exported for the whole script, the Kobo's busybox `sed`/`grep`/`cat` load the bundle's
glibc 2.41 and die with "GLIBC_2.35 not found": empty fonts.conf, blanked resolv.conf),
`FONTCONFIG_FILE` (generated from `fonts.conf.in`), no dbus. stdout/stderr go to `/tmp/kt-chromium/chromium.log`.
DNS: if `/etc/resolv.conf` has no `nameserver` (or `CHROMIUM_DNS=always`) `1.1.1.1`/`8.8.8.8` are prepended and the original
restored on exit (`CHROMIUM_DNS=never` disables). Env knobs: `CHROMIUM_MULTI=1`, `CHROMIUM_JS_HEAP` (MB, default 160), `CHROMIUM_OOM_ADJ` (default 1000; kt_youtube uses 500 so its workers die first),
`CHROMIUM_EXTRA_FLAGS`, `CHROMIUM_DIR/TMP/BIN/RUNNER/RESOLV` (testing).

Key flags: `--single-process --no-zygote --no-sandbox` (one process ~ least RAM; sandbox needs user namespaces the 4.9 kernel lacks),
`--disable-gpu --disable-gpu-compositing --use-gl=disabled --disable-software-rasterizer` (**`--use-gl=disabled` is the fix**:
without it ANGLE/SwiftShader fails with "VK_KHR_wayland_surface not supported" and the GPU channel loops forever),
`--enable-low-end-device-mode`, `--js-flags="--max-old-space-size=160 --optimize-for-size"`, `--disk-cache-size=32MB`,
`--disable-smooth-scrolling --hide-scrollbars --disable-lcd-text --font-render-hinting=none`, background-networking/sync/
extensions/crash-reporter off, several heavy features off (`Translate,MediaRouter,BackForwardCache,Prerender2,...`),
`--remote-debugging-pipe`.

## Plugin (KOReader)
- Spawns `chromium.sh` via `ffiutil.runInSubProcess(.., "bidi")` + dup2 to fd 3/4 + `execvp /bin/sh`; reads fd 4 non-blocking,
  polled with `UIManager:scheduleIn` (0.25 s while busy, 1.5 s idle); NUL-delimited JSON via rapidjson.
  fd 3 and fd 4 are `O_NONBLOCK` (unsent bytes are queued and flushed by the poll timer, so a wedged Chromium can never block KOReader's UI).
  The child gets `PR_SET_PDEATHSIG=SIGKILL`; `chromium.sh` sets `oom_score_adj=1000` so the OOM killer picks Chromium, not KOReader/Nickel.
  Stale chromium processes of a crashed earlier session (same `--user-data-dir`) are SIGKILLed before a start.
- Chromium path: `$KT_CHROMIUM_SH`, else `/mnt/onboard/.adds/chromium/chromium.sh`, else `<repo>/chromium/desktop.sh`
  (x86 shell, same `chromium.sh`). `KT_CHROMIUM_HOME` overrides the home page (testing).
- Viewport = screen minus toolbar (2 rows x 6 buttons) and a status line. `Emulation.setDeviceMetricsOverride` with
  `deviceScaleFactor` 2 by default (Zoom +/- steps 1..3), `mobile:false` so the layout width is exactly screen/dsf
  (works for pages without viewport meta); optional mobile UA. Greyscale via `Emulation.setEmulatedVisionDeficiency=achromatopsia`
  (toggle in Marks). Screenshot = `Page.captureScreenshot` PNG (or JPEG), decoded with `RenderImage`, blitted exactly (no scaling),
  dithered "ui" refresh, full flash every 8th page.
- Page load: wait for `frameStartedLoading` -> `loadEventFired`/`networkIdle` then screenshot (25 s safety timer).
- Tap -> `mouseMoved/Pressed/Released`; if a text field gets focus a text dialog opens with its value (Set / Set + Enter).
  Swipe -> `mouseWheel` by the swipe distance. Up/Down = 85 % page scroll. `target=_blank`/`window.open` are rewritten to same-tab,
  stray popups are closed, downloads denied, JS dialogs auto-accepted.
- URL box: text with a dot and no spaces -> `http://`, else search (DuckDuckGo html). Bookmarks + settings (home, greyscale,
  mobile UA, PNG/JPEG, ignore SSL errors for a wrong device clock) in Marks; data in `/mnt/onboard/.kobotools/chromium/settings.lua`.

### Hardening (first run on hardware)
- **Start-up progress screen**: elapsed seconds, "first start can take ~1 min", current step (launching / DevTools connected /
  attaching), MemAvailable and the last log line, refreshed once a second in its own rectangle; after 150 s it points at Log/Exit.
- **Lite mode** (`Lite` toolbar button, also in Marks; persisted): `Emulation.setScriptExecutionDisabled` + `Network.setBlockedURLs`
  (png/jpg/gif/webp/avif/svg/ico/bmp and mp4/webm/mp3/ogg/m4a, also with `?query`), then reloads. Statusline shows `[lite]`, the button `Lite*`.
- **Log** button (and Marks entry): tail of `/tmp/kt-chromium/chromium.log` in a monospace viewer, scrolled to the end, D-Bus noise folded.
  `chromium.sh` writes a header (date, kernel, MemTotal/MemAvailable, "interpreter path missing" hints) at the top of the log.
- **Unexpected exit**: a viewer titled with the exit reason (`exit code N`, `killed by signal 9 (SIGKILL)` + "probably the OOM killer") with
  the last 20 log lines. Reload restarts Chromium (asynchronously).
- **Memory watch**: every poll reads `/proc/meminfo` `MemAvailable` (override file: `KT_MEMINFO`). Below 40 MB the page is parked on
  `about:blank`, a warning explains it, and navigation is refused until MemAvailable is back above 80 MB.
- **Hung Chromium**: no reply for 60 s to something we sent -> status says so; Reload (a second tap after 15 s) kills and restarts it.
- **Exit** never blocks: close fd 3 + SIGTERM to the process group immediately, SIGKILL after 2 s (also if the pipe is wedged or the
  process is SIGSTOPped), then KOReader quits. Verified with `CHROMIUM_MULTI=1` that gpu/renderer/utility children die too.

## Diagnostics without KOReader (`diag.sh`)
NickelMenu entry `Chromium Diagnostics` (generated by `tools/build-dist.sh`):
`menu_item :main :Chromium Diagnostics :cmd_output :9500:/bin/sh /mnt/onboard/.adds/chromium/diag.sh`.
`cmd_output` blocks Nickel for at most its timeout (500-9999 ms) and shows what the command printed, so `diag.sh` starts the real work
detached (`setsid`, stdio redirected so the dialog's pipe closes) and waits <= 24 s for it; the dialog shows <= 13 short lines. If the
screenshot test (30-150 s on a first start) is still running, open the entry again later; a second invocation never starts a second run.
Checks: kernel/firmware, MemAvailable (warn < 180, fail < 100 MB), free space in /tmp, `/proc/mounts` noexec, `ld-linux --version`,
`ld-linux --list chromium-headless-shell` (missing libs), ELF interpreter path exists, `chromium-headless-shell --version`, and a
1-shot `chromium.sh --screenshot=... data:text/html,...` (`CHROMIUM_NO_PIPE=1`, own scratch dir `/tmp/kt-chromium-diag`, watchdog `DIAG_SHOT_TIMEOUT`=150 s;
skipped under 60 MB). Everything with timings, chromium.log tail and `dmesg` OOM lines goes to `/mnt/onboard/.adds/chromium/diag.txt`
(+ `diag.sum`, `diag.png`). Test on PC: `DIAG_RUNNER="qemu-arm -L <fakeroot>" CHROMIUM_DIR=<fakeroot>/mnt/onboard/.adds/chromium CHROMIUM_BIN=<host binary> DIAG_TMP=<dir> sh diag.sh`.

## Testing
- PC: `harness/run-app.sh chromium 40 out.png` (uses `desktop.sh` + `fetch/amd64`); scripted taps with xdotool
  (toolbar is 7 + 7 buttons: Back Fwd Reload URL Marks Log Exit / Type Zoom- Zoom+ Up Down Home Lite). Verified: start-up screen, Lite on/off
  (JS + image blocked), Log viewer, low-memory park (`KT_MEMINFO`), `kill -9` of Chromium -> exit viewer -> Reload restart, SIGSTOPped Chromium ->
  Reload restart / Exit, `CHROMIUM_MULTI=1` Exit. Beware `pkill -f` patterns in test scripts matching your own shell.
- armhf bundle under qemu-user: fake root with `mnt/onboard/.adds/chromium -> dist/.adds/chromium`;
  `CHROMIUM_DIR=/mnt/onboard/.adds/chromium CHROMIUM_BIN=<host path of binary> CHROMIUM_RUNNER="qemu-arm -L <fakeroot>" CHROMIUM_DNS=never chromium.sh`
  (qemu opens the main binary by host path, hence `CHROMIUM_BIN`). Navigate + screenshot + clean exit over the pipe verified,
  incl. HTTPS Wikipedia; Lite-mode CDP calls (blocked images, JS off) and `diag.sh` also verified under qemu. `--single-process` only (multi-process re-execs `/proc/self/exe`, which is qemu).

## Claude app (`claudeweb`)

The **Claude** launcher entry opens claude.ai in this same Chromium, signed in with your own Claude
account, so a Pro plan works without an API key. The code is the Chromium app's `Browser` with
`claude = true` (see "Claude app" in `apps/kt_chromium.koplugin/main.lua`); `apps/kt_claudeweb.koplugin`
only opens it.

- **Sign in** on claude.ai with your email and the code it mails you. "Continue with Google" opens a
  popup, which this browser can't show.
- **Text view (default): the light client.** Chromium only keeps the signed-in claude.ai session; the chat
  is read from the page as text (`CLAUDE_KT_JS`) and drawn by KOReader, so no screenshots are taken. The
  page runs in a 420x1200 viewport at 1x (about a third of the page view's pixels), with no images, no web
  fonts (More > Light engine, a Chromium restart) and no CSS animations or transitions. While Claude writes
  it reads only the last 6 messages every 2 s; otherwise it checks every 10 s, and an unchanged page answers
  with a short "same" reply, so nothing is redrawn. Measured on the PC on a test page streaming a reply,
  Text against Page view with Wait: Chromium CPU -59%, KOReader CPU -32%, 12 MB less memory.
  The transcript is virtualised and loads older messages as you scroll up, so rows are collected by their
  message id (`article[data-of]`) and ordered by `data-message-position`; **Earlier** scrolls the page up a
  few screens to collect more. **Page** switches to the screenshot view; the app goes there by itself
  for sign-in and back once you're in. Page selectors were checked against claude.ai on 2026-12-18; if
  claude.ai changes its markup, the text view says it has nothing to show and Page still works.
- **Buttons:** New (new chat), Chats (your chat list, a KOReader menu in the text view), Ask (write a
  message in a big box and send it), Wait (follow Claude's answer until it stops writing, at most 4
  minutes), Earlier (older messages), Page/Text (switch view), Up/Down, A-/A+ (text size or page zoom),
  More (sign out, light engine, the page as plain text, type into the page, log).
- **Sign-in is kept between starts.** The Chromium profile lives in tmpfs (`/tmp/kt-claudeweb`), so the
  app saves the claude.ai cookies to `.kobotools/claudeweb/cookies.json` on each page load and on Exit,
  and puts them back at start. That file is your login: anyone who copies it over USB is signed in as
  you. Use More > Sign out before lending the Kobo.
- **Only your taps drive it.** The app never sends messages or clicks on its own (Anthropic's Consumer
  Terms forbid scripted access to claude.ai), and it does nothing to hide that it is a headless
  Chromium. If claude.ai shows a "verify you are human" page it may not get past it; use the Claude
  Chat app with an API key or the Claude Code app instead.
- **Installing it before it's on master:** on the PC run
  `python3 tools/cc-bridge.py --ota-ref origin/claude/eink-bench-updater-claude` (saved, so later
  starts need no flag), then Updates on the Kobo installs it. The bridge fetches that branch at most
  once a minute, so new pushes reach the Kobo without merging; `--ota-ref -` goes back to the checkout.
- **Untested on hardware.** claude.ai is a large web app and the Clara Colour has about 512 MB RAM; if it
  runs out of memory, More > Memory available and the Chromium log show it.

## Known limits / risks
- Never run on the real device yet: kernel 4.9 vs Chromium 150 + glibc 2.41 (t64 time syscalls fall back, but untested); RAM
  (512 MB: 146 MB binary mapped + V8 + page memory; heavy sites may be OOM-killed -> plugin shows "Chromium exited", Reload restarts);
  first start probably 30-90 s (VFAT read + relocations of a 146 MB PIE).
- `--single-process` is unsupported upstream: a renderer crash takes the whole browser down (the plugin restarts it).
- No GPU/WebGL/video/audio; no sandbox; certificates need a correct clock (use the SSL toggle otherwise); no CJK font; no
  text selection/copy, no tabs, no file upload/download, e-ink refresh ~ 1 s per update.
- Page-scale tricks (pinch) are not mapped; fixed-position cookie banners can cover much of the small viewport.

## Security notes
- Chromium runs **without its sandbox** and in `--single-process` mode: everything on a Kobo
  runs as root, kernel 4.9's namespace support is unknown, and 512 MB RAM doesn't leave room
  for separate renderer processes. A renderer exploit therefore has root on the device —
  browse sites you trust; the bundle is Debian's 150.0.7871.181 and only updates when you
  re-run `chromium/build-bundle.sh` with a fresh fetch.
- `/etc/resolv.conf` is only touched when it has no `nameserver` line (CHROMIUM_DNS=auto);
  the original is held in a shell variable and written back when Chromium exits.
- Scratch space is `/tmp/kt-chromium` (tmpfs), created 0700; a symlink there is refused.
