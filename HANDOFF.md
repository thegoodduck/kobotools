# Handoff (written 2026-11-15, PC going offline for weeks)

- Kobo Clara Colour (N367, code 393). Apps are KOReader plugins (apps/kt_*), launched via NickelMenu entry "Claude Apps" (native launcher: launcher/native, kt-home).
- Big dirs (chromium/, dist/, third_party/) are NOT in git; they only exist on the PC.
- Pending: first on-device test of kt-home touch mapping (log: .adds/kobotools/claude-apps.log on the Kobo).
- "Claude Code" Kobo app (apps/kt_ccremote.koplugin) = remote for tmux sessions on a PC via tools/cc-bridge.py (LAN, plain HTTP, token). Dead while the PC is off.
- Idea in progress: run cc-bridge + Claude Code on an always-on server, add HTTPS to kt_ccremote (host/port/token config already exists). Server must be locked down: token = remote command execution.
