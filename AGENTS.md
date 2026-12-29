# kobotools — agent conventions

Apps for a **Kobo Clara Colour** (N367, fw 4.46, 1072x1448 @300dpi, Kaleido colour e-ink,
armhf, ~512 MB RAM) launched from **NickelMenu**. Each app is a **KOReader plugin** (LuaJIT);
NickelMenu has ONE entry, "Claude Apps" (it caps total entries at ~50), which runs
`launcher/claude-apps-kbmenu.sh`: it stops Nickel and shows the native launcher `kt-home`
(C + FBInk, `launcher/native/`, build with its `build.sh`, preview on the PC with
`out/kt-home-host`; never run the ARM binary on the PC, it grabs /dev/fb0 and input). A picked
app runs as KOReader with `KT_APP=<name>`; `kt_common` opens it, closing it quits KOReader
back to `kt-home`, and Exit there restarts Nickel. KOReader on device: v2026.07.x at
`/mnt/onboard/.adds/koreader-kobo-v2025.08/koreader`. The desktop copy used for testing is
`harness/lib/koreader` — read its `frontend/` and `plugins/` sources for real API usage
(e.g. `plugins/terminal.koplugin`, `plugins/systemstat.koplugin`, `frontend/ui/widget/*`).

## Making an app
1. Create `apps/kt_<name>.koplugin/` with `_meta.lua` and `main.lua` (copy the shape of
   `apps/kt_common.koplugin`). `<name>` is lowercase `[a-z0-9]`.
2. In `main.lua`, register the app (plugins load alphabetically, so use the global registry):
   ```lua
   _G.KT_APPS = rawget(_G, "KT_APPS") or {}
   _G.KT_APPS.<name> = function(on_close) ... end
   ```
   `on_close()` must be called when the user exits the app (it quits KOReader → Nickel).
   Every app needs an obvious **Exit / ✕** control. Return a WidgetContainer at the end of
   main.lua (`return WidgetContainer:extend{ name = "kt_<name>", is_doc_only = false }`).
3. Persistent data: `require("kt_common")` is not guaranteed to be loaded yet at file load,
   so call it lazily inside the app function: `local KT = package.loaded["kt_common"]`;
   `KT.dataDir("<name>")` gives a writable directory. Use `LuaSettings`
   (`require("luasettings"):open(path)`) for state.
   Most apps' code lives in `app.lua` (it `return function(on_close) ... end`), with a small
   stub in `main.lua` that reads it when the app opens: KOReader parses every plugin's main.lua
   at each start, so this keeps app start-up fast. **Edit `app.lua` when it exists.** After a new
   app works, `tools/stubify-apps.py --write` converts it (only plain-shaped main.lua files).
4. Add one line to `apps.txt`: `<name>|<Menu Label>|<one-line description>|<category>|<YYYY-MM-DD>`
   (category: Games, Tools, Productivity, Network, Creative; the optional last field is the day the
   app was added: the launcher tags it "New" for 30 days, until it is opened). Then run
   `tools/gen-apps-lua.sh`. Do not edit other agents' lines.

## Shared colour kit (`apps/kt_kit.koplugin/ktkit.lua`)
New apps build on it: `local K = require("ktkit")` inside the app function. Read its section
headers for the API: `K.game` (header band + board + button rows), `K.menu`, `K.records` (CRUD
list), `K.calcApp` (inputs → results), `K.reference`, `K.feedApp`, `K.drawpad` (freehand canvas),
`K.fetch`/`K.getJSON`/`K.work`, `K.location`, `K.web(url)` (opens Lite Web), charts, `K.C` palette.
Its `main.lua` also colour-themes title bars and plain buttons whenever `KT_APP` is set.
Colour gotchas:
- KOReader's `bb:paintRect`/`paintCircle`/`TextWidget` turn RGB into grey; draw colour with
  `K.fill`, `K.circle`, `K.rrect`, `K.drawText` (or `K.ColorText`).
- Colours are cdata with an `__eq` metamethod: test them with `type(c) == "nil"` /
  `type(c) ~= "boolean"`, since `c == nil` or `c ~= false` raises an error.
- Emoji (U+1F000+) render as boxes in KOReader fonts; use BMP symbols (★ ♥ ☀ ✓ ▶).

## E-ink UI rules
- Full-screen app: a `FrameContainer`/`CenterContainer` sized `Screen:getSize()`, shown with
  `UIManager:show(widget)`; refresh with `UIManager:setDirty(widget, "ui")` (partial) and use
  `"full"` sparingly (e.g. every ~10 moves) to clear ghosting. Use `"fast"`/`"a2"` only for
  tiny highlights.
- No animations, no timers faster than 1 s. Large touch targets (≥ 80 px; `Screen:scaleBySize`).
- Colour screen but design for black/white first; greys via `Blitbuffer.COLOR_GRAY*`.
- Text via `TextWidget`/`TextBoxWidget` with `Font:getFace("cfont", size)`; buttons via
  `Button`/`ButtonTable`; titles via `TitleBar` (it has a close button → on_close).
- Keyboard input: `InputDialog`. Lists: `Menu`. Messages: `InfoMessage`, `ConfirmBox`.
- Network apps: wrap fetches in `NetworkMgr:runWhenOnline(function() ... end)`; use
  `socket.http`/`ssl.https` via `require("socket.http")` + `ltn12`, or `require("socketutil")`
  timeouts (see `plugins/newsdownloader.koplugin`). Show an InfoMessage on failure; never crash.
  JSON: `require("rapidjson")` or `require("json")`.

## Testing (required before reporting done)
`harness/run-app.sh <name> [seconds] [out.png]` runs KOReader headless under Xvfb at
1072x1448 with `KT_APP=<name>`, screenshots, and exits 1 on Lua errors. Look at the PNG
(shrink it first: `convert out.png -resize 40% small.png`). To test taps, copy the script and
add `xdotool mousemove X Y click 1` steps in `inner.sh` (needs `DISPLAY` from xvfb-run, which
is set inside inner.sh). Fix every Lua error. Put screenshots in the scratchpad given to you,
not in the repo.

Everything at once: `tools/test-all.sh`. Without the KOReader emulator (e.g. in a cloud sandbox): `tools/ktmock/run-all.sh [app ...]` runs every
app (or the named ones) under plain LuaJIT with a stand-in for KOReader's widgets: it opens the app,
paints it, taps buttons and the board at random, runs timers, and fails on any Lua error. It is a smoke
test (layout and real networking are not checked). For a longer soak, try other tap sequences:
`KT_MOCK_SEED=2 KT_TAPS=250 tools/ktmock/run-all.sh`; `KT_REOPEN=1` opens every app a second time on the data the first run saved (saved games, settings, caches). Use `table.unpack or unpack`: plain LuaJIT has no `table.unpack`. Pure logic can have its own `test.lua` run by LuaJIT
(see `apps/kt_sysmon.koplugin/test.lua`), and a scripted UI test `uitest.lua` driven by ktmock (`KT_MOCK_SCRIPT`, see `apps/kt_bastion.koplugin/uitest.lua`). The native launcher has `launcher/native/test.sh`.

## Don'ts
- Don't touch `/run/media/viktor/KOBOeReader` (the device) — the lead installs.
- Don't edit `kt_common`, `harness/`, `install.sh` or other agents' apps.
- No external Lua deps beyond what KOReader ships. No `os.execute` loops; shell out only
  for things like reading `/sys` (prefer `io.open`).
