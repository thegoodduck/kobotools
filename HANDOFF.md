# Handoff (written 2026-11-15, PC going offline for weeks)

- Kobo Clara Colour (N367, code 393). Apps are KOReader plugins (apps/kt_*), launched via NickelMenu entry "Claude Apps" (native launcher: launcher/native, kt-home).
- Big dirs (chromium/, dist/, third_party/) are NOT in git; they only exist on the PC.
- Pending: first on-device test of kt-home touch mapping (log: .adds/kobotools/claude-apps.log on the Kobo).
- "Claude Code" Kobo app (apps/kt_ccremote.koplugin) = remote for tmux sessions on a PC via tools/cc-bridge.py (LAN, plain HTTP, token). Dead while the PC is off.
- Idea in progress: run cc-bridge + Claude Code on an always-on server, add HTTPS to kt_ccremote (host/port/token config already exists). Server must be locked down: token = remote command execution.
- Updating without the PC (2026-12): Claude Apps → Updates → "⇩ Update from GitHub" downloads the repo tarball over Wi-Fi and installs every changed app file, apps.txt, the launcher scripts and chromium/chromium.sh (atomic .ktnew + rename). The repo must be public, or set a read-only token ("GitHub token", Contents: read). Branch is set in the same menu. The kt-home binary is in git (launcher/bin/kt-home) and is staged as kt-home.new by that update. The Chromium bundle is not in git: publish it once with tools/release-chromium.sh (a GitHub release), then Updates → "Chromium engine" installs it over Wi-Fi (see chromium/README.md).
