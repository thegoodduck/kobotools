# YouTube stream sources for the Native engine: getting a playable address without Chromium

Written 2026-12-31 (round 37, helper "streams"). Desk research plus offline code; **nothing here was
run against YouTube** (this round's rules forbid requests to youtube.com / googlevideo.com from the PC)
and nothing was tried on a Kobo. Every web claim has its source; the ones from memory are marked
"(from memory, check)".

## The question

The Native engine (ktvdec) needs only two addresses: one video stream and one sound stream. Today
Chromium is started just to ask YouTube's InnerTube `/youtubei/v1/player` for them (`kt.fetchD` /
`kt.useD` / `kt.pick` in `ktyt_player.lua`). The lead's brief puts Chromium's start at ~30-90 s and
a large share of the Kobo's 512 MB before the first picture. Which other ways are there, and how fast,
reliable, maintainable and safe are they?

## What this project already measured (do not undo)

- 2026-12-12 (`ktyt_player.lua`, "Direct streams"): from the app's Chromium, `ios_producer` always
  answered (H.264 + AAC only, no captions, full-length single-file streams); `visionos` answered VP9/AV1/
  H.264 + captions but ~1 in 3 answers were "confirm you're not a bot" and some of its streams were refused
  (403); `android_vr` answered but every stream was refused (403) since 2026-08.
- 2026-12-18 (`docs/spike-youtube-native-player.md`, finding 1): **the same `/player` request sent from
  Python and curl on the same network got `LOGIN_REQUIRED` "Sign in to confirm you're not a bot"**
  (ios_producer) and `LOGIN_REQUIRED` / `UNPLAYABLE` (visionos), while Chromium got streams an hour
  earlier. The decision then: *"We are not working around YouTube's bot check"*, so Chromium asks and
  ktvdec only downloads.
- 2026-12-19: ios_producer's addresses (obtained in Chromium) **did download outside Chromium** (in ktvdec
  on the PC); visionos' were sometimes refused (403).

So the hard part is the `/player` answer, not the download.

## The landscape at the end of 2026

### InnerTube clients (yt-dlp's table)

From yt-dlp's `_base.py` (copy of 2026-10-08) and its PO Token Guide (revision of 2026-07-12):

| client | plain URLs (no JS player needed) | PO token needed for streams (GVS) | notes |
|---|---|---|---|
| `web`, `mweb`, `web_safari`, `web_music` | no (signature + n need YouTube's JS) | yes | `web`: "Only SABR formats available" |
| `web_embedded` | no | no | embeddable videos only |
| `tv`, `tv_downgraded` | no | no | `tv`: all formats DRM'd without cookies; SABR-only at times |
| `tv_simply` | no | yes | |
| `android` | **yes** | yes (or a Player token) | token from DroidGuard |
| `ios` | **yes** | yes (or a Player token) | token from iOSGuard |
| `android_vr` | **yes** | listed "no", but "Since 2026.07, intermittent/selective POT enforcement has been observed for non-HLS formats" | removed from yt-dlp's defaults 2026-08-19 |
| `visionos` | **yes** | no policy set | added 2026-08-19, a default since |

Sources: [yt-dlp `_base.py`](https://github.com/yt-dlp/yt-dlp/blob/master/yt_dlp/extractor/youtube/_base.py),
[PO Token Guide](https://github.com/yt-dlp/yt-dlp/wiki/PO-Token-Guide),
[yt-dlp releases](https://github.com/yt-dlp/yt-dlp/releases) (2026-03-13: android_vr and web_embedded
fixed; 2026-08-19: visionos added, android_vr removed from defaults; 2026-10-21: `tv_samsung` added and
made a default). `ios_producer`, which this app uses, was not in the 2026-10-08 copy of the table; the
app took its version from yt-dlp's table in December (comment in `ktyt_player.lua`), so it is newer.

What the columns mean:
- **Plain URLs vs JS player.** Web and TV clients return `signatureCipher` (a scrambled signature) and an
  `n` parameter that must be transformed by functions inside YouTube's player JavaScript; without that,
  streams are refused or throttled. yt-dlp now needs an external JS runtime (Deno or Node) plus its EJS
  solver for this (releases 2026-03 to 2026-06). A Kobo has no JS engine outside Chromium, so **only the
  app clients (android*, ios*, visionos) are usable from Lua at all.**
- **PO token** ("proof of origin"): an attestation token made by Google's BotGuard (web), DroidGuard
  (Android) or iOSGuard (iOS); a token from one platform cannot be used on another, and they are now bound
  to the video id, so one per video ([PO Token Guide](https://github.com/yt-dlp/yt-dlp/wiki/PO-Token-Guide)).
  yt-dlp gets web tokens from plugins that run BotGuard in a JS runtime (bgutil) or in a real browser.
  NewPipeExtractor v0.27.0 (2026-11-07) removed its Android and iOS client paths because "poToken for
  ANDROID and IOS clients cannot be generated anymore"
  ([NewPipeExtractor releases](https://github.com/TeamNewPipe/NewPipeExtractor/releases)).
- **SABR**: YouTube's newer streaming protocol (one `serverAbrStreamingUrl`, formats without addresses).
  ktvdec can't play it; `ktyt_streams.parse` reports it as "only SABR streams".

### What the other projects do

| project | how it gets streams (late 2026) | source |
|---|---|---|
| yt-dlp | several clients per video (defaults incl. `visionos`, `tv_samsung`, `web_embedded` fallbacks); JS runtime + EJS for signature/n; PO-token provider plugins; downloads YouTube in 10 MiB `&range=` pieces ("Youtube throttles chunks >~10M") | releases above; [range commit](https://gitea.smoothnet.org/nhyatt/yt-dlp/commit/5038f6d713303e0967d002216e7a88652401c22a) |
| NewPipe | runs Google's integrity check in the phone's system **WebView** to make PO tokens ("YouTube requests now require to run and pass Google's web browsers integrity checks"); without a WebView it falls back to methods that may get 403 | [NewPipe v0.27.6 notes](https://newreleases.io/project/github/TeamNewPipe/NewPipe/release/v0.27.6), [NewPipeExtractor v0.27.0](https://github.com/TeamNewPipe/NewPipeExtractor/releases) |
| Invidious | the player request goes through **invidious-companion** (YouTube.js, a periodic PO-token job); without a companion `YoutubeAPI.player` returns nil; fought SABR-only answers in 2025 | [Greptile summary](https://www.greptile.com/grepository/iv-org/invidious/docs/youtube-backend-integration), [companion issue #60](https://github.com/iv-org/invidious-companion/issues/60) |
| Invidious / Piped public instances | IP-level blocking, CAPTCHAs and throttling of public instances: "an exercise in whack-a-mole"; Piped's proxy layer degrades more gracefully | [sumguy.com, 2026](https://sumguy.com/invidious-piped-redlib-nitter-2026/) |
| ReVanced (and SmartTube's approach to sign-in) | spoofs app clients; Android VR (Auth) needs an OAuth token from the TV/VR sign-in; "JavaScript client" (TV) needs deobfuscation, can delay playback | [ReVanced Extended #3235](https://github.com/inotia00/ReVanced_Extended/issues/3235) |
| LibreTube, FreeTube | use NewPipeExtractor / YouTube.js locally or a Piped / Invidious API (from memory, check) | — |

The common thread in 2026: **everyone who still gets streams reliably either runs Google's attestation
code in a real browser engine (Chromium, a WebView, a JS runtime with BotGuard) or is a big, daily-updated
project (yt-dlp).** The kobotools design (Chromium asks, ktvdec plays) is the same idea as NewPipe's
WebView.

## The options compared

Times are estimates unless marked measured; "Kobo RAM/CPU" is what runs on the Kobo during start-up.

| | (1) InnerTube direct from Lua | (2a) yt-dlp on the PC bridge -> addresses | (2b) PC bridge proxies / transcodes the stream | (2c) public Invidious / Piped | (3) download-ahead (with any source) | today: Chromium asks |
|---|---|---|---|---|---|---|
| time to addresses | 1 HTTPS POST, ~1 s (est.) | yt-dlp's extraction, a few s (not measured here) + 1 LAN request | same + the PC's first bytes | 1-2 HTTPS requests, ~1-2 s (est.) | as its source | Chromium start (~30-90 s per the brief) + page + /player |
| works today? | **no, measured**: bot check from non-browser clients (2026-12-18) | yes as long as yt-dlp works (it is updated within days) | yes | rarely (instances blocked) | — | yes (measured 2026-12-12) |
| reliability | poor; YouTube changed clients 3 times in 2026 | high while the PC is on, on the same network | high while the PC is on | low | adds: no stalls, instant seek | good, but ~1/3 visionos bot answers |
| maintenance in kobotools | high (client table, every YouTube change) | none (`yt-dlp -U` on the PC) | small (ffmpeg command) | instance list | small | the client table (today) |
| ToS / legal risk | automated access to YouTube's private API; to make it work one would have to defeat the bot check: **not done in this project** | the same as using yt-dlp (personal use; YouTube's terms forbid downloading except where YouTube allows it) | same as 2a | relies on third parties that do the same; privacy of the instance | same as its source; files kept on the device | the app's current position |
| Kobo RAM | ~1 MB (Lua, LuaSec) | ~0 (one HTTP GET) | ~0 (ktvdec reads LAN HTTP, no TLS) | ~1 MB | the file on storage, not RAM | Chromium: the largest single user of RAM |
| Kobo CPU | one TLS handshake | none | none for TLS; decode can get cheaper if the PC transcodes to the panel size | one TLS handshake | TLS for the whole file at once (Wi-Fi radio busy) | Chromium start-up on 2 cores |

### (1) InnerTube directly from Lua

The only clients that could work without a JS engine are the app clients (android*, ios*, visionos), and
this project already measured them refused from non-browser HTTP stacks on the same network as a working
Chromium. YouTube tells them apart (TLS fingerprint and/or Chromium's cookies, per the spike note), and
the ways around that (copying a browser's TLS fingerprint, minting PO tokens with BotGuard outside a
browser, borrowing a browser's cookies) are exactly working around the bot check, which the project
decided not to do. LuaSec on the Kobo looks like curl/Python to YouTube, not like Chromium.

A one-off check *from the Kobo itself* would only differ in the IP address, which is the same home
connection the PC used, so a different result is not expected. Trying it on every video before Chromium
would also add bot-flagged requests from the household's IP, which could make the Chromium path worse.

**Verdict: not recommended as a source.** `ktyt_streams.request` builds the exact request anyway (the
same body and headers as `serve()`), so the day YouTube's answer changes, a test is one function call.

### (2a) yt-dlp on the PC bridge, returning addresses

`tools/cc-bridge.py` already runs on Viktor's PC for Updates. A route such as
`GET /yt/streams?v=ID` could run `yt-dlp -J --force-ipv4 -- ID` (the `--` keeps an id that starts with
`-` from being read as an option) and return the JSON; `ktyt_streams.resolve(json, opts)` turns it into
`kt.N` (tested here on a fabricated yt-dlp answer). Points to get right:
- **Addresses are tied to an IP** (`ip=` in every googlevideo address). The PC and the Kobo share the
  home's public IPv4 behind the router, so addresses fetched by the PC work on the Kobo. If the PC uses
  IPv6 and the Kobo IPv4, they won't: hence `--force-ipv4`. `S.urlInfo(u).ip` shows which IP an address
  was issued for.
- Addresses last ~6 h (`expiresInSeconds` 21540 in typical answers; `expire=` in the address), so the
  bridge can resolve **ahead**: for the videos on the screen being browsed, before any tap. This is the
  only option that can make the first picture appear in ~1-2 s after a tap (ktvdec's own open + first
  range).
- yt-dlp chooses clients, PO tokens and JS challenges itself and is updated within days of YouTube
  changes; kobotools keeps no client table for this path.
- Needs the PC on and reachable; Chromium stays the fallback when it isn't.
- The bridge is not in this helper's area: not built here.

### (2b) PC proxies or transcodes

The bridge could serve `yt-dlp -o - ... | ffmpeg ...` as plain HTTP on the LAN, or transcode to the
panel's size at 15 fps H.264 baseline. Removes TLS and some decode work from the Kobo, but it costs the
PC continuous work and adds a moving part. ktvdec is already cheap (spike: 240p 2.4 ms, 360p 5.7 ms per
frame on the device), so the gain is small; worth it only if Wi-Fi TLS turns out to be a bottleneck.

### (2c) Invidious / Piped instances

Public instances are blocked and rate-limited by YouTube in 2026 and come and go; a self-hosted one
needs invidious-companion. As a fallback for kobotools: low value, third-party privacy cost. Not
recommended.

### (3) Download-ahead

Approximate YouTube bitrates (the source says "approximate values based on statistical data",
[mdwiki table](https://mdwiki.org/wiki/User:Hegsareta/YouTube_Quality_Formats); audio rates from
[AgentOak's itag list](https://gist.github.com/AgentOak/34d47c65b1d28829bb17c24c04a0096f)):

| stream | bitrate | MB per minute | 10-min video |
|---|---|---|---|
| 144p H.264 (itag 160) / VP9 (278) | 100-130 kbit/s | 0.75-1.0 | 7.5-10 MB |
| 240p H.264 (133) / VP9 (242) | 200-300 kbit/s | 1.5-2.3 | 15-23 MB |
| 360p H.264 (134) / VP9 (243) | 400-700 kbit/s | 3.0-5.3 | 30-53 MB |
| AAC 128k (140) | 128 kbit/s | 0.96 | 9.6 MB |
| HE-AAC 48k (139) / Opus ~50k (249) | 48-50 kbit/s | 0.36-0.38 | 3.6-3.8 MB |

So 240p + AAC is ~25-33 MB for 10 minutes. The Clara Colour has 16 GB of storage and dual-band
802.11ac Wi-Fi ([Kobo spec page](https://ereader.kobo.com/en-us/products/kobo-clara-colour)). Real
throughput on the Kobo was never measured; TLS on the A53 cores and the Wi-Fi chip set it, not the
bitrate. Files must go to `/mnt/onboard` (not `/tmp`, which on Kobo firmware is in RAM (from memory,
check)), and be deleted after viewing.

What it buys: no stalls, instant seeking (a local file), the Wi-Fi radio can sleep after the download
(battery), and replaying is free. What it doesn't buy: an earlier first picture, unless the download
starts **before the tap** (which needs addresses before the tap: option 2a, or the cache below). Pieces
of ≤10 MiB with `&range=a-b` follow yt-dlp (googlevideo throttles larger single requests;
`S.ranges(u, size)` builds them). ios_producer's single-file streams (the whole file was fetched in the
2026-12-12 test) are well suited to this.

## Recommendation

1. **Cache the addresses Chromium already found** (no new requests, no new risk). They are valid for
   ~6 h and tied to the home IP, so a second play, a resume, a restart after a crash or "Try again" of
   the same video needs no Chromium at all: keep `kt.N` per video id with
   `S.urlInfo(N.u).expire` and reuse it while `expire - 120 s` is in the future (`S.native` already
   refuses expired ones). Owner: ktyt_player.lua.
2. **PC bridge with yt-dlp (2a)** as the fast path when the PC is on: resolve while browsing, start ktvdec
   straight away on tap, Chromium only as the fallback. Owner: cc-bridge.py + ktyt_player.lua; the Kobo
   side parser is done (`ktyt_streams.fromYtdlp` / `resolve`).
3. **Download-ahead (3)** for the chosen 144p/240p stream when the user asks for it ("Save for later" /
   offline), in 10 MiB ranges to `/mnt/onboard`, played by ktvdec from the file.
4. **Do not** call InnerTube directly from Lua as a source (measured refused; would need defeating the
   bot check). Keep the request builder only for a future check.
5. While Chromium is still the source, the cheaper wins are in how it's used: start it as soon as the app
   opens a video page (not on Play), and keep it alive between videos when RAM allows. Not measured.

## Built this round: `apps/kt_youtube.koplugin/ktyt_streams.lua`

Pure Lua, no network. Not wired into the player (ktyt_player.lua belongs to another helper).

- `S.request(client, id, visitorData)`: the same InnerTube request as `serve()` (url, POST, headers,
  JSON body). The test reads `ktyt_player.lua` and checks the client table (name, version, id, user
  agent, device fields) and body flags match, so the two can't drift apart.
- `S.parse(answer, client)`: `/player` answer (text or table) -> `{ok, status, reason, subreason, bot,
  age, retry = "next"|"fatal"|"live", video, audio, muxed, caps, dur, exp, cipher, sabr, skipped}`.
  Formats carry `u, itag, m, fam (avc1/vp9/av01/mp4a/opus), codec, w, h, fps, br, size, q, n, dflt`.
  Skipped (with the reason): ciphered (`signatureCipher`), DRM, OTF, codecs ktvdec lacks (AV1).
  Non-default dubbed sound tracks are dropped. rapidjson's `null` is handled.
- `S.fromYtdlp(answer)`: the same result from yt-dlp's `-J` (HLS/storyboards skipped).
- `S.pick(list, "v"|"a", {q, codec, height, prefer})`: the page's `kt.pick` rules (nearest height from
  below, else the smallest above; 30 fps before 60; VP9 first unless codec "h264"; AAC-LC, then Opus,
  nearest 128 kbit/s), plus a deterministic tie-break (lower bitrate).
- `S.native(result, {id, q, codec, sound, at, now})` -> `kt.N`'s shape `{id, u, a, at, itag, m, h, w}`
  (+ `fps, size, asize, client, expire_at, dur`), or `nil, why`.
- `S.urlInfo(u)` (expire, ip, clen, dur, c, n), `S.ranges(u, size, chunk)`, `S.bytes(fmt, dur)`.
- `S.cache(max)`: `:put(N, opts)`, `:get(id, opts, now)`, `:drop(id)`, for recommendation 1 (reuse an
  address while it has more than 2 min left, only for the same quality, codec and sound choice).

**The one-function hook for the player:**

```lua
local N, why = require("ktyt_streams").resolve(answer, { id = vid, q = self.quality, codec = codec,
    sound = self.opts.audio, at = start, client = "ios_producer" })
if N then self:natStart(N, N.at) else --[[ Chromium as today; `why` says why ]] end
```

`answer` is a `/player` answer or yt-dlp `-J` text (detected by `formats` without `streamingData`).

### Verified / not verified

- Verified offline: `luajit apps/kt_youtube.koplugin/streams_test.lua` -> **178 checks, 0 failed**,
  on fabricated answers that follow the real schema (ios_producer, visionos, bot check, age check,
  removed video, unplayable, cipher-only, SABR-only, live, DRM + OTF, portrait Short, all-null, garbage,
  yt-dlp -J, and the address cache). With node installed, the video and sound choice is compared with the page's own JavaScript
  `kt.pick` (extracted from `ktyt_player.lua`) on 400 random format lists: same rank in 400/400 (a
  deliberately wrong sort order in a copy of the module was caught: 387/400).
- Speed: parse + pick of a decoded 28-format answer, 0.166 / 0.166 / 0.169 ms on the PC (x86 LuaJIT,
  3 runs; the JSON decode itself is rapidjson's and not included). Negligible next to the network.
- **Not verified:** any real YouTube answer (none fetched this round; the fixtures are fabricated from
  the schema), any timing on the Kobo, yt-dlp's extraction time, whether yt-dlp-resolved addresses play
  on the Kobo, Wi-Fi/TLS throughput on the Kobo.

## Sources

- yt-dlp: [PO Token Guide](https://github.com/yt-dlp/yt-dlp/wiki/PO-Token-Guide),
  [`_base.py` client table](https://github.com/yt-dlp/yt-dlp/blob/master/yt_dlp/extractor/youtube/_base.py),
  [releases](https://github.com/yt-dlp/yt-dlp/releases),
  [issue #17395 (403s, Aug 2026)](https://github.com/yt-dlp/yt-dlp/issues/17395),
  [issue #16747 (JS runtime, May 2026)](https://github.com/yt-dlp/yt-dlp/issues/16747),
  [10 MiB range pieces](https://gitea.smoothnet.org/nhyatt/yt-dlp/commit/5038f6d713303e0967d002216e7a88652401c22a)
- [FFmpeg `max_requested_size` patch (YouTube throttling and small range requests)](https://ffmpeg.org/pipermail/ffmpeg-devel/2025-March/341667.html)
- [NewPipeExtractor releases](https://github.com/TeamNewPipe/NewPipeExtractor/releases),
  [NewPipe v0.27.6 notes](https://newreleases.io/project/github/TeamNewPipe/NewPipe/release/v0.27.6)
- Invidious: [backend summary](https://www.greptile.com/grepository/iv-org/invidious/docs/youtube-backend-integration),
  [companion issue #60](https://github.com/iv-org/invidious-companion/issues/60);
  [Invidious/Piped in 2026](https://sumguy.com/invidious-piped-redlib-nitter-2026/)
- [ReVanced Extended #3235 (client spoofing, 2025)](https://github.com/inotia00/ReVanced_Extended/issues/3235)
- Bitrates: [mdwiki](https://mdwiki.org/wiki/User:Hegsareta/YouTube_Quality_Formats),
  [itag list](https://gist.github.com/AgentOak/34d47c65b1d28829bb17c24c04a0096f)
- [Kobo Clara Colour specifications](https://ereader.kobo.com/en-us/products/kobo-clara-colour)
- YouTube's Terms of Service, [youtube.com/terms](https://www.youtube.com/terms) (not opened from this
  machine; the clauses on downloading and automated access are from memory, check)
- This repo: `docs/spike-youtube-native-player.md`, the "Direct streams" comment in `ktyt_player.lua`
