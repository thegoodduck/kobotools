# kobotools: YouTube on a Kobo e-reader

**Just installed it?** Read the [user guide](docs/guide.md) (launcher, updates over Wi-Fi, System
Monitor, the newest games). Every launcher screen, setting and file is in [docs/launcher.md](docs/launcher.md).

![YouTube playing on a Kobo Clara Colour](docs/media/youtube-on-kobo-action.gif)

**[▶ Watch the full demo (78 s, MP4)](docs/media/youtube-on-kobo.mp4)**

This is real YouTube playing on a **Kobo Clara Colour**, an e-ink reader with a 1072×1448 Kaleido
colour panel, an ARM SoC and about 512 MB of RAM. It runs in colour at about 6–7 fps, with
captions and seek controls, and sound goes out over Bluetooth. The device is not jailbroken. The player is
a KOReader plugin that you start from NickelMenu.

## How it works

- **Chromium on the Kobo.** A self-contained Chromium bundle (`chromium/`) runs headless on
  the device. It plays the video, and the plugin pulls frames from it through a screencast.
- **E-ink frame pipeline** (`ktyt_eink.lua`). Each frame is decoded as JPEG with libjpeg-turbo,
  captured at half size and scaled up 2×, then pushed straight to the panel in **A2 mode** with
  colour-filter-array processing and hardware dithering ("Turbo colour"). The Kobo spends about
  22 ms on each frame. Chromium's capture rate is now the limit, not the panel.
- **No API key.** Search, channels and feeds come from YouTube's own web pages
  (`ktyt_api.lua`, `ktyt_catalog.lua`). Videos play from direct streams, which gets past the
  roughly 1-minute cutoff on embedded players.
- **Fits in 512 MB.** Network workers have memory limits for each mode, and their OOM priorities
  are set so the kernel kills a worker, not Chromium.
- **Bluetooth audio with no sound card.** The Clara Colour has no ALSA device. Chromium's audio
  goes through a FIFO into GStreamer's MediaTek Bluedroid sink (`ktyt_audio.lua`). A
  configurable picture delay keeps the lips in sync.
- **Auto white balance and colour calibration** for the Kaleido panel (`ktyt_awb.lua`).

## The rest of the project

YouTube is one of about 800 apps in **Claude Apps**, a native launcher (`launcher/`, C + FBInk)
for the Kobo. The apps include games, tools, network clients and creative apps, and each one is
a KOReader plugin in `apps/`. The launcher's screens, settings and files are described in
`docs/launcher.md`; a guide for new users is in `docs/guide.md`; what changed recently is in
`CHANGELOG.md`. To build your own app, see `AGENTS.md`.

## Install

You need a Kobo with NickelMenu and KOReader installed. Run `install.sh` with the Kobo
mounted, then pick **Claude Apps** in NickelMenu. After that, the **Updates** app can install new and
changed apps over Wi-Fi, from GitHub or from your PC (see `docs/guide.md`).
