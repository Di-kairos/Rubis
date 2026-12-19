<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/logo-mark-dark.png">
    <img src="docs/assets/logo-mark.png" width="200" alt="Rubis Music">
  </picture>
</p>

<h1 align="center">Rubis Music</h1>

<p align="center">
  A hi-fi player for macOS that plays the file, not an interpretation of it.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-A85868?style=flat-square" alt="macOS 15+">
  <img src="https://img.shields.io/badge/Swift-6-C9A76A?style=flat-square" alt="Swift 6">
  <img src="https://img.shields.io/badge/bit--perfect-24%2F24_fixtures-C9A76A?style=flat-square" alt="bit-perfect on 24 fixtures">
  <img src="https://img.shields.io/badge/notarized_by-Apple-A85868?style=flat-square" alt="notarized by Apple">
</p>

<p align="center">
  <a href="https://github.com/Di-kairos/rubis-releases/releases/latest"><img src="https://img.shields.io/badge/Download-latest%20build-A85868?style=for-the-badge" alt="Download the latest build"></a>
</p>

<p align="center">
  <b><a href="MANIFESTO.en.md">Why I wrote Rubis</a></b> — the manifesto, and what every
  claim in it rests on in the code.<br>
  <sub>Читать по-русски: <a href="MANIFESTO.md">Почему я написал Rubis</a></sub>
</p>

<p align="center">
  <sub>A player built for one listener and <a href="https://github.com/Di-kairos/hi-res-shelf">the library it plays</a>, published because the audio path, the layout
  math and the release pipeline may be worth reading. Not a product: no support,
  no roadmap for feature requests. Issues and pull requests are welcome and
  answered when time allows.</sub>
</p>

---

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/now-playing-dark.png">
    <img src="docs/assets/now-playing.png" alt="Now Playing: the album cover and the queue side by side, liner notes underneath">
  </picture>
</p>

Rubis plays a lossless library — on your disk or on your own Navidrome server —
the way the file was mastered: the device sample rate follows the track, the
mixer is bypassed, the signal leaves the app untouched. Server tracks take the
same path: they are downloaded whole, never transcoded, and played as files. That claim is not taken on trust — `audio-verify` compares
output against 24 fixtures (44.1–192 kHz, 16/24-bit, FLAC/ALAC/WAV) and has to
pass before any change to the engine is committed. **The tool ships with the
app**, so the proof is yours to re-run, not a screenshot to believe:

```bash
brew install blackhole-2ch ffmpeg          # loopback device + fixture generator
git clone https://github.com/Di-kairos/Rubis && Rubis/Tools/make-fixtures.sh
"/Applications/Rubis Music.app/Contents/MacOS/audio-verify" Rubis/Fixtures
```

| Measured | |
|---|---|
| Bit-perfect output | 24 of 24 fixtures |
| Cold start | 208–219 ms |
| Search on 100k tracks | under 50 ms |
| Scrolling 100k tracks | 59–60 fps on a 60 Hz display |
| Memory, 50k-track library | 221 MB |

Numbers that have not been measured are not claimed. Where the signal path is
degraded — a device that cannot follow the rate, a shared output — the badge in
the transport bar says so instead of hiding it.

## Install

Download the DMG from
[releases](https://github.com/Di-kairos/rubis-releases/releases/latest), drag
**Rubis Music** to Applications, launch it. The build is signed with a Developer
ID certificate and notarized by Apple, so it opens with a double click — no
right-click → Open, no Gatekeeper warning. Later versions arrive in-app through
Sparkle.

Requires macOS 15 or newer on Apple silicon.

## What it does

- **Bit-perfect playback** — exclusive device access (hog mode), automatic sample
  rate switching, no resampling, no software volume in the signal path. The badge
  in the transport bar tells the truth: rate, exclusivity, and any degradation.
- **Gapless** — track seams within an album are inaudible; the next decoder is
  armed ahead of time.
- **DSD** — DSF/DSDIFF via DoP when the DAC supports it, honest PCM conversion
  when it does not.
- **Output device pinning** — pick your DAC in Settings and stay on it, whatever
  the system default does.
- **Library at scale** — a 100k-track library loads off the main thread, full-text
  search answers under 50 ms, the shelf scrolls at 59–60 fps.
- **Sources** — folders on any volume; a disconnected disk greys tracks out
  instead of destroying history. A scan never deletes anything.
- **CUE sheets** — a disc ripped as one file plus a `.cue` becomes the tracks it
  actually holds. The sheet's titles and performers win over the file's tags,
  because that is where they live. Boundaries are handed to the decoder as a
  frame region, so seams stay gapless and the bit-perfect path is untouched.
- **Your own server** — a Subsonic/Navidrome library appears next to the local
  one. Tracks are downloaded whole before they play, never transcoded
  (`format=raw`), so the bit-perfect path is the same one local files take; the
  next track is prefetched while the current one plays. The download cache has a
  ceiling you set and clears by hand. A server that stops answering greys out its
  own tracks and says so in one line — no alert.
- **A signed receipt for the signal path** — copy or save a plain-text report of
  everything between the file and the DAC, signed with an Ed25519 key that
  belongs to your install (private half in the keychain, public half printed in
  the receipt). Edit one number in a receipt someone posts and the signature
  stops matching:

  ```bash
  "/Applications/Rubis Music.app/Contents/MacOS/audio-verify" --verify-receipt signal-path.txt
  ```

  It proves the text was not altered after it was issued, and that two receipts
  came from the same install. It does not certify the binary — the key is local,
  not a seal from us. The same check runs under `openssl pkeyutl -verify` for
  anyone who would rather not trust our tool with it.
- **DAC dossier** — Settings → Audio asks the device what it can actually do:
  rates, bit depths, DoP ceiling, hardware volume, exclusive access, tested live.
- **A private history** — what you played, kept in a file on your Mac: top
  artists, top tracks, a recent feed, and one button that erases it.
- **Every outgoing request, listed** — Settings → Network names each connection
  the app has made: host, reason, outcome, bytes. On a clean install it holds
  the update check and nothing else.
- **Liner notes** — an optional note about the playing album, from Wikipedia and,
  for records Wikipedia does not cover, from Claude or DeepSeek with your own API
  key. Off by default: apart from the update check, the app makes no network
  call you did not ask for.
- **The usual comforts** — playlists, queue with shuffle and repeat, media keys,
  Now Playing as a full-window screen, mini player, optional menu bar presence,
  position restored across launches.
- **Self-updating** — Sparkle 2, EdDSA-signed feed in
  [rubis-releases](https://github.com/Di-kairos/rubis-releases).

## Scope & limitations

The same list lives in the app under **Rubis Music → Check It Yourself…**, next
to the commands that check each claim.

- **Bit-perfect ends at the DAC's input.** What the DAC and the amplifier do
  with the signal is theirs. The "Bit-perfect: yes" line is computed from what
  macOS reports about the device, not measured at its output; `audio-verify`
  measures a loopback through BlackHole, not your DAC.
- **A rate the DAC cannot play** is either resampled or refused, as set in
  Settings → Audio. Resampling is shown in the badge; a refusal is shown under
  the track title.
- **The receipt is signed with a key on your Mac.** It shows the text was not
  edited after signing. It does not certify the binary, and when the keychain
  is unavailable the receipt carries a fingerprint instead of a signature.
- **Updates.** The app checks for updates on its own at launch and about once
  an hour, and downloads and installs them unless you turn that off. The feed
  and every image are signed with one EdDSA key kept on one Mac. If that key is
  lost, signed updates stop; after 20 days of failed feed verification Sparkle
  may offer an update for manual approval, and that update still has to carry
  our Developer ID and the new key. There is no key revocation and no published
  procedure for a stolen key yet. A signed feed is not proof of freshness: an
  old signed feed can be replayed.
- **No standalone verifier yet** for checking a downloaded image against the
  update key. Gatekeeper and `codesign` check the Developer ID signature.
- **The network log is not a firewall.** It lists what the app's own code
  recorded, the last 1,000 entries. An update shows as one entry per check: the
  download that follows goes to GitHub's file servers and is not listed
  separately.
- **Album notes can be wrong or invented.** They come from Wikipedia or a
  language model. A lookup that finds nothing may be repeated later.
- **A Subsonic server** gets your username and a salted MD5 token derived from
  the password, as the protocol defines. Over plain `http://` that token and
  your traffic are readable on the network; use `https://`.
- **Not a tag editor, ripper, converter or backup.** A file that disappears is
  dimmed in the library, not restored.

## Design — Jewel Box

Warm near-black instead of grey, serif display type for album and artist names,
a thread of gold marking selection rather than a filled bar, and a single garnet
◆ against the playing track — the only red in the interface. Albums are a shop
window: one record lit from the front, the collection on a shelf below it.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/albums-dark.png">
    <img src="docs/assets/albums.png" alt="Albums: the featured record with its track list, the rest of the collection on a shelf">
  </picture>
</p>

The full system — palette, type scale, spacing grid, motion rules — is in
[DESIGN.md](DESIGN.md). Every colour, font and radius in the app comes from a
token in the `DesignSystem` package; literals outside it are forbidden.

## Architecture

Five SPM packages carry the work, and dependencies point one way:

| Package | Role |
|---|---|
| `EscapementCore` | Shared models and contracts; depends on nothing |
| `PlaybackEngine` | Core Audio HAL, hog mode, rate switching, gapless queue |
| `MusicLibrary` | Scanner, metadata, GRDB/SQLite, FTS5 search, cover cache |
| `SubsonicKit` | OpenSubsonic client, catalog mapping, download cache |
| `DesignSystem` | Every colour, font, spacing and radius token in the app |

The app target is a thin SwiftUI shell; the logic lives in the packages. Swift 6
with strict concurrency complete, and the build carries no warnings.

*The Xcode scheme and the core package are called `Escapement` — the project's
working title, kept because renaming a scheme breaks more than it fixes. The
product has been Rubis Music since 0.2.0.*

```bash
./Tools/test.sh          # swift test across the packages
./Tools/format.sh        # swift-format in place (run before committing)
./Tools/make-dmg.sh      # Release build → signed, notarized, stapled DMG

# The bit-perfect proof — required before any change to the engine is
# committed. The same tool ships inside the app, so no build is needed to
# re-run it against your own files.
swift build -c release --package-path Tools/audio-verify
Tools/audio-verify/.build/release/audio-verify Fixtures

# The app target needs full Xcode, not Command Line Tools:
xcodebuild -scheme Escapement -configuration Release
```

## Docs

| File | What's inside |
|---|---|
| [MANIFESTO.en.md](MANIFESTO.en.md) · [MANIFESTO.md](MANIFESTO.md) | Why this player exists, and what each claim rests on in the code (English · Russian) |
| [SPEC.md](SPEC.md) | Architecture, the audio contract, DB schema, performance budgets |
| [DESIGN.md](DESIGN.md) | Palette, typography, grid, components, motion |
| [TASKS.md](TASKS.md) | Phases with acceptance criteria |
| [DECISIONS.md](DECISIONS.md) | Why things are the way they are |
| [PROGRESS.md](PROGRESS.md) | Living state, release by release |
| [docs/manual-checklist.md](docs/manual-checklist.md) | What only ears and hardware can verify |
| [docs/third-party.md](docs/third-party.md) | Libraries the app ships, and their licences |

## Status

All eight planned phases are done — scaffold, design system, database, audio
engine, local library, interface, system integration, and Subsonic/Navidrome
support, the last of which was built and verified against a live Navidrome
instance. What is left is the part only ears and hardware can sign off:
[the manual checklist](docs/manual-checklist.md). Releases live in
[rubis-releases](https://github.com/Di-kairos/rubis-releases); the current one is
signed, notarized, and verified by checksum against the file published there.

Binaries bundle libraries from other people, including two under LGPL terms —
see [docs/third-party.md](docs/third-party.md).

## Licence

[MIT](LICENSE) — take it, fork it, ship it. The libraries the binary bundles
keep their own terms, two of them LGPL; see
[docs/third-party.md](docs/third-party.md).
